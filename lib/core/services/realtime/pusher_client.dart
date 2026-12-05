import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:snip_fair/core/services/realtime/realtime_log.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// A text WebSocket. A seam so the Pusher client is tested without a network.
abstract class RealtimeSocket {
  Stream<String> get messages;
  void send(String data);
  Future<void> close();
}

typedef RealtimeSocketConnector = Future<RealtimeSocket> Function(Uri uri);

/// Signs a private-channel subscription (POST /api/broadcasting/auth).
/// Returns the `auth` string Pusher expects.
typedef PusherChannelAuthorizer = Future<String> Function(
  String socketId,
  String channelName,
);

/// The default connector: a real WebSocket.
Future<RealtimeSocket> connectWebSocket(Uri uri) async {
  final channel = WebSocketChannel.connect(uri);
  await channel.ready;
  return _ChannelSocket(channel);
}

class _ChannelSocket implements RealtimeSocket {
  _ChannelSocket(this._channel);

  final WebSocketChannel _channel;

  @override
  Stream<String> get messages =>
      _channel.stream.map((event) => event is String ? event : '$event');

  @override
  void send(String data) => _channel.sink.add(data);

  @override
  Future<void> close() async => _channel.sink.close();
}

enum PusherConnectionState { idle, connecting, connected, reconnecting, closed }

/// One event received on a subscribed channel. [data] is the decoded JSON
/// payload (Pusher sends it as a string), or an empty map.
class PusherEvent {
  const PusherEvent(this.channel, this.name, this.data);

  final String channel;
  final String name;
  final Map<String, dynamic> data;
}

/// A minimal Pusher Channels protocol 7 client: connect, sign and subscribe
/// to private channels, answer pings, and reconnect with exponential backoff
/// plus jitter, resubscribing every channel. Only what the app needs; no
/// presence channels and no client events.
class PusherClient {
  PusherClient({
    required this.endpoint,
    required PusherChannelAuthorizer authorizer,
    RealtimeSocketConnector? connector,
    Random? random,
    this.baseDelay = const Duration(seconds: 1),
    this.maxDelay = const Duration(seconds: 60),
    this.pongTimeout = const Duration(seconds: 30),
  })  : _authorizer = authorizer,
        _connector = connector ?? connectWebSocket,
        _random = random ?? Random();

  /// `wss://ws-<cluster>.pusher.com/app/<key>?protocol=7&...`
  final Uri endpoint;
  final Duration baseDelay;
  final Duration maxDelay;
  final Duration pongTimeout;
  final PusherChannelAuthorizer _authorizer;
  final RealtimeSocketConnector _connector;
  final Random _random;

  final _events = StreamController<PusherEvent>.broadcast();
  final _states = StreamController<PusherConnectionState>.broadcast();
  final _confirmed = StreamController<String>.broadcast();

  /// Channels the caller wants; resubscribed after every reconnect.
  final Set<String> _wanted = {};

  /// Channels the server confirmed on the current connection.
  final Set<String> _subscribed = {};

  RealtimeSocket? _socket;
  StreamSubscription<String>? _socketSub;
  String? _socketId;
  Timer? _reconnectTimer;
  Timer? _activityTimer;
  Timer? _pongTimer;
  Duration _activityTimeout = const Duration(seconds: 120);
  int _attempt = 0;
  bool _stopped = true;
  int _generation = 0;
  PusherConnectionState _state = PusherConnectionState.idle;

  Stream<PusherEvent> get events => _events.stream;
  Stream<PusherConnectionState> get states => _states.stream;

  /// Channels as the server confirms their subscription.
  Stream<String> get subscriptionsConfirmed => _confirmed.stream;
  PusherConnectionState get state => _state;
  String? get socketId => _socketId;

  /// Whether [channel] is subscribed on the live connection.
  bool isSubscribed(String channel) =>
      _state == PusherConnectionState.connected &&
      _subscribed.contains(channel);

  /// Starts (or keeps) the connection. Safe to call repeatedly.
  Future<void> connect() async {
    if (!_stopped) return;
    _stopped = false;
    _attempt = 0;
    await _open();
  }

  /// Closes the connection and stops reconnecting. Subscriptions are kept as
  /// wishes, so a later [connect] restores them; call [unsubscribeAll] to
  /// forget them (sign-out).
  Future<void> disconnect() async {
    _stopped = true;
    _generation++;
    _cancelTimers();
    _subscribed.clear();
    _socketId = null;
    await _closeSocket();
    _setState(PusherConnectionState.closed);
  }

