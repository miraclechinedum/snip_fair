import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:developer';
import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/push_contract.dart';

/// Called when the user taps a push. Returns true when it handled the tap;
/// false (e.g. the session is not authenticated yet) keeps the tap pending
/// so it is replayed later.
typedef NotificationTapHandler = bool Function(Map<String, dynamic> data);

/// Shows a local notification (foreground pushes).
typedef LocalNotificationDisplayer = Future<void> Function({
  required int id,
  String? title,
  String? body,
  String? payload,
});

/// Concise notification service that
/// - initializes Firebase Messaging
/// - shows local notifications when the app is in the foreground (never for
///   silent / empty pushes)
/// - maps every push onto refresh topics (push contract §5) and publishes
///   them on the [AppRefreshBus]
/// - exposes a broadcast stream of push data for UI (in-app toasts)
/// - buffers a tapped push until a tap handler is registered and able to
///   navigate (cold start), and de-duplicates by message id
class NotificationService {
  NotificationService._()
      : _display = null,
        _publishTopics = publishRefresh,
        _requestPermissionOverride = null,
        _getTokenOverride = null,
        _deleteTokenOverride = null;

  /// A service with no Firebase behind it. [display] records what would be
  /// shown; [publishTopics] receives the refresh topics.
  @visibleForTesting
  NotificationService.forTesting({
    LocalNotificationDisplayer? display,
    void Function(Iterable<RefreshTopic> topics)? publishTopics,
    Future<bool> Function()? requestPermission,
    Future<String?> Function()? getToken,
    Future<void> Function()? deleteToken,
  })  : _display = display,
        _publishTopics = publishTopics ?? publishRefresh,
        _requestPermissionOverride = requestPermission,
        _getTokenOverride = getToken,
        _deleteTokenOverride = deleteToken;

  static final NotificationService instance = NotificationService._();

  final _updatesController = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get updates => _updatesController.stream;

  /// Emits a new FCM token each time Firebase rotates it. The AppCubit
  /// subscribes and re-registers with the backend so long-lived sessions
  /// keep their `firebase_device_token` up to date without a fresh login.
  final _tokenRefreshController = StreamController<String>.broadcast();
  Stream<String> get tokenRefreshes => _tokenRefreshController.stream;

  final LocalNotificationDisplayer? _display;
  final void Function(Iterable<RefreshTopic> topics) _publishTopics;
  final Future<bool> Function()? _requestPermissionOverride;
  final Future<String?> Function()? _getTokenOverride;
  final Future<void> Function()? _deleteTokenOverride;

  FlutterLocalNotificationsPlugin? _flnpInstance;
  FlutterLocalNotificationsPlugin get _flnp =>
      _flnpInstance ??= FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  /// Key carrying the FCM message id inside a local notification payload, so
  /// a tap on it is recognised as an already-processed message.
  static const messageIdKey = '_message_id';

  /// Recently processed message ids (bounded), used to de-duplicate.
  final _seenIds = <String>{};
  final _seenOrder = Queue<String>();
  static const _maxSeenIds = 100;

  NotificationTapHandler? _tapHandler;

  /// Set by the signed-in shell: true for foreground pushes it presents
  /// in-app itself (a SnackBar, or nothing while that chat is open). Those
  /// get no system banner, so nothing is shown twice.
  bool Function(Map<String, dynamic> data)? presentsInApp;
  Map<String, dynamic>? _pendingTap;

  /// The tapped push waiting for a handler / an authenticated session.
  @visibleForTesting
  Map<String, dynamic>? get pendingTap => _pendingTap;

  /// Registers the tap handler and replays a pending tap (cold start).
  void setTapHandler(NotificationTapHandler handler) {
    _tapHandler = handler;
    replayPendingTap();
  }

  /// Unregisters [handler] if it is still the current one.
  void clearTapHandler(NotificationTapHandler handler) {
    if (_tapHandler == handler) _tapHandler = null;
  }

  /// Hands a pending tap to the handler again (e.g. once the session is
  /// authenticated). Keeps it pending if the handler still declines it.
  void replayPendingTap() {
    final pending = _pendingTap;
    final handler = _tapHandler;
    if (pending == null || handler == null) return;
    _pendingTap = null;
    if (!_dispatchTap(handler, pending)) _pendingTap = pending;
  }

  Future<void> init() async {
    if (_initialized) return;

    // Ensure Firebase is initialized (safe to call multiple times)
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
    } catch (_) {
      // Ignore - it may already be initialized elsewhere in the app
    }

