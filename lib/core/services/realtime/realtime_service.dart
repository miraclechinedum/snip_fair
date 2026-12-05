import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/push_contract.dart';
import 'package:snip_fair/core/services/realtime/pusher_client.dart';
import 'package:snip_fair/core/services/realtime/realtime_log.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';

/// Where the app's realtime connection goes: the running environment's own
/// public Pusher app, from `.env` ([forEnvironment]). Without a usable
/// configuration realtime is off and the app relies on FCM + polling.
@immutable
class RealtimeConfig {
  const RealtimeConfig({
    required this.key,
    this.cluster = 'mt1',
    this.host,
    this.port,
    this.scheme = 'wss',
  });

  final String key;
  final String cluster;
  final String? host;
  final int? port;
  final String scheme;

  /// The `.env` prefix of each environment (`Environment.dev`, `staging`,
  /// `prod`). Each build reads only its own `<PREFIX>_PUSHER_*` values.
  static const prefixes = {
    'dev': 'DEV',
    'staging': 'STAGING',
    'prod': 'PROD',
  };

  /// The public Pusher app of [environment], from its own `.env` values:
  /// `<PREFIX>_PUSHER_APP_KEY` and `<PREFIX>_PUSHER_APP_CLUSTER` (optional
  /// `<PREFIX>_PUSHER_HOST`, `_PORT`, `_SCHEME` for a self-hosted
  /// Pusher-protocol server).
  ///
  /// Null (realtime off) — never another environment's app — when:
  /// - the environment is unknown or has no key;
  /// - it has neither a cluster nor a host (no silent default cluster);
  /// - its key is also another environment's key: then which app it belongs
  ///   to is unknown, and a production build must never join the
  ///   development app (or the reverse).
  ///
  /// [onDisabled] gets the reason, naming `.env` keys only, never values.
  /// The unprefixed `PUSHER_APP_KEY` / `PUSHER_APP_CLUSTER` are ignored.
  static RealtimeConfig? forEnvironment(
    String environment,
    Map<String, String> env, {
    void Function(String reason)? onDisabled,
  }) {
    RealtimeConfig? off(String reason) {
      onDisabled?.call(reason);
      return null;
    }

    String value(String prefix, String name) =>
        env['${prefix}_PUSHER_$name']?.trim() ?? '';

    final prefix = prefixes[environment];
    if (prefix == null) return off('unknown environment "$environment"');

    final key = value(prefix, 'APP_KEY');
    if (key.isEmpty) return off('${prefix}_PUSHER_APP_KEY is not set');

    final cluster = value(prefix, 'APP_CLUSTER');
    final host = value(prefix, 'HOST');
    if (cluster.isEmpty && host.isEmpty) {
      return off('${prefix}_PUSHER_APP_CLUSTER is not set');
    }

    for (final other in prefixes.values) {
      if (other != prefix && value(other, 'APP_KEY') == key) {
        return off(
          '${prefix}_PUSHER_APP_KEY is the same as ${other}_PUSHER_APP_KEY; '
          'each environment needs its own Pusher app',
        );
      }
    }

    final scheme = value(prefix, 'SCHEME').toLowerCase();
    return RealtimeConfig(
      key: key,
      // Only reached without a cluster when a host is configured, where the
      // cluster is not part of the address.
      cluster: cluster.isEmpty ? 'mt1' : cluster,
      host: host.isEmpty ? null : host,
      port: int.tryParse(value(prefix, 'PORT')),
      scheme: scheme == 'ws' || scheme == 'http' ? 'ws' : 'wss',
    );
  }

  Uri get endpoint => Uri(
        scheme: scheme,
        host: host ?? 'ws-$cluster.pusher.com',
        port: port ?? (scheme == 'ws' ? 80 : 443),
        path: '/app/$key',
        queryParameters: const {
          'protocol': '7',
          'client': 'snipfair-flutter',
          'version': '1.0',
          'flash': 'false',
        },
      );
}