  void subscribe(String channel) {
    if (!_wanted.add(channel)) return;
    if (_state == PusherConnectionState.connected) {
      unawaited(_subscribe(channel));
    }
  }

  void unsubscribe(String channel) {
    _wanted.remove(channel);
    if (_subscribed.remove(channel)) {
      _send({'event': 'pusher:unsubscribe', 'data': {'channel': channel}});
    }
  }

  void unsubscribeAll() {
    for (final channel in _wanted.toList()) {
      unsubscribe(channel);
    }
  }

  Future<void> dispose() async {
    await disconnect();
    _wanted.clear();
    await _events.close();
    await _states.close();
    await _confirmed.close();
  }

  // ---------------------------------------------------------------------------

  /// The app key (last path segment of [endpoint]); only used to mask it
  /// out of logged error messages.
  String? get _appKey =>
      endpoint.pathSegments.isEmpty ? null : endpoint.pathSegments.last;

  String _redact(Object error) => redactRealtime('$error', _appKey);

  Future<void> _open() async {
    if (_stopped) return;
    final generation = ++_generation;
    _setState(
      _attempt == 0
          ? PusherConnectionState.connecting
          : PusherConnectionState.reconnecting,
    );
    realtimeLog('WebSocket connecting to ${endpoint.host} (attempt $_attempt)');
    try {
      final socket = await _connector(endpoint);
      if (_stopped || generation != _generation) {
        await socket.close();
        return;
      }
      realtimeLog('WebSocket open; waiting for pusher:connection_established');
      _socket = socket;
      _socketSub = socket.messages.listen(
        (raw) => _onMessage(raw, generation),
        onError: (Object e) {
          realtimeLog('WebSocket error: ${e.runtimeType}: ${_redact(e)}');
          _onDropped(generation);
        },
        onDone: () {
          if (generation == _generation) realtimeLog('WebSocket closed');
          _onDropped(generation);
        },
        cancelOnError: true,
      );
    } catch (e) {
      realtimeLog('WebSocket connect failed: ${e.runtimeType}: ${_redact(e)}');
      _scheduleReconnect(generation);
    }
  }

  void _onMessage(String raw, int generation) {
    if (generation != _generation) return;
    _resetActivityTimer();
    final Map<String, dynamic> message;
    try {
      message = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return;
    }
    final event = message['event']?.toString();
    final channel = message['channel']?.toString();
    final data = _decodeData(message['data']);

    switch (event) {
      case 'pusher:connection_established':
        _socketId = data['socket_id']?.toString();
        final timeout = int.tryParse('${data['activity_timeout'] ?? ''}');
        if (timeout != null && timeout > 0) {
          _activityTimeout = Duration(seconds: timeout);
        }
        _attempt = 0;
        _subscribed.clear();
        realtimeLog(
          'Pusher connection established (socket id received: '
          '${_socketId != null}, activity timeout '
          '${_activityTimeout.inSeconds}s); '
          'subscribing ${_wanted.length} channel(s)',
        );
        _setState(PusherConnectionState.connected);
        _resetActivityTimer();
        for (final wanted in _wanted) {
          unawaited(_subscribe(wanted));
        }
      case 'pusher_internal:subscription_succeeded':
        if (channel != null && _wanted.contains(channel)) {
          realtimeLog('subscribed to $channel');
          _subscribed.add(channel);
          if (!_confirmed.isClosed) _confirmed.add(channel);
        }
      case 'pusher:ping':
        _send({'event': 'pusher:pong', 'data': <String, dynamic>{}});
      case 'pusher:pong':
        _pongTimer?.cancel();
      case 'pusher:error':
        _onServerError(data, generation);
      case 'pusher:subscription_error':
      case 'pusher_internal:subscription_error':
        realtimeLog(
          'subscription to $channel refused by Pusher '
          '(type ${data['type'] ?? '-'}, status ${data['status'] ?? '-'})',
        );
        if (channel != null) _subscribed.remove(channel);
      default:
        if (event == null || channel == null || event.startsWith('pusher')) {
          return;
        }
        if (!_subscribed.contains(channel)) {
          realtimeLog('ignored "$event" on unsubscribed channel $channel');
          return;
        }
        if (!_events.isClosed) _events.add(PusherEvent(channel, event, data));
    }
  }