    // No permission prompt here: it runs before sign-in. MainScreen asks
    // (requestPermission) once a signed-in user reaches it.

    // Emit token rotations so listeners can re-register with the backend.
    FirebaseMessaging.instance.onTokenRefresh.listen((token) {
      log('FCM token refreshed', name: 'NotificationService');
      _tokenRefreshController.add(token);
    });

    // Initialize local notifications
    const androidInit = AndroidInitializationSettings('ic_launcher');
    // Never prompt from here (the default would ask at start-up).
    const darwinInit = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    const initSettings = InitializationSettings(
      android: androidInit,
      iOS: darwinInit,
      macOS: darwinInit,
    );

    await _flnp.initialize(
      initSettings,
      onDidReceiveNotificationResponse: (resp) {
        final payload = resp.payload;
        if (payload == null || payload.isEmpty) return;
        handleLocalNotificationTap(payload);
      },
    );

    // Foreground messages: refresh, emit, and show a local notification.
    FirebaseMessaging.onMessage.listen((message) {
      unawaited(
        handleForegroundMessage(_normalize(message), messageId: message.messageId),
      );
    });

    // Tapped notifications when app is in background
    FirebaseMessaging.onMessageOpenedApp.listen((message) {
      handleOpenedMessage(_normalize(message), messageId: message.messageId);
    });

    // App launched by tapping a notification (terminated state). The tap is
    // kept pending until MainScreen registers its handler.
    unawaited(_emitInitialMessageIfAny());

