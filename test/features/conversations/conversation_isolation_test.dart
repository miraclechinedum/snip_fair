import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/models/remote/simple_response.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/chat_conversations_list/chat_conversation.dart';
import 'package:snip_fair/core/domain/entities/chat_message_list/chat_message.dart';
import 'package:snip_fair/core/domain/entities/chat_message_list/chat_message_list.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/features/conversations/cubit/conversations_cubit.dart';

class _MockProfileRepository extends Mock implements ProfileRepository {}

ApiResult<ChatMessageList> _thread(String conversationId, List<int> ids) =>
    ApiResult.success(
      data: ChatMessageList(
        data: [
          for (final id in ids)
            ChatMessage(
              id: id,
              conversationId: conversationId,
              senderId: '99',
              text: '$conversationId-$id',
              isRead: false,
            ),
        ],
      ),
    );

List<String?> _texts(ConversationsCubit cubit) =>
    (cubit.state.chatMessagesState.data ?? const <ChatMessage>[])
        .map((m) => m.text)
        .toList();

void main() {
  late _MockProfileRepository repo;
  late AppRefreshBus bus;
  late ConversationsCubit cubit;
  late Map<String, List<Completer<ApiResult<ChatMessageList>>>> pending;

  /// Each getChatMessages call waits on its own completer, so the test
  /// decides the order in which responses arrive.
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
    repo = _MockProfileRepository();
    bus = AppRefreshBus();
    final session = SessionStatusHolder()
      ..update(status: AuthStatus.authenticated, role: 'customer', userId: '7');
    cubit = ConversationsCubit(repo, refreshBus: bus, sessionStatus: session);

    when(repo.getChatConversations).thenAnswer(
      (_) async => ApiResult.success(data: [ChatConversation(id: 11)]),
    );
    when(repo.getConversationsUnreadCount)
        .thenAnswer((_) async => const ApiResult.success(data: 3));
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
    await cubit.close();
    await bus.dispose();
  });

  group('conversation isolation', () {
    test('a late response for B is ignored while A is active', () async {
      deferMessages();
      final openB = cubit.openConversation('B');
      cubit.closeConversation('B');
      final openA = cubit.openConversation('A');

      pending['A']!.single.complete(_thread('A', [1]));
      await openA;
      pending['B']!.single.complete(_thread('B', [9]));
      await openB;

      expect(cubit.state.activeConversationId, 'A');
      expect(_texts(cubit), ['A-1']);
    });

    test('a stale response for the same conversation is dropped', () async {
      deferMessages();
      final first = cubit.openConversation('A');
      final second = cubit.fetchChatMessages('A', silent: true);

      // The newer request answers first; the older one must not win.
      pending['A']![1].complete(_thread('A', [2, 1]));
      await second;
      pending['A']![0].complete(_thread('A', [1]));
      await first;

      expect(_texts(cubit), ['A-2', 'A-1']);
    });

    test("a push for B never touches A's messages", () async {
      when(() => repo.getChatMessages('A', afterId: any(named: 'afterId')))
          .thenAnswer((_) async => _thread('A', [1]));
      await cubit.openConversation('A');

      bus.publishAll(const [
        RefreshTopic.conversations(),
        RefreshTopic.chatMessages('B'),
      ]);
      await pumpEventQueue();
      await Future<void>.delayed(Duration.zero);
      await pumpEventQueue();

      verifyNever(() => repo.getChatMessages('B', afterId: any(named: 'afterId')));
      expect(_texts(cubit), ['A-1']);
      // …but the list and the unread badge are refreshed.
      verify(repo.getChatConversations).called(greaterThanOrEqualTo(1));
      expect(cubit.state.unreadConversationsCount, 3);
      cubit.closeConversation('A');
    });

    test('a push for the active conversation refreshes its thread', () async {
      var calls = 0;
      when(() => repo.getChatMessages('A', afterId: any(named: 'afterId'))).thenAnswer((_) async {
        calls++;
        return _thread('A', calls == 1 ? [1] : [2, 1]);
      });
      await cubit.openConversation('A');

      bus.publish(const RefreshTopic.chatMessages('A'));
      await pumpEventQueue();

      expect(_texts(cubit), ['A-2', 'A-1']);
      cubit.closeConversation('A');
    });

    test("mark-as-read never sends A's ids against B", () async {
      when(() => repo.getChatMessages('A', afterId: any(named: 'afterId')))
          .thenAnswer((_) async => _thread('A', [1, 2]));
      await cubit.openConversation('A');

      await cubit.markConversationAsRead('B', currentUserId: '7');
      verifyNever(
        () => repo.markMessageAsRead(
          conversationId: any(named: 'conversationId'),
          messageId: any(named: 'messageId'),
        ),
      );

      await cubit.markConversationAsRead('A', currentUserId: '7');
      // One request for the whole thread (the server marks them all).
      verify(
        () => repo.markMessageAsRead(
          conversationId: 'A',
          messageId: any(named: 'messageId'),
        ),
      ).called(1);
      cubit.closeConversation('A');
    });

    test('opening a chat fetches its messages exactly once', () async {
      when(() => repo.getChatMessages('A', afterId: any(named: 'afterId')))
          .thenAnswer((_) async => _thread('A', [1]));
      await cubit.openConversation('A');

      verify(() => repo.getChatMessages('A', afterId: any(named: 'afterId'))).called(1);
      cubit.closeConversation('A');
    });

    test('closing the top chat re-activates the one underneath', () async {
      when(() => repo.getChatMessages(any(), afterId: any(named: 'afterId'))).thenAnswer(
        (i) async => _thread(i.positionalArguments.first as String, [1]),
      );
      await cubit.openConversation('A');
      await cubit.openConversation('B');
      expect(cubit.state.activeConversationId, 'B');

      cubit.closeConversation('B');
      await pumpEventQueue();
      expect(cubit.state.activeConversationId, 'A');
      expect(_texts(cubit), ['A-1']);

      cubit.closeConversation('A');
      expect(cubit.state.activeConversationId, isNull);
      expect(cubit.polledConversationId, isNull);
    });
  });

  group('polling', () {
    testWidgets('message poll runs every 10 s only while the chat is open',
        (tester) async {
      when(() => repo.getChatMessages('A', afterId: any(named: 'afterId')))
          .thenAnswer((_) async => _thread('A', [1]));

      await cubit.openConversation('A');
      expect(cubit.polledConversationId, 'A');
      verify(() => repo.getChatMessages('A', afterId: any(named: 'afterId'))).called(1);

      await tester.pump(const Duration(seconds: 10));
      await tester.pump(const Duration(seconds: 10));
      verify(() => repo.getChatMessages('A', afterId: any(named: 'afterId'))).called(2);

      cubit.closeConversation('A');
      await tester.pump(const Duration(seconds: 30));
      verifyNever(() => repo.getChatMessages('A', afterId: any(named: 'afterId')));
      expect(cubit.polledConversationId, isNull);
    });

    testWidgets('background stops both polls; resume restarts an open chat',
        (tester) async {
      when(() => repo.getChatMessages('A', afterId: any(named: 'afterId')))
          .thenAnswer((_) async => _thread('A', [1]));
      cubit.startPollingConversations();
      await cubit.openConversation('A');
      clearInteractions(repo);

      cubit.pauseMessagePolling();
      expect(cubit.isPollingUnreadCount, isFalse);
      expect(cubit.polledConversationId, isNull);
      await tester.pump(const Duration(seconds: 60));
      verifyNever(() => repo.getChatMessages('A', afterId: any(named: 'afterId')));
      verifyNever(repo.getConversationsUnreadCount);

      cubit
        ..resumeMessagePolling()
        ..startPollingConversations();
      expect(cubit.polledConversationId, 'A');
      await tester.pump(const Duration(seconds: 10));
      // One immediate refresh on resume + one tick.
      verify(() => repo.getChatMessages('A', afterId: any(named: 'afterId'))).called(2);

      cubit
        ..closeConversation('A')
        ..stopPollingConversations();
    });

    testWidgets('resume does not start a message poll with no chat open',
        (tester) async {
      cubit
        ..pauseMessagePolling()
        ..resumeMessagePolling();
      await tester.pump(const Duration(seconds: 30));

      expect(cubit.polledConversationId, isNull);
      verifyNever(() => repo.getChatMessages(any(), afterId: any(named: 'afterId')));
    });

    testWidgets('the unread-count poll ticks every 15 s', (tester) async {
      cubit.startPollingConversations();
      verify(repo.getConversationsUnreadCount).called(1); // immediate

      await tester.pump(const Duration(seconds: 14));
      verifyNever(repo.getConversationsUnreadCount);
      await tester.pump(const Duration(seconds: 1));
      verify(repo.getConversationsUnreadCount).called(1);

      cubit.stopPollingConversations();
    });
  });
}