  /// 4000-4099: do not reconnect (e.g. bad app key); 4100-4199: reconnect
  /// after a delay; anything else: reconnect.
  void _onServerError(Map<String, dynamic> data, int generation) {
    final code = int.tryParse('${data['code'] ?? ''}');
    realtimeLog(
      'Pusher error ${code ?? '(no code)'}: '
      '${_redact('${data['message'] ?? ''}')}',
    );
    if (code != null && code >= 4000 && code < 4100) {
      realtimeLog(
        'not reconnecting: Pusher refused the app (4000-4099; check this '
        "flavor's <PREFIX>_PUSHER_APP_KEY / <PREFIX>_PUSHER_APP_CLUSTER)",
      );
      unawaited(disconnect());
      return;
    }
    if (code != null && code >= 4100) _onDropped(generation);
  }

  Future<void> _subscribe(String channel) async {
    final socketId = _socketId;
    final generation = _generation;
    if (socketId == null) return;
    try {
      final payload = <String, dynamic>{'channel': channel};
      if (channel.startsWith('private-')) {
        realtimeLog('authorising $channel (POST /api/broadcasting/auth)');
        payload['auth'] = await _authorizer(socketId, channel);
        realtimeLog('channel auth OK for $channel');
      }
      // Still the same connection and still wanted?
      if (generation != _generation || !_wanted.contains(channel)) return;
      realtimeLog('sent pusher:subscribe for $channel');
      _send({'event': 'pusher:subscribe', 'data': payload});
    } catch (e) {
      // Authorisation refused or failed: not subscribed. The next reconnect
      // tries again; nothing is shown for a channel we may not read.
      realtimeLog('channel auth FAILED for $channel: ${e.runtimeType}');
    }
  }

  void _onDropped(int generation) {
    if (generation != _generation) return;
    _subscribed.clear();
    _socketId = null;
    unawaited(_closeSocket());
    _scheduleReconnect(generation);
  }

  void _scheduleReconnect(int generation) {
    if (_stopped || generation != _generation) return;
    _cancelTimers();
    _setState(PusherConnectionState.reconnecting);
    final delay = reconnectDelay(_attempt++);
    realtimeLog('reconnecting in ${delay.inMilliseconds} ms');
    _reconnectTimer = Timer(delay, () => unawaited(_open()));
  }

  /// Exponential backoff with full jitter: random in [d/2, d], where
  /// d = min(max, base * 2^attempt).
  Duration reconnectDelay(int attempt) {
    final exp = baseDelay.inMilliseconds * pow(2, min(attempt, 16));
    final capped = min(exp.toDouble(), maxDelay.inMilliseconds.toDouble());
    final jittered = capped / 2 + _random.nextDouble() * capped / 2;
    return Duration(milliseconds: jittered.round());
  }

  void _resetActivityTimer() {
    _activityTimer?.cancel();
    _pongTimer?.cancel();
    if (_stopped) return;
    final generation = _generation;
    _activityTimer = Timer(_activityTimeout, () {
      // Quiet for too long: ping, and reconnect if no pong arrives.
      _send({'event': 'pusher:ping', 'data': <String, dynamic>{}});
      _pongTimer = Timer(pongTimeout, () {
        realtimeLog('no pong within ${pongTimeout.inSeconds}s; reconnecting');
        _onDropped(generation);
      });
    });
  }

  void _send(Map<String, dynamic> message) {
    try {
      _socket?.send(jsonEncode(message));
    } catch (_) {}
  }

  Future<void> _closeSocket() async {
    final sub = _socketSub;
    final socket = _socket;
    _socketSub = null;
    _socket = null;
    await sub?.cancel();
    try {
      await socket?.close();
    } catch (_) {}
  }

  void _cancelTimers() {
    _reconnectTimer?.cancel();
    _activityTimer?.cancel();
    _pongTimer?.cancel();
  }

  void _setState(PusherConnectionState state) {
    if (_state == state) return;
    realtimeLog('connection state: ${_state.name} -> ${state.name}');
    _state = state;
    if (!_states.isClosed) _states.add(state);
  }

  static Map<String, dynamic> _decodeData(Object? raw) {
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return <String, dynamic>{};
  }
}
