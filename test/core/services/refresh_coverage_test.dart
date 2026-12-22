import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/models/remote/simple_response.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/chat_message_list/chat_message.dart';
import 'package:snip_fair/core/domain/entities/chat_message_list/chat_message_list.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/customer_appointment.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/customer_appointment_list.dart';
import 'package:snip_fair/core/domain/entities/dispute_list/dispute.dart';
import 'package:snip_fair/core/domain/entities/dispute_list/dispute_list.dart';
import 'package:snip_fair/core/domain/entities/stylist_escrow/escrow_breakdown.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/app_refresh_coordinator.dart';
import 'package:snip_fair/core/services/notification_service.dart';
import 'package:snip_fair/core/services/push_contract.dart';
import 'package:snip_fair/core/services/realtime/pusher_client.dart';
import 'package:snip_fair/core/services/realtime/realtime_service.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/features/account/seller/earnings/cubit/escrow_breakdown_cubit.dart';
import 'package:snip_fair/features/appointments/customer_appointments/cubit/customer_appointments_cubit.dart';
import 'package:snip_fair/features/conversations/cubit/conversations_cubit.dart';
import 'package:snip_fair/features/disputes/cubit/disputes_cubit.dart';

class _MockProfileRepository extends Mock implements ProfileRepository {}

class _MockAppointmentRepository extends Mock
    implements AppointmentRepository {}

/// Lets CoalescedRefresh (Timer.run) and the fakes' futures complete.
Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}

const _timeout = ApiResult<Never>.failure(
  error: RemoteException.timeoutError(),
);

SessionStatusHolder _signedIn(String role) =>
    SessionStatusHolder()
      ..update(status: AuthStatus.authenticated, role: role, userId: '7');

/// A Pusher server the test controls (see realtime_test.dart).
class _FakeSocket implements RealtimeSocket {
  final _incoming = StreamController<String>();

  @override
  Stream<String> get messages => _incoming.stream;

  @override
  void send(String data) {}

  @override
  Future<void> close() async {
    if (!_incoming.isClosed) await _incoming.close();
  }

  void serverSends(Map<String, dynamic> message) =>
      _incoming.add(jsonEncode(message));
}

Future<(RealtimeService, _FakeSocket)> _liveRealtime(
  SessionStatusHolder session,
  AppRefreshBus bus,
) async {
  final sockets = <_FakeSocket>[];
  final service = RealtimeService(
    session: session,
    publish: bus.publishAll,
    config: () => const RealtimeConfig(key: 'k', cluster: 'eu'),
    authorizer: (_, __) async => 'k:sig',
    connector: (_) async => (sockets..add(_FakeSocket())).last,
    seen: SeenChanges(),
  )..attach(observeLifecycle: false);
  await _settle();
  sockets.last
    ..serverSends({
      'event': 'pusher:connection_established',
      'data': jsonEncode({'socket_id': '1.1', 'activity_timeout': 120}),
    })
    ..serverSends({
      'event': 'pusher_internal:subscription_succeeded',
      'channel': 'private-user.7',
      'data': '{}',
    });
  await _settle();
  return (service, sockets.last);
}

