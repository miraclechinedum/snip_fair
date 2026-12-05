import 'dart:async';
import 'dart:convert';
import 'dart:developer';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart' hide Environment;
import 'package:snip_fair/core/data/models/remote/platform_settings.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/domain/entities/user/user.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/services/analytics_service.dart';
import 'package:snip_fair/core/services/chat_draft_service.dart';
import 'package:snip_fair/core/services/notification_service.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/core/utils/preferences/app_preferences.dart';
import 'package:snip_fair/core/utils/preferences/config/shared_pref_key.dart';
import 'package:snip_fair/features/safety/services/appointment_location_sharing_service.dart';

part 'app_state.dart';

/// Whether a failed `GET /user` means the stored session is gone (sign
/// out) rather than "could not check it right now" (keep it, offer Retry).
/// Only a 401, or a suspended account, ends the session.
bool isSessionRejected(RemoteException error) {
  if (error.statusCode == 401) return true;
  return error.code?.trim().toUpperCase() == 'ACCOUNT_SUSPENDED';
}

@Injectable()
class AppCubit extends Cubit<AppState> {
  AppCubit(
    this._repository, {
    SessionStatusHolder? sessionStatus,
    @ignoreParam NotificationService? notifications,
    @ignoreParam LocalKeyStorage? localStorage,
    @ignoreParam Future<void> Function()? stopLocationSharing,
    @ignoreParam Duration? serverLogoutTimeout,
  })  : _sessionStatus = sessionStatus,
        _notifications = notifications ?? NotificationService.instance,
        _localStorageOverride = localStorage,
        _stopLocationSharing =
            stopLocationSharing ?? AppointmentLocationSharingService.stopAllActive,
        _serverLogoutTimeout =
            serverLogoutTimeout ?? const Duration(seconds: 8),
        super(const AppState.initial()) {
    // Firebase can rotate FCM tokens at any time (uninstall/reinstall,
    // long inactivity, iCloud restore, etc.). When that happens the old
    // token stored on the backend becomes invalid and pushes silently
    // drop. Re-register on every rotation so the backend always has a
    // deliverable token.
    _tokenRefreshSub = _notifications.tokenRefreshes.listen(
      (newToken) {
        // Only a signed-in user has a backend record to update.
        if (state.status != AuthStatus.authenticated) return;
        log('AppCubit: FCM token rotated, re-registering with backend');
        unawaited(
          updateDeviceToken(newToken).catchError((Object e) {
            log('AppCubit: FCM token re-registration failed: $e');
          }),
        );
      },
    );
  }

  final ProfileRepository _repository;

  /// Mirror of this cubit's session for code outside the widget tree (the
  /// token interceptor, services). Only the real, provided instance updates
  /// it — never build an AppCubit with `getIt` to read the session.
  final SessionStatusHolder? _sessionStatus;
  final NotificationService _notifications;
  final LocalKeyStorage? _localStorageOverride;
  final Future<void> Function() _stopLocationSharing;
  final Duration _serverLogoutTimeout;
  StreamSubscription<String>? _tokenRefreshSub;

  /// The FCM token deletion of the last sign-out, if still running: a
  /// sign-in waits for it so it never registers the token being deleted.
  Future<void>? _pendingTokenDeletion;
  bool _signingOut = false;

  /// The FCM token last sent to the backend for this session.
  String? _registeredFcmToken;

  /// Server-side sign-out still running in the background (tests).
  @visibleForTesting
  Future<void>? pendingServerLogout;

  LocalKeyStorage? get _localStorage =>
      _localStorageOverride ??
      (getIt.isRegistered<LocalKeyStorage>() ? getIt<LocalKeyStorage>() : null);

  @override
  void onChange(Change<AppState> change) {
    super.onChange(change);
    final next = change.nextState;
    _sessionStatus?.update(
      status: next.status,
      role: next.user.role,
      userId: next.user.id?.toString(),
      currencyCode: next.platformSettings?.currencyCode,
    );
  }

  @override
  Future<void> close() {
    _tokenRefreshSub?.cancel();
    return super.close();
  }

  Future<void> onAppStarted() {
    return _getPlatformSettings().then((_) => _getUserDetails());
  }

  /// Retry from the connection error screen: loads the stored session
  /// again (and the platform settings, if they never loaded).
  Future<void> retryStartup() async {
    if (state.platformSettings == null) await _getPlatformSettings();
    if (isClosed) return;
    await _getUserDetails();
  }

  Future<void> onLogin({String method = 'email'}) {
    unawaited(AnalyticsService.instance.logLogin(method: method));
    return _getUserDetails();
  }

  Future<void> _getPlatformSettings() async {
    emit(AppState.initial(state.user, state.platformSettings));
    final localStorage = _localStorage;
    final result = await _repository.getPlatformSettings();
    if (isClosed) return;
    await result.when(
      success: (settings) async {
        await localStorage?.storeString(
          key: SharedPrefKey.platformSettings,
          value: jsonEncode(settings.toJson()),
        );
        if (isClosed) return;
        emit(AppState.initial(state.user, settings));
      },
      failure: (error) {
        final settingsString =
            localStorage?.getString(SharedPrefKey.platformSettings);

        if (settingsString != null) {
          try {
            final settings = PlatformSettings.fromJson(
              jsonDecode(settingsString) as Map<String, dynamic>,
            );
            emit(AppState.initial(state.user, settings));
            return;
          } catch (e) {
            log('AppCubit: cached platform settings unreadable: $e');
          }
        }
        emit(AppState.initial(state.user));
      },
    );
  }