/// The app's foreground realtime channel (docs: Laravel `docs/REALTIME.md`).
///
/// While a user is signed in and the app is in the foreground it holds one
/// connection subscribed to that user's own private channel
/// `private-user.{id}` (Laravel authorises it; nobody can subscribe to
/// someone else's). A `snipfair.changed` event names what changed (ids only)
/// and is turned into refresh topics with the same mapping as FCM pushes
/// ([topicsForPush]); the active screens' cubits refetch through the API.
/// The `change_id` is shared with the push for the same change, so whichever
/// arrives first refreshes and the other is skipped ([SeenChanges]).
///
/// FCM stays responsible for background / closed-app delivery: the socket is
/// closed in the background and on sign-out.
class RealtimeService {
  RealtimeService({
    required SessionStatusHolder session,
    required void Function(Iterable<RefreshTopic>) publish,
    required RealtimeConfig? Function() config,
    required PusherChannelAuthorizer authorizer,
    RealtimeSocketConnector? connector,
    SeenChanges? seen,
  })  : _session = session,
        _publish = publish,
        _config = config,
        _authorizer = authorizer,
        _connector = connector,
        _seen = seen ?? SeenChanges.shared;

  static const changedEvent = 'snipfair.changed';

  /// Refreshed after a reconnect, for events that may have been missed.
  static const catchUpTopics = [
    RefreshTopic.notifications(),
    RefreshTopic.conversations(),
    // The open thread fetches only messages newer than it shows.
    RefreshTopic.activeChat(),
    RefreshTopic.appointments(),
  ];

  final SessionStatusHolder _session;
  final void Function(Iterable<RefreshTopic>) _publish;
  final RealtimeConfig? Function() _config;
  final PusherChannelAuthorizer _authorizer;
  final RealtimeSocketConnector? _connector;
  final SeenChanges _seen;

  final ValueNotifier<bool> _live = ValueNotifier(false);
  PusherClient? _client;
  String? _userId;
  StreamSubscription<SessionStatusHolder>? _sessionSub;
  StreamSubscription<PusherEvent>? _eventSub;
  StreamSubscription<PusherConnectionState>? _stateSub;
  StreamSubscription<String>? _confirmedSub;
  AppLifecycleListener? _lifecycle;
  bool _foreground = true;
  bool _hadConnection = false;
  bool _attached = false;
  Future<void> _pending = Future<void>.value();
  bool _disposed = false;

  /// True while the user's channel is subscribed on a live connection.
  /// Polling uses it to slow down (realtime is the fast path).
  ValueListenable<bool> get live => _live;
  bool get isLive => _live.value;

  @visibleForTesting
  PusherClient? get client => _client;

  /// Follows the session and the app lifecycle from now on.
  void attach({bool observeLifecycle = true}) {
    if (_attached) return;
    _attached = true;
    _sessionSub = _session.changes.listen((_) => unawaited(_evaluate()));
    if (observeLifecycle) {
      _lifecycle = AppLifecycleListener(
        onStateChange: (state) =>
            setForeground(state == AppLifecycleState.resumed),
      );
    }
    unawaited(_evaluate());
  }

  /// The app moved to the foreground / background.
  // ignore: avoid_positional_boolean_parameters
  void setForeground(bool foreground) {
    if (_foreground == foreground) return;
    _foreground = foreground;
    unawaited(_evaluate());
  }

  /// Session and lifecycle changes are applied one at a time: an overlapping
  /// teardown must never cancel the subscriptions of a newer connection.
  Future<void> _evaluate() =>
      _pending = _pending.then((_) => _apply()).catchError((Object _) {});