Map<String, dynamic> _changed(Map<String, dynamic> payload) => {
      'event': 'snipfair.changed',
      'channel': 'private-user.7',
      'data': jsonEncode(payload),
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('push and realtime mapping', () {
    test('a dispute update refreshes disputes, escrow money and the booking',
        () {
      final topics = topicsForPush(const {
        'type': 'dispute',
        'type_identifier': '5',
        'event': 'dispute.updated',
        'appointment_id': '9',
      });
      expect(
        topics,
        containsAll(const [
          RefreshTopic.disputes(),
          RefreshTopic.earnings(),
          RefreshTopic.wallet(),
          RefreshTopic.appointments('9'),
          RefreshTopic.appointmentDetail('9'),
        ]),
      );
    });

    test('a newly disputed booking refreshes disputes', () {
      expect(
        topicsForPush(const {
          'type': 'appointment',
          'type_identifier': '9',
          'event': 'appointment.disputed',
        }),
        contains(const RefreshTopic.disputes()),
      );
    });

    test('resume refreshes an open disputes screen', () {
      expect(
        AppRefreshCoordinator.resumeTopics,
        contains(const RefreshTopic.disputes()),
      );
    });

    test('a realtime reconnect catches up the open chat', () {
      expect(
        RealtimeService.catchUpTopics,
        contains(const RefreshTopic.activeChat()),
      );
    });
  });

  group('disputes', () {
    late _MockProfileRepository repo;
    late AppRefreshBus bus;
    late DisputesCubit cubit;
    late int calls;

    setUp(() {
      repo = _MockProfileRepository();
      bus = AppRefreshBus();
      calls = 0;
      when(
        () => repo.getDisputes(
          cursor: any(named: 'cursor'),
          perPage: any(named: 'perPage'),
        ),
      ).thenAnswer((_) async {
        calls++;
        return ApiResult.success(
          data: DisputeList(
            data: [Dispute(id: calls, status: calls == 1 ? 'open' : 'resolved')],
          ),
        );
      });
      cubit = DisputesCubit(repo, refreshBus: bus);
    });

    tearDown(() async {
      await cubit.close();
      await bus.dispose();
    });

    test('an FCM dispute push refetches the open list in the background',
        () async {
      await cubit.fetchDisputes();
      final states = <DisputesState>[];
      final sub = cubit.stream.listen(states.add);
      final fcm = NotificationService.forTesting(
        publishTopics: bus.publishAll,
        display: ({required id, title, body, payload}) async {},
      );

      await fcm.handleForegroundMessage(
        const {
          'type': 'dispute',
          'type_identifier': '5',
          'event': 'dispute.updated',
          'appointment_id': '9',
          'change_id': 'refresh-coverage-dispute-fcm',
          'title': 'Appointment Dispute Resolved',
        },
        messageId: 'fcm-dispute',
      );
      await _settle();

      expect(calls, 2);
      expect(cubit.state.disputes.single.status, 'resolved');
      expect(
        states.where((s) => s.isLoading),
        isEmpty,
        reason: 'no spinner over the list',
      );
      await sub.cancel();
    });

    test('a burst of dispute events costs one request', () async {
      await cubit.fetchDisputes();
      bus
        ..publish(const RefreshTopic.disputes())
        ..publish(const RefreshTopic.disputes())
        ..publish(const RefreshTopic.disputes());
      await _settle();
      expect(calls, 2);
    });

    test('a failed background refresh keeps the list', () async {
      await cubit.fetchDisputes();
      when(
        () => repo.getDisputes(
          cursor: any(named: 'cursor'),
          perPage: any(named: 'perPage'),
        ),
      ).thenAnswer((_) async => _timeout);
      bus.publish(const RefreshTopic.disputes());
      await _settle();
      expect(cubit.state.disputes.single.status, 'open');
      expect(cubit.state.errorMessage, isNull);
    });

    test('other topics fetch nothing; a closed screen stops listening',
        () async {
      await cubit.fetchDisputes();
      bus.publish(const RefreshTopic.conversations());
      await _settle();
      expect(calls, 1);

      await cubit.close();
      bus.publish(const RefreshTopic.disputes());
      await _settle();
      expect(calls, 1);
    });
  });

  group('escrow', () {
    late _MockProfileRepository repo;
    late AppRefreshBus bus;
    late EscrowBreakdownCubit cubit;
    late int calls;

    setUp(() {
      repo = _MockProfileRepository();
      bus = AppRefreshBus();
      calls = 0;
      when(repo.getStylistEscrowBreakdown).thenAnswer((_) async {
        calls++;
        return ApiResult.success(
          data: EscrowBreakdown(escrowTotal: calls * 100, count: calls),
        );
      });
      cubit = EscrowBreakdownCubit(repo, refreshBus: bus);
    });

    tearDown(() async {
      await cubit.close();
      await bus.dispose();
    });

    test('a realtime "completed" event refetches the open breakdown',
        () async {
      await cubit.fetch();
      final loadingWithoutData = <bool>[];
      final sub = cubit.stream.listen(
        (s) => loadingWithoutData
            .add(s.escrowState.isLoading && s.escrowState.data == null),
      );
      final session = _signedIn('stylist');
      final (service, socket) = await _liveRealtime(session, bus);

      socket.serverSends(
        _changed({
          'change_id': 'refresh-coverage-escrow-rt',
          'type': 'appointment',
          'event': 'appointment.completed',
          'type_identifier': '9',
          'appointment_id': 9,
        }),
      );
      await _settle();

      expect(calls, 2);
      expect(cubit.state.escrowState.data?.escrowTotal, 200);
      expect(loadingWithoutData, isNot(contains(true)));
      await sub.cancel();
      await service.dispose();
    });

    test('approval, dispute and earnings topics refresh; chat does not',
        () async {
      await cubit.fetch();
      bus.publish(const RefreshTopic.conversations());
      await _settle();
      expect(calls, 1);

      for (final topic in const [
        RefreshTopic.dashboard(),
        RefreshTopic.disputes(),
        RefreshTopic.earnings(),
      ]) {
        bus.publish(topic);
        await _settle();
      }
      expect(calls, 4);
    });

    test('a failed background refresh keeps the figures', () async {
      await cubit.fetch();
      when(repo.getStylistEscrowBreakdown)
          .thenAnswer((_) async => _timeout);
      bus.publish(const RefreshTopic.earnings());
      await _settle();
      expect(cubit.state.escrowState.data?.escrowTotal, 100);
      expect(cubit.state.escrowState.hasError, isFalse);
    });
  });

  group('calendar', () {
    late _MockAppointmentRepository repo;
    late AppRefreshBus bus;
    late CustomerAppointmentsCubit cubit;
    late List<String?> perPages;

    setUp(() {
      repo = _MockAppointmentRepository();
      bus = AppRefreshBus();
      perPages = [];
      when(
        () => repo.getCustomerAppointments(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
        ),
      ).thenAnswer((invocation) async {
        perPages.add(invocation.namedArguments[#perPage] as String?);
        return ApiResult.success(
          data: CustomerAppointmentList(
            data: [CustomerAppointment(id: perPages.length, status: 'approved')],
          ),
        );
      });
      cubit = CustomerAppointmentsCubit(
        repo,
        refreshBus: bus,
        sessionStatus: _signedIn('customer'),
      );
    });

    tearDown(() async {
      await cubit.close();
      await bus.dispose();
    });

    test('while on screen, an appointment change refreshes it silently',
        () async {
      cubit.calendarShown();
      await cubit.getCalendarAppointment();
      perPages.clear();
      final calendarLoading = <bool>[];
      final sub = cubit.stream
          .listen((s) => calendarLoading.add(s.calendarAppointments.isLoading));

      bus
        ..publish(const RefreshTopic.appointments('9'))
        ..publish(const RefreshTopic.appointmentDetail('9'));
      await _settle();

      expect(perPages, unorderedEquals(['5', '50']), reason: 'list + calendar');
      expect(calendarLoading, isNot(contains(true)));
      await sub.cancel();
    });

    test('once closed, only the list refreshes', () async {
      cubit
        ..calendarShown()
        ..calendarHidden();
      bus.publish(const RefreshTopic.appointments());
      await _settle();
      expect(perPages, ['5']);
    });

    test('an older calendar response never overwrites a newer one', () async {
      final slow = Completer<ApiResult<CustomerAppointmentList>>();
      when(
        () => repo.getCustomerAppointments(
          page: any(named: 'page'),
          perPage: '50',
        ),
      ).thenAnswer((_) => slow.future);
      final first = cubit.getCalendarAppointment();
      when(
        () => repo.getCustomerAppointments(
          page: any(named: 'page'),
          perPage: '50',
        ),
      ).thenAnswer(
        (_) async => ApiResult.success(
          data: CustomerAppointmentList(
            data: [CustomerAppointment(id: 2, status: 'canceled')],
          ),
        ),
      );
      await cubit.getCalendarAppointment(silent: true);
      slow.complete(
        ApiResult.success(
          data: CustomerAppointmentList(
            data: [CustomerAppointment(id: 1, status: 'approved')],
          ),
        ),
      );
      await first;
      expect(cubit.state.calendarAppointments.data!.single.id, 2);
    });
  });

  group('incremental chat', () {
    late _MockProfileRepository repo;
    late AppRefreshBus bus;
    late ConversationsCubit cubit;
    late List<int?> afterIds;
    late List<ApiResult<ChatMessageList>> answers;

    ChatMessage msg(int id, {String conversation = 'A', String sender = '8'}) =>
        ChatMessage(
          id: id,
          conversationId: conversation,
          senderId: sender,
          text: 'm$id',
          isRead: true,
        );

    ApiResult<ChatMessageList> page(
      List<ChatMessage> messages, {
      String? nextCursor,
    }) =>
        ApiResult.success(
          data: ChatMessageList(data: messages, nextCursor: nextCursor),
        );

    List<int?> shownIds() =>
        cubit.state.chatMessagesState.data!.map((m) => m.id).toList();

    setUp(() {
      repo = _MockProfileRepository();
      bus = AppRefreshBus();
      afterIds = [];
      answers = [];
      when(
        () => repo.getChatMessages(any(), afterId: any(named: 'afterId')),
      ).thenAnswer((invocation) async {
        afterIds.add(invocation.namedArguments[#afterId] as int?);
        return answers.length > 1 ? answers.removeAt(0) : answers.first;
      });
      when(repo.getChatConversations)
          .thenAnswer((_) async => const ApiResult.success(data: []));
      when(repo.getConversationsUnreadCount)
          .thenAnswer((_) async => const ApiResult.success(data: 0));
      cubit = ConversationsCubit(
        repo,
        refreshBus: bus,
        sessionStatus: _signedIn('customer'),
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('PonnamKarthik/fluttertoast'),
        (_) async => true,
      );
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('PonnamKarthik/fluttertoast'),
        null,
      );
      await cubit.close();
      await bus.dispose();
    });

    Future<void> open(List<ChatMessage> firstPage) async {
      answers = [page(firstPage)];
      await cubit.openConversation('A', pollInterval: const Duration(hours: 1));
      afterIds.clear();
    }

    test('a chat push fetches only newer messages and merges them on top',
        () async {
      await open([msg(12), msg(11), msg(10)]);
      answers = [page([msg(14), msg(13)])];

      bus.publish(const RefreshTopic.chatMessages('A'));
      await _settle();

      expect(afterIds, [12]);
      expect(shownIds(), [14, 13, 12, 11, 10]);
    });

    test('a burst of realtime / FCM events costs one request', () async {
      await open([msg(10)]);
      answers = [page([msg(11)]), page(const [])];
      bus
        ..publish(const RefreshTopic.chatMessages('A'))
        ..publish(const RefreshTopic.chatMessages('A'))
        ..publish(const RefreshTopic.activeChat());
      await _settle();
      expect(afterIds, [10]);
      expect(shownIds(), [11, 10]);
    });

    test('an overlapping or empty answer never duplicates or drops',
        () async {
      await open([msg(12), msg(11)]);
      answers = [page([msg(13), msg(12)])]; // 12 again (overlap)
      await cubit.fetchChatMessages('A', silent: true, newOnly: true);
      expect(shownIds(), [13, 12, 11]);

      answers = [page(const [])];
      await cubit.fetchChatMessages('A', silent: true, newOnly: true);
      expect(shownIds(), [13, 12, 11]);
    });

    test('a failed fetch keeps the thread', () async {
      await open([msg(12), msg(11)]);
      answers = [const ApiResult.failure(error: RemoteException.timeoutError())];
      await cubit.fetchChatMessages('A', silent: true, newOnly: true);
      expect(shownIds(), [12, 11]);
    });

    test('more new messages than a page: page one is reloaded, no gap',
        () async {
      await open([msg(10)]);
      answers = [
        page([msg(40), msg(39)], nextCursor: 'more'),
        page([msg(40), msg(39), msg(38)], nextCursor: 'older'),
      ];
      await cubit.fetchChatMessages('A', silent: true, newOnly: true);
      await _settle();
      expect(afterIds, [10, null]);
      expect(shownIds(), [40, 39, 38]);
    });

    test('nothing shown yet: a full first page is loaded', () async {
      await open(const []);
      answers = [page([msg(3), msg(2)])];
      await cubit.fetchChatMessages('A', silent: true, newOnly: true);
      expect(afterIds, [null]);
      expect(shownIds(), [3, 2]);
    });

    test('local bubbles are never used as the after_id and stay until the '
        'server copy arrives', () async {
      await open([msg(10)]);
      final sending = Completer<ApiResult<SimpleResponse>>();
      when(
        () => repo.sendMessage(
          conversationId: any(named: 'conversationId'),
          text: any(named: 'text'),
        ),
      ).thenAnswer((_) => sending.future);

      final sent = cubit.handleSendMessage(
        text: 'on my way',
        conversationId: 'A',
        currentUserId: '7',
        otherUserId: '8',
      );
      await _settle();
      // A poll while the send is in flight: the bubble survives the merge.
      answers = [page([msg(11)])];
      await cubit.fetchChatMessages('A', silent: true, newOnly: true);
      expect(afterIds, [10], reason: 'the local id (-n) is never sent');
      expect(cubit.state.chatMessagesState.data!.first.text, 'on my way');
      expect(cubit.state.chatMessagesState.data!.first.id, lessThan(0));

      // Delivered: the follow-up fetch brings the server copy; the bubble
      // goes, nothing is shown twice.
      answers = [
        page([msg(12, sender: '7')..text = 'on my way']),
      ];
      sending.complete(ApiResult.success(data: SimpleResponse.fromJson({})));
      expect(await sent, isTrue);
      await _settle();
      expect(afterIds.last, 11);
      expect(shownIds(), [12, 11, 10]);
      verify(
        () => repo.sendMessage(conversationId: 'A', text: 'on my way'),
      ).called(1);
    });

    test("another conversation's answer never lands in the open thread",
        () async {
      await open([msg(10)]);
      final slow = Completer<ApiResult<ChatMessageList>>();
      when(
        () => repo.getChatMessages('A', afterId: any(named: 'afterId')),
      ).thenAnswer((_) => slow.future);
      final stale = cubit.fetchChatMessages('A', silent: true, newOnly: true);

      // The user opens conversation B meanwhile.
      when(
        () => repo.getChatMessages('B', afterId: any(named: 'afterId')),
      ).thenAnswer((_) async => page([msg(50, conversation: 'B')]));
      await cubit.openConversation('B', pollInterval: const Duration(hours: 1));
      slow.complete(page([msg(11), msg(99, conversation: 'B')]));
      await stale;

      expect(cubit.state.activeConversationId, 'B');
      expect(shownIds(), [50]);
    });

    test('a message of another conversation in the answer is ignored',
        () async {
      await open([msg(10)]);
      answers = [page([msg(12, conversation: 'B'), msg(11)])];
      await cubit.fetchChatMessages('A', silent: true, newOnly: true);
      expect(shownIds(), [11, 10]);
    });

    test('polls fetch newer messages, and page one in full every 3rd poll',
        () async {
      answers = [page([msg(10)])];
      await cubit.openConversation(
        'A',
        pollInterval: const Duration(milliseconds: 20),
      );
      afterIds.clear();
      answers = [page(const [])];
      for (var i = 0; i < 200 && afterIds.length < 3; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      cubit.closeConversation('A');
      expect(afterIds.take(3), [10, 10, null]);
    });
  });
}