  Future<void> _getUserDetails() async {
    // The session being re-checked (onUpdateUser / resume), if any.
    final previous = state.status == AuthStatus.authenticated ? state : null;
    emit(AppState.initial(state.user, state.platformSettings));

    // No stored token: there is no session to load.
    final storage = _localStorage;
    if (storage != null && storage.accessToken == null) {
      emit(AppState.unAuthenticated(state.platformSettings));
      return;
    }

    final result = await _repository.getUser();
    if (isClosed) return;
    await result.when(
      success: (user) async {
        emit(
          AppState.authenticated(
            user: user,
            settings: state.platformSettings,
          ),
        );
        await registerDeviceToken();
      },
      failure: (error) async {
        if (isSessionRejected(error)) {
          // The server rejected the token: the session is over.
          await storage?.deleteAccessToken();
          if (isClosed) return;
          emit(AppState.unAuthenticated(state.platformSettings));
          return;
        }
        // No connection, a timeout or a server error: the session may
        // well be valid. Keep the token, never sign out.
        if (previous != null) {
          // A re-check of a running session: stay signed in as before.
          emit(
            AppState.authenticated(
              user: previous.user,
              settings: state.platformSettings,
            ),
          );
          return;
        }
        // Cold start: the connection error screen offers Retry.
        emit(AppState.connectionError(state.user, state.platformSettings));
      },
    );
  }

  /// Sends this device's FCM token to the backend for the signed-in user
  /// (after sign-in, and again once push permission is granted). Never
  /// throws; skips a token already registered in this session.
  Future<void> registerDeviceToken() async {
    if (state.status != AuthStatus.authenticated) return;
    final deletion = _pendingTokenDeletion;
    if (deletion != null) await deletion;
    String? fcmToken;
    try {
      fcmToken = await _notifications.getToken();
    } catch (e) {
      log('FCM token unavailable: $e');
    }
    if (isClosed || state.status != AuthStatus.authenticated) return;
    if (fcmToken == null || fcmToken.isEmpty) {
      // No token — most common causes: user denied push permission,
      // iOS Simulator without APNs simulation, or Firebase not fully
      // initialized. Backend won't be able to reach this device.
      log('FCM token is null/empty — backend cannot push to this device');
      return;
    }
    if (fcmToken == _registeredFcmToken) return;
    log('FCM token obtained (${fcmToken.length} chars) — registering '
        'with backend');
    try {
      await updateDeviceToken(fcmToken);
      _registeredFcmToken = fcmToken;
      log('FCM token registered with backend successfully');
    } catch (e, s) {
      log('FCM token registration FAILED: $e', error: e, stackTrace: s);
    }
  }

  /// Asks for push permission (once a signed-in user reaches the main
  /// screen) and, when granted, registers the FCM token. Never throws.
  Future<void> enablePushNotifications() async {
    if (state.status != AuthStatus.authenticated) return;
    final granted = await _notifications.requestPermission();
    if (isClosed || !granted) return;
    await registerDeviceToken();
  }

  /// Signs out locally at once, then tells the server in the background.
  ///
  /// Order matters:
  /// 1. appointment location sharing stops while the token still works
  ///    (bounded; never throws);
  /// 2. local state goes: token, cached data, chat drafts, and the
  ///    unAuthenticated state (the app resets every app-wide cubit and
  ///    shows Landing);
  /// 3. best-effort, bounded, never blocking the UI: this device's FCM
  ///    token is deleted, and `POST /user/logout` is sent with the token
  ///    captured in step 1.
  Future<void> onLogout() async {
    if (_signingOut) return;
    _signingOut = true;
    try {
      // Snapshot the departing user id before the state is torn down — used
      // below to wipe their chat drafts so the next user on this device
      // can't see them.
      final departingUserId = state.user.id?.toString();
      final storage = _localStorage;
      final departingToken = storage?.accessToken;

      try {
        await _stopLocationSharing().timeout(const Duration(seconds: 6));
      } catch (e) {
        log('AppCubit: stopping location sharing failed: $e');
      }

      // Clear the stored access token (and the session's cached data) so it
      // can't be attached to later (guest-mode) requests.
      try {
        await storage?.clearData();
      } catch (e) {
        log('AppCubit: clearing local data failed: $e');
        await storage?.deleteAccessToken();
      }
      if (departingUserId != null) {
        try {
          unawaited(ChatDraftService.instance.clearAllForUser(departingUserId));
        } catch (e) {
          log('AppCubit: chat drafts not cleared: $e');
        }
      }
      _registeredFcmToken = null;
      // This device must stop receiving the signed-out account's pushes.
      // The next sign-in waits for this and registers a fresh token.
      final deletion = _notifications
          .deleteToken()
          .timeout(const Duration(seconds: 5))
          .catchError((Object e) => log('FCM deleteToken: $e'));
      _pendingTokenDeletion = deletion;
      unawaited(
        deletion.whenComplete(() {
          if (identical(_pendingTokenDeletion, deletion)) {
            _pendingTokenDeletion = null;
          }
        }),
      );

      if (!isClosed) {
        emit(AppState.unAuthenticated(state.platformSettings));
      }

      if (departingToken != null) {
        pendingServerLogout = _repository
            .logout(accessToken: departingToken)
            .timeout(_serverLogoutTimeout)
            .then<void>((_) {})
            .catchError((Object e) => log('Server logout not confirmed: $e'));
        unawaited(pendingServerLogout);
      }
    } finally {
      _signingOut = false;
    }
  }

  void onUpdateUser() {
    _getUserDetails();
  }

  Future<void> updateDeviceToken(String fcmToken) async {
    await _repository.updateUser(fcmToken: fcmToken);
  }

  void setGuestUser() {
    // Any leftover access token from a prior session must not be attached to
    // requests made in guest mode — that has caused the backend to 500 on
    // otherwise-anonymous list endpoints.
    unawaited(_localStorage?.deleteAccessToken());
    emit(AppState.guest(settings: state.platformSettings));
  }
}