  Future<void> _apply() async {
    if (_disposed) return;
    final config = _config();
    final userId = _session.isAuthenticated ? _session.userId : null;
    final wanted = config != null && userId != null && userId.isNotEmpty;

    // Signed out or a different user: forget everything of the old session.
    if (_userId != null && _userId != userId) {
      realtimeLog('session changed (signed out or another user): closing');
      await _teardown();
    }
    if (!wanted) {
      if (config == null) {
        realtimeLog('realtime OFF: no Pusher configuration for this flavor '
            '(see the "Realtime off" line above); using push + polling');
      } else {
        realtimeLog('realtime waiting: no signed-in user yet '
            '(session ${_session.status.name})');
      }
      await _teardown();
      return;
    }

    if (_client == null) {
      realtimeLog(
        'realtime starting for user $userId: ${config.endpoint.host}, '
        'channel ${_channelFor(userId)}',
      );
      _userId = userId;
      final client = PusherClient(
        endpoint: config.endpoint,
        authorizer: _authorizer,
        connector: _connector,
      );
      _client = client;
      _eventSub = client.events.listen(_onEvent);
      _stateSub = client.states.listen(_onState);
      _confirmedSub = client.subscriptionsConfirmed.listen((channel) {
        if (channel == _channelFor(userId)) {
          realtimeLog('realtime LIVE on $channel');
          _live.value = true;
        }
      });
      client.subscribe(_channelFor(userId));
    }

    final client = _client!;
    if (_foreground) {
      await client.connect();
    } else {
      // Background: FCM delivers; the socket would be killed anyway.
      if (client.state != PusherConnectionState.closed) {
        realtimeLog('app in background: socket closed (FCM delivers)');
      }
      await client.disconnect();
      _live.value = false;
    }
  }

  String _channelFor(String userId) => 'private-user.$userId';

  void _onState(PusherConnectionState state) {
    final connected = state == PusherConnectionState.connected;
    if (!connected) _live.value = false;
    if (connected) {
      // A reconnect: events sent while the socket was down were missed.
      if (_hadConnection) {
        realtimeLog('reconnected: catching up on missed changes');
        _publish(catchUpTopics);
      }
      _hadConnection = true;
    }
  }

  void _onEvent(PusherEvent event) {
    final userId = _userId;
    if (userId == null ||
        event.name != changedEvent ||
        event.channel != _channelFor(userId)) {
      realtimeLog('ignored "${event.name}" on ${event.channel} '
          '(the app acts on $changedEvent only)');
      return;
    }
    final changeId = pushChangeId(event.data);
    // Metadata only: ids and the event name, never other payload content.
    final summary = 'type=${pushType(event.data) ?? '-'} '
        'event=${pushEvent(event.data) ?? '-'} '
        'id=${pushIdentifier(event.data) ?? '-'} '
        'change_id=${changeId ?? '-'}';
    if (!_seen.firstTime(changeId)) {
      realtimeLog('received $changedEvent ($summary): already handled '
          '(push for the same change arrived first), skipped');
      return;
    }
    try {
      final topics = topicsForPush(event.data);
      realtimeLog('received $changedEvent ($summary) -> refresh '
          '${topics.map(_describe).join(', ')}');
      _publish(topics);
    } catch (e) {
      realtimeLog('refresh publish failed: ${e.runtimeType}');
    }
  }

  static String _describe(RefreshTopic topic) =>
      topic.id == null ? topic.kind.name : '${topic.kind.name}(${topic.id})';

  Future<void> _teardown() async {
    final client = _client;
    _client = null;
    _userId = null;
    _hadConnection = false;
    _live.value = false;
    // Taken before any await, so only this session's listeners are cancelled.
    final events = _eventSub;
    final states = _stateSub;
    final confirmed = _confirmedSub;
    _eventSub = null;
    _stateSub = null;
    _confirmedSub = null;
    await events?.cancel();
    await states?.cancel();
    await confirmed?.cancel();
    if (client != null) {
      client.unsubscribeAll();
      await client.dispose();
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    await _sessionSub?.cancel();
    _lifecycle?.dispose();
    await _pending;
    await _teardown();
    _live.dispose();
  }
}
