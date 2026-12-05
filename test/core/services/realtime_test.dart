import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/models/remote/simple_response.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/chat_message_list/chat_message.dart';
import 'package:snip_fair/core/domain/entities/chat_message_list/chat_message_list.dart';
import 'package:snip_fair/core/domain/entities/notifications_list/notification_datum.dart';
import 'package:snip_fair/core/domain/entities/notifications_list/notifications_list.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/network/retry_policy.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/app_refresh_coordinator.dart';
import 'package:snip_fair/core/services/notification_service.dart';
import 'package:snip_fair/core/services/push_contract.dart';
import 'package:snip_fair/core/services/realtime/pusher_client.dart';
import 'package:snip_fair/core/services/realtime/realtime_service.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/features/conversations/cubit/conversations_cubit.dart';
import 'package:snip_fair/features/notifications/cubit/notifications_cubit.dart';

class _MockProfileRepository extends Mock implements ProfileRepository {}

/// An in-memory socket: the test plays the Pusher server.
class _FakeSocket implements RealtimeSocket {
  final _incoming = StreamController<String>();
  final sent = <Map<String, dynamic>>[];
  bool closed = false;

  @override
  Stream<String> get messages => _incoming.stream;

  @override
  void send(String data) =>
      sent.add(Map<String, dynamic>.from(jsonDecode(data) as Map));

  @override
  Future<void> close() async {
    closed = true;
    if (!_incoming.isClosed) await _incoming.close();
  }

  void serverSends(Map<String, dynamic> message) =>
      _incoming.add(jsonEncode(message));

  void established([String socketId = '123.456']) => serverSends({
        'event': 'pusher:connection_established',
        'data': jsonEncode({'socket_id': socketId, 'activity_timeout': 120}),
      });

  void confirms(String channel) => serverSends({
        'event': 'pusher_internal:subscription_succeeded',
        'channel': channel,
        'data': '{}',
      });

  void drop() => _incoming.close();

  Iterable<Map<String, dynamic>> named(String event) =>
      sent.where((m) => m['event'] == event);
}

class _Server {
  final sockets = <_FakeSocket>[];
  final uris = <Uri>[];
  bool refuse = false;

  _FakeSocket get last => sockets.last;

  Future<RealtimeSocket> connect(Uri uri) async {
    uris.add(uri);
    if (refuse) throw StateError('offline');
    final socket = _FakeSocket();
    sockets.add(socket);
    return socket;
  }
}

Future<void> _settle() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

