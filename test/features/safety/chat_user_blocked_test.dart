import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/chat_conversations_list/chat_conversation.dart';
import 'package:snip_fair/core/domain/entities/chat_message_list/chat_message.dart';
import 'package:snip_fair/core/domain/entities/chat_message_list/chat_message_list.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/features/conversations/cubit/conversations_cubit.dart';
import 'package:snip_fair/features/safety/data/safety_copy.dart';

import 'safety_fakes.dart';

class _MockProfileRepository extends Mock implements ProfileRepository {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MockProfileRepository repo;
  late AppRefreshBus bus;
  late ConversationsCubit cubit;
  late List<String> toasts;

  setUp(() {
    toasts = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('PonnamKarthik/fluttertoast'),
      (call) async {
        if (call.method == 'showToast') {
          toasts.add((call.arguments as Map)['msg'].toString());
        }
        return true;
      },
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

  test('403 USER_BLOCKED on send: clear message, bubble removed', () async {
    when(() => repo.getChatMessages(any(), afterId: any(named: 'afterId'))).thenAnswer(
      (_) async => ApiResult.success(data: ChatMessageList(data: const [])),
    );
    // The chat screen is open on this thread.
    await cubit.openConversation('11', pollInterval: const Duration(hours: 1));
    addTearDown(() => cubit.closeConversation('11'));
    when(
      () => repo.sendMessage(
        conversationId: any(named: 'conversationId'),
        text: any(named: 'text'),
      ),
    ).thenAnswer(
      (_) async => ApiResult.failure(
        error: httpFailure(403, code: 'USER_BLOCKED', message: 'Blocked'),
      ),
    );

    await cubit.handleSendMessage(
      text: 'hello',
      conversationId: '11',
      currentUserId: '7',
      otherUserId: '8',
    );

    expect(toasts, contains(SafetyCopy.blockedChatMessage));
    expect(toasts.where((t) => t.startsWith('Message not sent')), isEmpty);
    expect(
      (cubit.state.chatMessagesState.data ?? const <ChatMessage>[])
          .where((m) => m.text == 'hello'),
      isEmpty,
    );
  });

  test('other send failures keep the generic message', () async {
    when(
      () => repo.sendMessage(
        conversationId: any(named: 'conversationId'),
        text: any(named: 'text'),
      ),
    ).thenAnswer(
      (_) async => const ApiResult.failure(error: offlineFailure),
    );
    final sent = await cubit.handleSendMessage(
      text: 'hello',
      conversationId: '11',
      currentUserId: '7',
      otherUserId: '8',
    );
    expect(sent, isFalse, reason: 'the screen gives the text back');
    expect(toasts.where((t) => t.startsWith('Message not sent')), hasLength(1));
    expect(toasts, isNot(contains(SafetyCopy.blockedChatMessage)));
  });

  test('403 USER_BLOCKED on start conversation', () async {
    when(() => repo.startConversation(recipientId: any(named: 'recipientId')))
        .thenAnswer(
      (_) async => ApiResult.failure(
        error: httpFailure(403, code: 'USER_BLOCKED'),
      ),
    );
    expect(await cubit.startConversation('8'), isNull);
    expect(toasts, contains(SafetyCopy.blockedChatMessage));
  });
}