    _initialized = true;
  }

  /// A push received while the app is in the foreground. Returns whether a
  /// local notification was shown.
  @visibleForTesting
  Future<bool> handleForegroundMessage(
    Map<String, dynamic> data, {
    String? messageId,
  }) async {
    if (!_markSeen(messageId)) return false;
    _deliver(data);

    if (!shouldDisplayForegroundPush(data)) return false;
    if (presentsInApp?.call(data) ?? false) return false;
    await (_display ?? _showLocalNotification)(
      id: messageId?.hashCode ?? DateTime.now().millisecondsSinceEpoch,
      title: data['title']?.toString(),
      body: data['body']?.toString(),
      payload: jsonEncode({
        ...data,
        if (messageId != null) messageIdKey: messageId,
      }),
    );
    return true;
  }

  /// A push the user opened from the system tray (background or cold
  /// start).
  @visibleForTesting
  void handleOpenedMessage(Map<String, dynamic> data, {String? messageId}) {
    if (_markSeen(messageId)) _deliver(data);
    _handleTap(data);
  }

  /// The user tapped a local notification shown by [handleForegroundMessage].
  /// The message itself was already delivered, so only navigation happens.
  @visibleForTesting
  void handleLocalNotificationTap(String payload) {
    try {
      final map = Map<String, dynamic>.from(
        json.decode(payload) as Map<dynamic, dynamic>,
      );
      final messageId = map.remove(messageIdKey)?.toString();
      if (_markSeen(messageId)) _deliver(map);
      _handleTap(map);
    } catch (e) {
      log('Error parsing notification payload: $e');
    }
  }

  /// Records [messageId]; false when it was already processed.
  bool _markSeen(String? messageId) {
    if (messageId == null || messageId.isEmpty) return true;
    if (_seenIds.contains(messageId)) return false;
    _seenIds.add(messageId);
    _seenOrder.add(messageId);
    while (_seenOrder.length > _maxSeenIds) {
      _seenIds.remove(_seenOrder.removeFirst());
    }
    return true;
  }

  /// Refresh what the push made stale and tell UI listeners about it.
  void _deliver(Map<String, dynamic> data) {
    // The same change may already have arrived over realtime (same
    // change_id): refresh once. The notification itself is still shown.
    if (SeenChanges.shared.firstTime(pushChangeId(data))) {
      try {
        _publishTopics(topicsForPush(data));
      } catch (e) {
        log('NotificationService: refresh publish failed: $e');
      }
    }
    if (!_updatesController.isClosed) _updatesController.add(data);
  }

  /// Navigation for a tapped push; kept pending when nobody can handle it.
  void _handleTap(Map<String, dynamic> data) {
    // Silent notifications never navigate.
    if (isSilentPush(data)) return;
    if (pushType(data) == null) {
      log('NotificationService: No type found in notification data');
      return;
    }
    final handler = _tapHandler;
    if (handler == null || !_dispatchTap(handler, data)) {
      log('NotificationService: tap kept pending until the app is ready');
      _pendingTap = data;
    }
  }

  bool _dispatchTap(NotificationTapHandler handler, Map<String, dynamic> data) {
    try {
      return handler(data);
    } catch (e, s) {
      log('NotificationService: tap handler failed: $e', stackTrace: s);
      return true; // Don't replay a tap that crashes the handler.
    }
  }

  Future<void> _emitInitialMessageIfAny() async {
    try {
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) {
        handleOpenedMessage(_normalize(initial), messageId: initial.messageId);
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('NotificationService initial message error: $e');
      }
    }
  }

  Map<String, dynamic> _normalize(RemoteMessage m) {
    // Merge the notification (title/body) and custom data
    log(
      'FCM message: type=${m.data['type']} event=${m.data['event']}',
      name: 'NotificationService',
    );
    return <String, dynamic>{
      'title': m.notification?.title,
      'body': m.notification?.body,
      ...m.data,
    };
  }

  Future<void> _showLocalNotification({
    required int id,
    String? title,
    String? body,
    String? payload,
  }) async {
    const androidDetails = AndroidNotificationDetails(
      'default_channel_id',
      'General',
      channelDescription: 'General notifications',
      importance: Importance.high,
      priority: Priority.high,
    );
    const darwinDetails = DarwinNotificationDetails();
    const details = NotificationDetails(
      android: androidDetails,
      iOS: darwinDetails,
      macOS: darwinDetails,
    );

    await _flnp.show(id, title, body, details, payload: payload);
  }

  /// Asks the OS for permission to show notifications (iOS, and Android
  /// 13+ through firebase_messaging). Called once a signed-in user reaches
  /// the main screen, never at start-up. The OS shows its prompt at most
  /// once; later calls just report the current answer. True when pushes may
  /// be shown (authorized or provisional). Never throws.
  Future<bool> requestPermission() async {
    final override = _requestPermissionOverride;
    if (override != null) return override();
    try {
      if (Firebase.apps.isEmpty) return false;
      final settings = await FirebaseMessaging.instance.requestPermission(
        badge: true,
      );
      final status = settings.authorizationStatus;
      return status == AuthorizationStatus.authorized ||
          status == AuthorizationStatus.provisional;
    } catch (e) {
      log('Push permission request failed: $e', name: 'NotificationService');
      return false;
    }
  }

  /// The current FCM token, or null when it cannot be obtained (permission
  /// denied, no APNs token, Firebase not initialised, network).
  Future<String?> getToken() async {
    final override = _getTokenOverride;
    if (override != null) return override();
    try {
      if (Firebase.apps.isEmpty) return null;
      return await FirebaseMessaging.instance.getToken();
    } catch (e) {
      log('FCM getToken failed: $e', name: 'NotificationService');
      return null;
    }
  }

  /// Invalidates this device's FCM token (on logout) so the signed-out
  /// account stops receiving pushes here. Never throws.
  Future<void> deleteToken() async {
    final override = _deleteTokenOverride;
    if (override != null) return override();
    try {
      if (Firebase.apps.isEmpty) return;
      await FirebaseMessaging.instance.deleteToken();
    } catch (e) {
      log('FCM deleteToken failed: $e', name: 'NotificationService');
    }
  }

  void dispose() {
    _updatesController.close();
  }

  Future<Map<String, dynamic>> getLastNotificationData() async {
    // get last notification from updates stream
    try {
      final completer = Completer<Map<String, dynamic>>();
      final sub = updates.listen(completer.complete);
      final data = await completer.future.timeout(
        const Duration(seconds: 2),
        onTimeout: () => <String, dynamic>{},
      );
      await sub.cancel();
      return data;
    } catch (_) {
      return <String, dynamic>{};
    }
  }
}

/// Top-level background handler invoked by FirebaseMessaging in a separate
/// isolate when the app is in the background or killed/swiped.
///
/// Must be a top-level (or static) function annotated with
/// `@pragma('vm:entry-point')` so it survives tree-shaking in AOT release
/// builds. Register once from bootstrap, after `Firebase.initializeApp()`
/// and before `runApp()`:
///
///   FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
///
/// We don't try to render a custom UI here — when the push payload includes
/// a `notification` block, the OS displays the banner itself. This handler
/// exists so iOS/Android will actually wake the isolate and deliver the
/// message in killed state; without it, kill-state pushes drop silently.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // Runs in a fresh isolate — Firebase must be initialized here too.
  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp();
  }
  // Ids only: push data can carry names and message previews.
  log(
    'BG message: id=${message.messageId} type=${message.data['type']}',
    name: 'NotificationService',
  );
}