Map<String, dynamic> _changed(String channel, Map<String, dynamic> payload) => {
      'event': 'snipfair.changed',
      'channel': channel,
      'data': jsonEncode(payload),
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const config = RealtimeConfig(key: 'app-key', cluster: 'eu');

  group('RealtimeConfig', () {
    test('needs a key; Pusher endpoint from the cluster', () {
      expect(RealtimeConfig.forEnvironment('dev', const {}), isNull);
      expect(
        RealtimeConfig.forEnvironment(
          'dev',
          const {'DEV_PUSHER_APP_KEY': ' ', 'DEV_PUSHER_APP_CLUSTER': 'eu'},
        ),
        isNull,
      );
      final uri = RealtimeConfig.forEnvironment(
        'dev',
        const {'DEV_PUSHER_APP_KEY': 'k', 'DEV_PUSHER_APP_CLUSTER': 'eu'},
      )!.endpoint;
      expect(uri.scheme, 'wss');
      expect(uri.host, 'ws-eu.pusher.com');
      expect(uri.path, '/app/k');
      expect(uri.queryParameters['protocol'], '7');
    });

    test('a self-hosted server can be configured', () {
      final uri = RealtimeConfig.forEnvironment('dev', const {
        'DEV_PUSHER_APP_KEY': 'k',
        'DEV_PUSHER_HOST': 'ws.example.test',
        'DEV_PUSHER_PORT': '6001',
        'DEV_PUSHER_SCHEME': 'ws',
      })!.endpoint;
      expect([uri.scheme, uri.host, uri.port], ['ws', 'ws.example.test', 6001]);
    });
  });

  group('PusherClient', () {
    late _Server server;
    late List<(String, String)> authCalls;
    late PusherClient client;

    setUp(() {
      server = _Server();
      authCalls = [];
      client = PusherClient(
        endpoint: config.endpoint,
        connector: server.connect,
        random: Random(1),
        authorizer: (socketId, channel) async {
          authCalls.add((socketId, channel));
          return 'app-key:signature';
        },
      );
    });

    tearDown(() => client.dispose());

    test('subscribes a private channel with a signature for this socket',
        () async {
      client.subscribe('private-user.9');
      await client.connect();
      server.last.established('1.2');
      await _settle();

      expect(authCalls, [('1.2', 'private-user.9')]);
      final subscribe = server.last.named('pusher:subscribe').single;
      expect(subscribe['data'], {
        'channel': 'private-user.9',
        'auth': 'app-key:signature',
      });
      server.last.confirms('private-user.9');
      await _settle();
      expect(client.isSubscribed('private-user.9'), isTrue);
    });

    test('delivers events of subscribed channels only', () async {
      final events = <PusherEvent>[];
      client.events.listen(events.add);
      client.subscribe('private-user.9');
      await client.connect();
      server.last
        ..established()
        ..confirms('private-user.9');
      await _settle();

      server.last
        ..serverSends(_changed('private-user.9', {'type': 'chat'}))
        ..serverSends(_changed('private-user.10', {'type': 'chat'}));
      await _settle();

      expect(events, hasLength(1));
      expect(events.single.data, {'type': 'chat'});
    });

    test('answers pings', () async {
      await client.connect();
      server.last
        ..established()
        ..serverSends({'event': 'pusher:ping', 'data': '{}'});
      await _settle();
      expect(server.last.named('pusher:pong'), hasLength(1));
    });

    test('reconnects after a drop and resubscribes, once per channel',
        () async {
      await client.dispose();
      client = PusherClient(
        endpoint: config.endpoint,
        connector: server.connect,
        baseDelay: const Duration(milliseconds: 2),
        maxDelay: const Duration(milliseconds: 4),
        authorizer: (socketId, channel) async {
          authCalls.add((socketId, channel));
          return 'app-key:signature';
        },
      );
      client
        ..subscribe('private-user.9')
        ..subscribe('private-user.9');
      await client.connect();
      server.last
        ..established('1.1')
        ..confirms('private-user.9');
      await _settle();
      expect(server.last.named('pusher:subscribe'), hasLength(1));

      server.last.drop();
      await _settle();
      expect(client.state, PusherConnectionState.reconnecting);
      expect(client.isSubscribed('private-user.9'), isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await _settle();
      expect(server.sockets, hasLength(2), reason: 'a new socket');
      server.last.established('2.2');
      await _settle();
      expect(authCalls.last, ('2.2', 'private-user.9'), reason: 're-signed');
      expect(server.last.named('pusher:subscribe'), hasLength(1));
    });

    test('a bad-app-key error stops reconnecting', () async {
      await client.connect();
      server.last.serverSends({
        'event': 'pusher:error',
        'data': {'code': 4001, 'message': 'App key not in this cluster'},
      });
      await _settle();
      expect(client.state, PusherConnectionState.closed);
      expect(server.sockets, hasLength(1));
    });

    test('a refused channel authorisation subscribes nothing', () async {
      final refusing = PusherClient(
        endpoint: config.endpoint,
        connector: server.connect,
        authorizer: (_, __) async => throw StateError('403'),
      );
      refusing.subscribe('private-user.10');
      await refusing.connect();
      server.last.established();
      await _settle();
      expect(server.last.named('pusher:subscribe'), isEmpty);
      await refusing.dispose();
    });

    test('backoff is exponential, capped and jittered', () {
      for (var attempt = 0; attempt < 12; attempt++) {
        final full = min(1000 * pow(2, attempt), 60000).toDouble();
        final delay = client.reconnectDelay(attempt).inMilliseconds;
        expect(delay, inInclusiveRange((full / 2).floor(), full.ceil()));
      }
    });

    test('disconnect closes the socket and stops reconnecting', () async {
      await client.connect();
      server.last.established();
      await _settle();
      await client.disconnect();
      expect(server.last.closed, isTrue);
      expect(client.state, PusherConnectionState.closed);
    });
  });

  group('RealtimeService', () {
    late _Server server;
    late SessionStatusHolder session;
    late List<RefreshTopic> published;
    late RealtimeService service;
    late SeenChanges seen;
    RealtimeConfig? configured;

    setUp(() {
      server = _Server();
      session = SessionStatusHolder();
      published = [];
      seen = SeenChanges();
      configured = config;
      service = RealtimeService(
        session: session,
        publish: published.addAll,
        config: () => configured,
        authorizer: (_, __) async => 'app-key:signature',
        connector: server.connect,
        seen: seen,
      )..attach(observeLifecycle: false);
    });

    tearDown(() => service.dispose());

    Future<void> signIn(String userId) async {
      session.update(
        status: AuthStatus.authenticated,
        role: 'customer',
        userId: userId,
      );
      await _settle();
      server.last
        ..established()
        ..confirms('private-user.$userId');
      await _settle();
    }

    test("connects after sign-in to the user's own channel only", () async {
      expect(server.sockets, isEmpty, reason: 'nothing before sign-in');
      await signIn('9');

      final subscribed = server.last
          .named('pusher:subscribe')
          .map((m) => (m['data'] as Map)['channel'])
          .toList();
      expect(subscribed, ['private-user.9']);
      expect(service.isLive, isTrue);
    });

    test('a change refreshes what it names, through the push mapping',
        () async {
      await signIn('9');
      server.last.serverSends(
        _changed('private-user.9', {
          'change_id': 'c-1',
          'type': 'appointment',
          'event': 'appointment.approved',
          'type_identifier': '42',
        }),
      );
      await _settle();

      expect(
        published.toSet(),
        topicsForPush(const {
          'type': 'appointment',
          'event': 'appointment.approved',
          'type_identifier': '42',
        }),
      );
      expect(published, contains(const RefreshTopic.appointmentDetail('42')));
    });

    test('the same change twice, or via FCM after realtime, refreshes once',
        () async {
      await signIn('9');
      final change = {
        'change_id': 'c-2',
        'type': 'chat',
        'event': 'chat.message',
        'type_identifier': '5',
      };
      server.last
        ..serverSends(_changed('private-user.9', change))
        ..serverSends(_changed('private-user.9', change));
      await _settle();
      final afterRealtime = published.length;
      expect(afterRealtime, greaterThan(0));

      // The FCM push for the same change: no second refresh.
      final fcmPublished = <RefreshTopic>[];
      final displayed = <String?>[];
      final fcm = NotificationService.forTesting(
        publishTopics: fcmPublished.addAll,
        display: ({required id, title, body, payload}) async =>
            displayed.add(title),
      );
      // ignore: invalid_use_of_visible_for_testing_member
      SeenChanges.shared.clear();
      // The service under test uses its own SeenChanges; mirror the app,
      // where both share SeenChanges.shared.
      SeenChanges.shared.firstTime('c-2');
      await fcm.handleForegroundMessage(
        {...change, 'title': 'New message', 'body': 'Open the chat'},
        messageId: 'fcm-1',
      );
      expect(fcmPublished, isEmpty, reason: 'already refreshed');
      expect(displayed, ['New message'], reason: 'the banner still shows');
      expect(published.length, afterRealtime);
    });

    test('ignores other events and other channels', () async {
      await signIn('9');
      server.last
        ..serverSends({
          'event': 'message.sent',
          'channel': 'private-user.9',
          'data': '{}',
        })
        ..serverSends(_changed('private-user.10', {'type': 'wallet'}));
      await _settle();
      expect(published, isEmpty);
    });

    test('background closes the socket; foreground reconnects', () async {
      await signIn('9');
      service.setForeground(false);
      await _settle();
      expect(server.last.closed, isTrue);
      expect(service.isLive, isFalse);

      service.setForeground(true);
      await _settle();
      expect(server.sockets, hasLength(2));
    });

    test('a reconnect refreshes what may have been missed', () async {
      await signIn('9');
      published.clear();
      service.setForeground(false);
      await _settle();
      service.setForeground(true);
      await _settle();
      server.last
        ..established()
        ..confirms('private-user.9');
      await _settle();
      expect(published, containsAll(RealtimeService.catchUpTopics));
    });

    test('sign-out unsubscribes and disconnects; no events afterwards',
        () async {
      await signIn('9');
      final socket = server.last;
      session.update(status: AuthStatus.unAuthenticated);
      await _settle();

      expect(socket.named('pusher:unsubscribe'), hasLength(1));
      expect(socket.closed, isTrue);
      expect(service.isLive, isFalse);
      expect(service.client, isNull);
    });

    test('another account on the device gets its own channel', () async {
      await signIn('9');
      session.update(
        status: AuthStatus.authenticated,
        role: 'stylist',
        userId: '10',
      );
      await _settle();
      server.last.established();
      await _settle();

      final channels = server.last
          .named('pusher:subscribe')
          .map((m) => (m['data'] as Map)['channel'])
          .toList();
      expect(channels, ['private-user.10']);
    });

    test('no Pusher key: never connects (FCM + polling only)', () async {
      configured = null;
      session.update(
        status: AuthStatus.authenticated,
        role: 'customer',
        userId: '9',
      );
      await _settle();
      expect(server.sockets, isEmpty);
      expect(service.isLive, isFalse);
    });
  });

  group('a realtime change reaches the active screen\'s cubit', () {
    test('notifications list and badge refetch', () async {
      final repo = _MockProfileRepository();
      when(() => repo.getNotifications(
            page: any(named: 'page'),
            perPage: any(named: 'perPage'),
          )).thenAnswer(
        (_) async => ApiResult.success(
          data: NotificationsList(data: [NotificationDatum(id: 1, isRead: false)]),
        ),
      );
      when(repo.getUnreadNotificationsCount)
          .thenAnswer((_) async => const ApiResult.success(data: 7));
      final bus = AppRefreshBus();
      final session = SessionStatusHolder()
        ..update(status: AuthStatus.authenticated, role: 'customer', userId: '9');
      // The app-wide cubit the bell and the screen watch.
      final cubit = NotificationsCubit(repo, refreshBus: bus, sessionStatus: session);
      final server = _Server();
      final service = RealtimeService(
        session: session,
        publish: bus.publishAll,
        config: () => config,
        authorizer: (_, __) async => 'sig',
        connector: server.connect,
        seen: SeenChanges(),
      )..attach(observeLifecycle: false);
      await _settle();
      server.last
        ..established()
        ..confirms('private-user.9')
        ..serverSends(
          _changed('private-user.9', {
            'change_id': 'c-9',
            'type': 'wallet',
            'event': 'wallet.credited',
          }),
        );
      await _settle();
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(cubit.unreadCount, 7);
      expect(cubit.state.notificationsListState.data, hasLength(1));
      await service.dispose();
      await cubit.close();
      await bus.dispose();
    });
  });

  group('NotificationsCubit', () {
    late _MockProfileRepository repo;
    late NotificationsCubit cubit;

    setUp(() {
      repo = _MockProfileRepository();
      cubit = NotificationsCubit(repo);
      when(() => repo.getNotifications(
            page: any(named: 'page'),
            perPage: any(named: 'perPage'),
          )).thenAnswer(
        (_) async => ApiResult.success(
          data: NotificationsList(
            data: [
              NotificationDatum(id: 1, isRead: false),
              NotificationDatum(id: 2, isRead: false),
              NotificationDatum(id: 3, isRead: true),
            ],
          ),
        ),
      );
      when(repo.getUnreadNotificationsCount)
          .thenAnswer((_) async => const ApiResult.success(data: 40));
    });

    tearDown(() => cubit.close());

    test('the badge is the server count, not the loaded page', () async {
      await cubit.fetchNotifications(isInitial: true);
      expect(cubit.unreadCount, 2, reason: 'before the count is known');
      await cubit.fetchUnreadCount();
      expect(cubit.unreadCount, 40);
    });

    test('mark read: list and badge at once, then the server count',
        () async {
      await cubit.fetchNotifications(isInitial: true);
      await cubit.fetchUnreadCount();
      final gate = Completer<ApiResult<SimpleResponse>>();
      when(() => repo.markNotificationAsRead('1'))
          .thenAnswer((_) => gate.future);

      final marking = cubit.markNotificationAsRead(1);
      await _settle();
      expect(cubit.state.notificationsListState.data!.first.isRead, isTrue);
      expect(cubit.unreadCount, 39);

      when(repo.getUnreadNotificationsCount)
          .thenAnswer((_) async => const ApiResult.success(data: 39));
      gate.complete(ApiResult.success(data: SimpleResponse.fromJson({})));
      await marking;
      expect(cubit.unreadCount, 39);

      // Marking it again does nothing (no double decrement).
      await cubit.markNotificationAsRead(1);
      verify(() => repo.markNotificationAsRead('1')).called(1);
      expect(cubit.unreadCount, 39);
    });

    test('a failed mark read puts it back', () async {
      await cubit.fetchNotifications(isInitial: true);
      await cubit.fetchUnreadCount();
      when(() => repo.markNotificationAsRead('2')).thenAnswer(
        (_) async => const ApiResult.failure(
          error: RemoteException.timeoutError(),
        ),
      );
      await cubit.markNotificationAsRead(2);
      expect(cubit.state.notificationsListState.data![1].isRead, isFalse);
      expect(cubit.unreadCount, 40);
    });

    test('mark all read zeroes the badge; failure restores it', () async {
      await cubit.fetchNotifications(isInitial: true);
      await cubit.fetchUnreadCount();
      when(repo.markAllNotificationsAsRead).thenAnswer(
        (_) async => const ApiResult.failure(
          error: RemoteException.timeoutError(),
        ),
      );
      expect(await cubit.markAllAsRead(), isFalse);
      expect(cubit.unreadCount, 40);

      when(repo.markAllNotificationsAsRead).thenAnswer(
        (_) async => ApiResult.success(data: SimpleResponse.fromJson({})),
      );
      when(repo.getUnreadNotificationsCount)
          .thenAnswer((_) async => const ApiResult.success(data: 0));
      expect(await cubit.markAllAsRead(), isTrue);
      expect(cubit.unreadCount, 0);
      expect(
        cubit.state.notificationsListState.data!.every((n) => n.isRead!),
        isTrue,
      );
    });

    test('a count that arrives after sign-out is dropped', () async {
      final gate = Completer<ApiResult<int>>();
      when(repo.getUnreadNotificationsCount).thenAnswer((_) => gate.future);
      final fetching = cubit.fetchUnreadCount();
      cubit.onLogout();
      gate.complete(const ApiResult.success(data: 12));
      await fetching;
      expect(cubit.state.unreadCount, isNull);
    });
  });

  group('chat', () {
    late _MockProfileRepository repo;
    late ConversationsCubit cubit;
    var live = false;

    ChatMessageList thread(List<ChatMessage> messages) =>
        ChatMessageList(data: messages);

    final toasts = <String>[];
    const toastChannel = MethodChannel('PonnamKarthik/fluttertoast');

    setUpAll(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(toastChannel, (call) async {
        if (call.method == 'showToast') {
          toasts.add((call.arguments as Map)['msg'].toString());
        }
        return true;
      });
    });

    tearDownAll(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(toastChannel, null);
    });

    setUp(() {
      toasts.clear();
      live = false;
      repo = _MockProfileRepository();
      cubit = ConversationsCubit(repo, isRealtimeLive: () => live);
      when(() => repo.getChatMessages(any(), afterId: any(named: 'afterId'))).thenAnswer(
        (_) async => ApiResult.success(
          data: thread([
            ChatMessage(id: 2, conversationId: '11', senderId: '8', isRead: false),
            ChatMessage(id: 1, conversationId: '11', senderId: '8', isRead: false),
          ]),
        ),
      );
      when(repo.getChatConversations)
          .thenAnswer((_) async => const ApiResult.success(data: []));
      when(repo.getConversationsUnreadCount)
          .thenAnswer((_) async => const ApiResult.success(data: 2));
    });

    tearDown(() => cubit.close());

    test('a failed send removes the bubble and hands the text back', () async {
      await cubit.openConversation('11');
      when(() => repo.sendMessage(
            conversationId: any(named: 'conversationId'),
            text: any(named: 'text'),
          )).thenAnswer(
        (_) async => const ApiResult.failure(
          error: RemoteException.timeoutError(),
        ),
      );

      final sent = await cubit.handleSendMessage(
        text: 'see you at 10',
        conversationId: '11',
        currentUserId: '7',
        otherUserId: '8',
      );

      expect(sent, isFalse);
      expect(toasts, ["Message not sent. It's back in the box — try again."]);
      expect(
        cubit.state.chatMessagesState.data!.where((m) => m.text == 'see you at 10'),
        isEmpty,
      );
      verify(() => repo.sendMessage(conversationId: '11', text: 'see you at 10'))
          .called(1);
      cubit.closeConversation('11');
    });

    test('local bubbles never reuse a real message id', () async {
      await cubit.openConversation('11');
      final gate = Completer<ApiResult<SimpleResponse>>();
      when(() => repo.sendMessage(
            conversationId: any(named: 'conversationId'),
            text: any(named: 'text'),
          )).thenAnswer((_) => gate.future);

      unawaited(cubit.handleSendMessage(
        text: 'a', conversationId: '11', currentUserId: '7', otherUserId: '8',
      ));
      unawaited(cubit.handleSendMessage(
        text: 'b', conversationId: '11', currentUserId: '7', otherUserId: '8',
      ));
      await _settle();
      final ids = cubit.state.chatMessagesState.data!.map((m) => m.id).toList();
      expect(ids.toSet(), hasLength(ids.length), reason: 'unique');
      expect(ids.where((id) => (id ?? 0) < 0), hasLength(2));
      gate.complete(ApiResult.success(data: SimpleResponse.fromJson({})));
      await _settle();
      cubit.closeConversation('11');
    });

    test('a failing mark-read backs off instead of looping', () async {
      var now = DateTime(2026, 11, 28, 12);
      cubit.clock = () => now;
      await cubit.openConversation('11');
      when(() => repo.markMessageAsRead(
            conversationId: any(named: 'conversationId'),
            messageId: any(named: 'messageId'),
          )).thenAnswer(
        (_) async => const ApiResult.failure(
          error: RemoteException.timeoutError(),
        ),
      );

      await cubit.markConversationAsRead('11', currentUserId: '7');
      // The server copy comes back unread; the screen asks again at once.
      await cubit.fetchChatMessages('11', silent: true);
      await cubit.markConversationAsRead('11', currentUserId: '7');
      await cubit.markConversationAsRead('11', currentUserId: '7');
      verify(() => repo.markMessageAsRead(
            conversationId: '11',
            messageId: '2',
          )).called(1);

      now = now.add(ConversationsCubit.readRetryBackoff);
      await cubit.markConversationAsRead('11', currentUserId: '7');
      verify(() => repo.markMessageAsRead(
            conversationId: '11',
            messageId: any(named: 'messageId'),
          )).called(1);
      cubit.closeConversation('11');
    });

    test('polling slows to a safety net while realtime is live', () {
      fakeAsync((async) {
        cubit.startPollingConversations();
        async.flushMicrotasks();
        clearInteractions(repo);

        async.elapse(const Duration(seconds: 60));
        verify(repo.getConversationsUnreadCount).called(4);

        live = true;
        async.elapse(const Duration(seconds: 60));
        verify(repo.getConversationsUnreadCount).called(1);
        cubit.stopPollingConversations();
      });
    });

    test('sign-out clears the unread badge', () async {
      cubit.startPollingConversations();
      await _settle();
      cubit.stopPollingConversations();
      expect(cubit.state.unreadConversationsCount, 2);
      cubit.onLogout();
      expect(cubit.state.unreadConversationsCount, isNull);
    });
  });

  group('session expiry (401)', () {
    test('reported once per session, only when signed in and listened to',
        () {
      final session = SessionStatusHolder();
      expect(session.markExpired(), isFalse, reason: 'signed out');
      final expired = <void>[];
      session.expired.listen(expired.add);
      session.update(status: AuthStatus.authenticated, userId: '9');

      expect(session.markExpired(), isTrue);
      expect(session.markExpired(), isFalse, reason: 'only once');
      expect(expired, hasLength(1));

      session
        ..update(status: AuthStatus.unAuthenticated)
        ..update(status: AuthStatus.authenticated, userId: '10');
      expect(session.markExpired(), isTrue, reason: 'a new session');
    });
  });

  group('lifecycle refresh', () {
    test('resume also refreshes conversations', () {
      expect(
        AppRefreshCoordinator.resumeTopics,
        contains(const RefreshTopic.conversations()),
      );
    });
  });

  group('retry policy', () {
    test('jitter stretches each delay by at most half, never adds retries', () {
      final jittered = jitteredDelays(kGetRetryDelays, Random(3));
      expect(jittered, hasLength(kGetRetryDelays.length));
      for (var i = 0; i < jittered.length; i++) {
        expect(
          jittered[i].inMilliseconds,
          inInclusiveRange(
            kGetRetryDelays[i].inMilliseconds,
            (kGetRetryDelays[i].inMilliseconds * 1.5).ceil(),
          ),
        );
      }
    });
  });
}
