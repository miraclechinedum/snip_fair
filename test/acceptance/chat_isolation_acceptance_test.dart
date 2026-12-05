import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/models/remote/simple_response.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/chat_conversations_list/chat_conversation.dart';
import 'package:snip_fair/core/domain/entities/chat_message_list/chat_message.dart';
import 'package:snip_fair/core/domain/entities/chat_message_list/chat_message_list.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/push_contract.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/features/conversations/cubit/conversations_cubit.dart';

/// Boundary 5 (chat isolation), cases beyond
/// test/features/conversations/conversation_isolation_test.dart: switching
/// WITHOUT closing (stacked chat screens), an in-flight poll tick, a send
/// answered after the switch, mis-tagged messages and raw FCM pushes.

class _MockProfileRepository extends Mock implements ProfileRepository {}

ChatMessage _msg(String conversationId, int id) => ChatMessage(
      id: id,
      conversationId: conversationId,
      senderId: '99',
      text: '$conversationId-$id',
      isRead: false,
    );

ApiResult<ChatMessageList> _thread(String conversationId, List<int> ids) =>
    ApiResult.success(
      data: ChatMessageList(
        data: [for (final id in ids) _msg(conversationId, id)],
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MockProfileRepository repo;
  late AppRefreshBus bus;
  late ConversationsCubit cubit;
  late Map<String, List<Completer<ApiResult<ChatMessageList>>>> pending;

  List<String?> texts() =>
      (cubit.state.chatMessagesState.data ?? const <ChatMessage>[])
          .map((m) => m.text)
          .toList();

  /// Every getChatMessages call waits for the test to answer it.
  void deferMessages() {
    pending = {};
    when(() => repo.getChatMessages(any(), afterId: any(named: 'afterId'))).thenAnswer((invocation) {
      final id = invocation.positionalArguments.first as String;
      final completer = Completer<ApiResult<ChatMessageList>>();
      pending.putIfAbsent(id, () => []).add(completer);
      return completer.future;
    });
  }

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('PonnamKarthik/fluttertoast'),
      (call) async => true,
    );
    repo = _MockProfileRepository();
    bus = AppRefreshBus();
    cubit = ConversationsCubit(
      repo,
      refreshBus: bus,
      sessionStatus: SessionStatusHolder()
        ..update(
          status: AuthStatus.authenticated,
          role: 'customer',
          userId: '7',
        ),
    );
    when(repo.getChatConversations).thenAnswer(
      (_) async => ApiResult.success(data: [ChatConversation(id: 11)]),
    );
    when(repo.getConversationsUnreadCount)
        .thenAnswer((_) async => const ApiResult.success(data: 0));
    when(
      () => repo.markMessageAsRead(
        conversationId: any(named: 'conversationId'),
        messageId: any(named: 'messageId'),
      ),
    ).thenAnswer(
      (_) async => ApiResult.success(data: SimpleResponse.fromJson({})),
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

  test("A's slow first load, answered after B opened on top, is dropped",
      () async {
    deferMessages();
    final openA = cubit.openConversation('A');
    final openB = cubit.openConversation('B'); // A is still open below.

    pending['B']!.single.complete(_thread('B', [1]));
    await openB;
    pending['A']!.single.complete(_thread('A', [1, 2, 3]));
    await openA;

    expect(cubit.state.activeConversationId, 'B');
    expect(texts(), ['B-1']);
    cubit
      ..closeConversation('B')
      ..closeConversation('A');
  });

  test("A's late answer between two B refreshes is dropped",
      () async {
    deferMessages();
    final openA = cubit.openConversation('A');
    final openB = cubit.openConversation('B');
    pending['B']!.single.complete(_thread('B', [1]));
    await openB;

    // A push refreshes B; A's old answer lands in between.
    bus.publishAll(topicsForPush({'type': 'chat', 'type_identifier': 'B'}));
    await pumpEventQueue();
    pending['A']!.single.complete(_thread('A', [9]));
    await openA;
    pending['B']!.last.complete(_thread('B', [2, 1]));
    await pumpEventQueue();

    expect(texts(), ['B-2', 'B-1']);
    expect(texts().where((t) => t!.startsWith('A-')), isEmpty);
    cubit
      ..closeConversation('B')
      ..closeConversation('A');
  });

  testWidgets("A's poll tick in flight when B opens never lands in B",
      (tester) async {
    when(() => repo.getChatMessages('A', afterId: any(named: 'afterId')))
        .thenAnswer((_) async => _thread('A', [1]));
    await cubit.openConversation('A');
    expect(texts(), ['A-1']);

    // The next poll tick for A hangs on the network…
    final slowTick = Completer<ApiResult<ChatMessageList>>();
    when(() => repo.getChatMessages('A', afterId: any(named: 'afterId'))).thenAnswer((_) => slowTick.future);
    await tester.pump(const Duration(seconds: 10));
    verify(() => repo.getChatMessages('A', afterId: any(named: 'afterId'))).called(2);

    // …while the user opens B (e.g. from a notification).
    when(() => repo.getChatMessages('B', afterId: any(named: 'afterId')))
        .thenAnswer((_) async => _thread('B', [1]));
    await cubit.openConversation('B');
    expect(texts(), ['B-1']);

    slowTick.complete(_thread('A', [2, 1]));
    await tester.pump();
    expect(cubit.state.activeConversationId, 'B');
    expect(texts(), ['B-1']);

    // Only B is polled now.
    clearInteractions(repo);
    await tester.pump(const Duration(seconds: 10));
    verifyNever(() => repo.getChatMessages('A', afterId: any(named: 'afterId')));
    verify(() => repo.getChatMessages('B', afterId: any(named: 'afterId'))).called(1);

    cubit
      ..closeConversation('B')
      ..closeConversation('A');
  });

  test('messages tagged with another conversation are never shown', () async {
    when(() => repo.getChatMessages('A', afterId: any(named: 'afterId'))).thenAnswer(
      (_) async => ApiResult.success(
        data: ChatMessageList(data: [_msg('A', 1), _msg('B', 7)]),
      ),
    );
    await cubit.openConversation('A');
    expect(texts(), ['A-1']);
    cubit.closeConversation('A');
  });

  test('raw chat / payment_request pushes for B leave A untouched', () async {
    when(() => repo.getChatMessages('A', afterId: any(named: 'afterId')))
        .thenAnswer((_) async => _thread('A', [1]));
    await cubit.openConversation('A');
    when(() => repo.getPaymentRequest(any())).thenAnswer(
      (_) async => ApiResult.failure(error: RemoteException.httpError(500)),
    );
    clearInteractions(repo);

    for (final push in [
      {'type': 'chat', 'type_identifier': 'B', 'event': 'chat.message'},
      {'type': 'conversation', 'type_identifier': 'B'},
      {
        'type': 'payment_request',
        'type_identifier': '9',
        'conversation_id': 'B',
        'event': 'payment_request.created',
      },
    ]) {
      bus.publishAll(topicsForPush(push));
    }
    await pumpEventQueue();
    await Future<void>.delayed(Duration.zero);
    await pumpEventQueue();

    verifyNever(() => repo.getChatMessages(any(), afterId: any(named: 'afterId')));
    expect(texts(), ['A-1']);
    cubit.closeConversation('A');
  });

  test("a failed send in A answered after switching to B leaves B's thread",
      () async {
    when(() => repo.getChatMessages(any(), afterId: any(named: 'afterId'))).thenAnswer(
      (i) async => _thread(i.positionalArguments.first as String, [1]),
    );
    await cubit.openConversation('A');
    final sendResult = Completer<ApiResult<SimpleResponse>>();
    when(
      () => repo.sendMessage(
        conversationId: any(named: 'conversationId'),
        text: any(named: 'text'),
      ),
    ).thenAnswer((_) => sendResult.future);

    final send = cubit.handleSendMessage(
      text: 'hello A',
      conversationId: 'A',
      currentUserId: '7',
      otherUserId: '8',
    );
    await pumpEventQueue();
    expect(texts().first, 'hello A');

    await cubit.openConversation('B');
    expect(texts(), ['B-1']);

    sendResult.complete(
      ApiResult.failure(error: RemoteException.httpError(500)),
    );
    await send;

    expect(cubit.state.activeConversationId, 'B');
    expect(texts(), ['B-1']);
    cubit
      ..closeConversation('B')
      ..closeConversation('A');
  });
}
