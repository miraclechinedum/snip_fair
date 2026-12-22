import 'package:auto_route/auto_route.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snip_fair/core/data/models/server_error.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/domain/entities/apointment/appointment.dart';
import 'package:snip_fair/core/domain/entities/apointment/appointment_list.dart';
import 'package:snip_fair/core/domain/entities/chat_conversations_list/chat_conversation.dart';
import 'package:snip_fair/core/domain/entities/chat_conversations_list/initiator.dart';
import 'package:snip_fair/core/domain/entities/chat_conversations_list/recipient.dart';
import 'package:snip_fair/core/domain/entities/chat_message_list/chat_message.dart';
import 'package:snip_fair/core/domain/entities/customer_reviews/customer_reviews.dart';
import 'package:snip_fair/core/domain/entities/user/user.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/routing/routes.gr.dart';
import 'package:snip_fair/core/services/chat_draft_service.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/core/utils/base/process_state.dart';
import 'package:snip_fair/core/utils/environment/environment.dart';
import 'package:snip_fair/core/utils/environment/environment_configs.dart';
import 'package:snip_fair/features/conversations/conversation/views/conversation_chat_screen.dart';
import 'package:snip_fair/features/conversations/conversation/widgets/chat_input_field.dart';
import 'package:snip_fair/features/conversations/conversations_list/views/conversation_list_screen.dart';
import 'package:snip_fair/features/conversations/cubit/conversations_cubit.dart';
import 'package:snip_fair/features/customer_reviews/views/chat_customer_profile_screen.dart';
import 'package:snip_fair/features/customer_reviews/views/stylist_customer_profile_screen.dart';
import 'package:snip_fair/features/safety/cubit/blocked_users.dart';
import 'package:snip_fair/features/safety/data/safety_repository.dart';
import 'package:snip_fair/features/safety/widgets/safety_user_actions.dart';

import '../../helpers/appointment_fixtures.dart' show v2StylistPayload;
import '../safety/safety_fakes.dart';

class _MockRepo extends Mock implements AppointmentRepository {}

class _MockAppCubit extends MockCubit<AppState> implements AppCubit {}

class _MockConversationsCubit extends MockCubit<ConversationsState>
    implements ConversationsCubit {}

class _MockRouter extends Mock implements StackRouter {}

const _stylistId = '7';
const _customerId = '9';

/// `GET /stylist/appointment/{id}/customer-profile`, minimal.
StylistCustomerProfile _profile() => StylistCustomerProfile.tryParse({
      'data': {
        'customer': {
          'display_name': 'Thandi Mokoena',
          'avatar': null,
          'member_since': '2025-10',
          'identity_verified': true,
        },
        'rating_summary': {
          'average': null,
          'count': 0,
          'categories': <String, dynamic>{},
        },
        'reviews': {
          'data': <Object>[],
          'page': 1,
          'per_page': 10,
          'has_more': false,
        },
        'booking_history': {'completed': 0},
      },
    })!;

/// One of the stylist's bookings with the customer, as the list returns it.
StylistAppointment _booking(
  int id, {
  required List<String> actions,
  String status = 'pending',
  int customerId = 9,
}) {
  final json = v2StylistPayload(status: status, actions: actions)
    ..['id'] = id
    ..['customer_id'] = customerId;
  (json['customer'] as Map<String, dynamic>)['id'] = customerId;
  return StylistAppointment.fromJson(json);
}

ApiResult<StylistAppointmentList> _page(
  List<StylistAppointment> rows, {
  String? next,
}) =>
    ApiResult.success(
      data: StylistAppointmentList(data: rows, nextCursor: next),
    );

Map<String, dynamic> _customerJson({
  String name = 'Thandi Mokoena',
  String? avatar,
  String role = 'customer',
}) =>
    {
      'id': 9,
      'name': name,
      'first_name': name.split(' ').first,
      'last_name': name.split(' ').last,
      'avatar': avatar,
      'role': role,
    };

Map<String, dynamic> _stylistJson() => {
      'id': 7,
      'name': 'Lerato Dube',
      'first_name': 'Lerato',
      'last_name': 'Dube',
      'avatar': null,
      'role': 'stylist',
    };

void main() {
  late _MockRepo repo;
  late _MockAppCubit appCubit;
  late _MockConversationsCubit conversations;
  late _MockRouter router;

  setUpAll(() async {
    Environment().config = const DevConfig('http://localhost/api');
    SharedPreferences.setMockInitialValues({});
    await ChatDraftService.init();
    registerFallbackValue(
      ConvesationChatRoute(conversationId: '0', currentUserId: '0'),
    );
  });

  setUp(() {
    repo = _MockRepo();
    appCubit = _MockAppCubit();
    conversations = _MockConversationsCubit();
    router = _MockRouter();
    when(() => router.push<Object?>(any())).thenAnswer((_) async => null);

    // Default: one pending request from this customer, profile offered.
    when(
      () => repo.getStylistAppointments(
        customerId: any(named: 'customerId'),
        perPage: any(named: 'perPage'),
        page: any(named: 'page'),
      ),
    ).thenAnswer(
      (_) async => _page([_booking(42, actions: ['view_customer_profile'])]),
    );
    when(
      () => repo.getStylistCustomerProfile(any(), page: any(named: 'page')),
    ).thenAnswer((_) async => ApiResult.success(data: _profile()));

    when(() => conversations.state).thenReturn(ConversationsState.initial());
    when(() => conversations.openConversation(any()))
        .thenAnswer((_) async {});
    when(
      () => conversations.markConversationAsRead(
        any(),
        currentUserId: any(named: 'currentUserId'),
      ),
    ).thenAnswer((_) async {});
    when(() => conversations.closeConversation(any())).thenReturn(null);
    when(() => conversations.fetchConversations(any()))
        .thenAnswer((_) async {});

    final session = SessionStatusHolder()
      ..update(
        status: AuthStatus.authenticated,
        role: 'stylist',
        userId: _stylistId,
      );
    getIt
      ..allowReassignment = true
      ..registerSingleton<AppointmentRepository>(repo)
      ..registerSingleton<SafetyRepository>(FakeSafetyRepository())
      ..registerSingleton<BlockedUsersStore>(
        BlockedUsersStore(FakeSafetyRepository(), sessionStatus: session),
      );
  });

  tearDown(() async => getIt.reset());

  void signInAs(String role, String id) {
    when(() => appCubit.state).thenReturn(
      AppState.authenticated(user: User(id: int.parse(id), role: role)),
    );
  }

  Future<void> pumpApp(
    WidgetTester tester,
    Widget home, {
    double width = 390,
  }) async {
    tester.view
      ..physicalSize = Size(width * 3, 844 * 3)
      ..devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (_, __) => MultiBlocProvider(
          providers: [
            BlocProvider<AppCubit>.value(value: appCubit),
            BlocProvider<ConversationsCubit>.value(value: conversations),
          ],
          child: MaterialApp(
            home: StackRouterScope(
              controller: router,
              stateHash: 0,
              child: home,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// A stylist (7) chatting with a customer (9) the customer started.
  Future<void> pumpChat(
    WidgetTester tester, {
    Map<String, dynamic>? customer,
    double width = 390,
    String viewerRole = 'stylist',
  }) async {
    final viewerId = viewerRole == 'stylist' ? _stylistId : _customerId;
    signInAs(viewerRole, viewerId);
    await pumpApp(
      tester,
      ConvesationChatScreen(
        conversationId: '5',
        currentUserId: viewerId,
        initiator: Initiator.fromJson(customer ?? _customerJson()),
        recipient: Recipient.fromJson(_stylistJson()),
      ),
      width: width,
    );
  }

  void expectProfileOpenedFor(WidgetTester tester, String appointmentId) {
    expect(find.byType(StylistCustomerProfileScreen), findsOneWidget);
    expect(
      tester
          .widget<StylistCustomerProfileScreen>(
            find.byType(StylistCustomerProfileScreen),
          )
          .appointmentId,
      appointmentId,
    );
    expect(find.byKey(const Key('customer-profile-header')), findsOneWidget);
    verify(
      () => repo.getStylistAppointments(
        customerId: _customerId,
        perPage: 50,
        page: any(named: 'page'),
      ),
    ).called(1);
    verify(() => repo.getStylistCustomerProfile(appointmentId)).called(1);
  }

  group('conversation header (stylist with a customer)', () {
    testWidgets('tapping the customer name opens their profile',
        (tester) async {
      await pumpChat(tester);
      final name = find.byKey(const Key('chat-header-customer-name'));
      expect(
        find.descendant(of: name, matching: find.text('Thandi Mokoena')),
        findsOneWidget,
      );

      await tester.tap(name);
      await tester.pumpAndSettle();

      expectProfileOpenedFor(tester, '42');
    });

    testWidgets('tapping the profile picture opens their profile',
        (tester) async {
      await pumpChat(
        tester,
        customer: _customerJson(avatar: 'avatars/thandi.jpg'),
      );
      expect(find.byKey(const Key('chat-customer-initials')), findsNothing);

      await tester.tap(find.byKey(const Key('chat-customer-avatar')));
      await tester.pumpAndSettle();

      expectProfileOpenedFor(tester, '42');
    });

    testWidgets('tapping the initials opens their profile', (tester) async {
      await pumpChat(tester);
      final initials = find.byKey(const Key('chat-customer-initials'));
      expect(
        find.descendant(of: initials, matching: find.text('TM')),
        findsOneWidget,
      );

      await tester.tap(initials);
      await tester.pumpAndSettle();

      expectProfileOpenedFor(tester, '42');
    });

    testWidgets('the existing actions and messaging are unchanged',
        (tester) async {
      await pumpChat(tester);

      expect(find.byTooltip('Request Payment'), findsOneWidget);
      expect(find.byType(SafetyUserMenu), findsOneWidget);
      expect(find.byType(ChatInputField), findsOneWidget);
      verify(() => conversations.openConversation('5')).called(1);

      // The payment action still opens its own sheet, not the profile.
      await tester.tap(find.byTooltip('Request Payment'));
      await tester.pumpAndSettle();
      expect(find.byType(ChatCustomerProfileScreen), findsNothing);
      verifyNever(
        () => repo.getStylistCustomerProfile(any(), page: any(named: 'page')),
      );
    });

    testWidgets('a customer viewing a stylist gets no profile link',
        (tester) async {
      await pumpChat(tester, viewerRole: 'customer');

      expect(find.byKey(const Key('chat-header-customer')), findsNothing);
      expect(find.text('Lerato Dube'), findsOneWidget);
      await tester.tap(find.text('Lerato Dube'));
      await tester.pumpAndSettle();
      expect(find.byType(ChatCustomerProfileScreen), findsNothing);
    });

    testWidgets('a stylist chatting with someone who is not a customer '
        'gets no profile link', (tester) async {
      await pumpChat(tester, customer: _customerJson(role: 'stylist'));
      expect(find.byKey(const Key('chat-header-customer')), findsNothing);
    });

    for (final width in [320.0, 360.0, 390.0]) {
      testWidgets('header fits at $width pt, clear of the actions',
          (tester) async {
        await pumpChat(
          tester,
          customer: _customerJson(
            name: 'Nomvula Thandiwe Mokoena-Dlamini van der Merwe',
          ),
          width: width,
        );
        expect(tester.takeException(), isNull);

        final header =
            tester.getRect(find.byKey(const Key('chat-header-customer')));
        final payment = tester.getRect(find.byTooltip('Request Payment'));
        expect(header.right, lessThanOrEqualTo(payment.left));
        expect(header.left, greaterThanOrEqualTo(51));
        expect(header.height, greaterThanOrEqualTo(44));
      });
    }
  });

  group('access stays with the backend', () {
    testWidgets('a refused booking shows the backend message, no profile',
        (tester) async {
      // The only booking no longer offers the profile; the endpoint is still
      // asked and its own refusal is shown.
      when(
        () => repo.getStylistAppointments(
          customerId: any(named: 'customerId'),
          perPage: any(named: 'perPage'),
          page: any(named: 'page'),
        ),
      ).thenAnswer(
        (_) async => _page([_booking(42, actions: [], status: 'completed')]),
      );
      when(
        () => repo.getStylistCustomerProfile(any(), page: any(named: 'page')),
      ).thenAnswer(
        (_) async => const ApiResult.failure(
          error: RemoteException.serverError(
            403,
            ServerError(
              message: 'The customer profile is only available while this '
                  'booking is active.',
            ),
            code: 'CUSTOMER_PROFILE_UNAVAILABLE',
          ),
        ),
      );
      await pumpChat(tester);

      await tester.tap(find.byKey(const Key('chat-header-customer-name')));
      await tester.pumpAndSettle();

      expect(find.textContaining('only available while'), findsOneWidget);
      expect(find.byKey(const Key('customer-profile-header')), findsNothing);
      expect(find.text('Thandi Mokoena'), findsNothing);
    });

    testWidgets('no booking with the customer: nothing is requested',
        (tester) async {
      when(
        () => repo.getStylistAppointments(
          customerId: any(named: 'customerId'),
          perPage: any(named: 'perPage'),
          page: any(named: 'page'),
        ),
      ).thenAnswer((_) async => _page([]));
      await pumpChat(tester);

      await tester.tap(find.byKey(const Key('chat-header-customer-name')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('chat-customer-profile-unavailable')),
        findsOneWidget,
      );
      expect(find.text(noBookingForCustomerProfileMessage), findsOneWidget);
      expect(find.byType(StylistCustomerProfileScreen), findsNothing);
      verifyNever(
        () => repo.getStylistCustomerProfile(any(), page: any(named: 'page')),
      );
    });

    testWidgets('a failed booking lookup is shown and can be retried',
        (tester) async {
      var calls = 0;
      when(
        () => repo.getStylistAppointments(
          customerId: any(named: 'customerId'),
          perPage: any(named: 'perPage'),
          page: any(named: 'page'),
        ),
      ).thenAnswer((_) async {
        calls++;
        return calls == 1
            ? const ApiResult.failure(
                error: RemoteException.serverError(
                  500,
                  ServerError(message: 'Server error'),
                ),
              )
            : _page([_booking(42, actions: ['view_customer_profile'])]);
      });
      await pumpChat(tester);

      await tester.tap(find.byKey(const Key('chat-header-customer-name')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('chat-customer-profile-unavailable')),
        findsOneWidget,
      );
      verifyNever(
        () => repo.getStylistCustomerProfile(any(), page: any(named: 'page')),
      );

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('customer-profile-header')), findsOneWidget);
    });

    group('findCustomerProfileBooking', () {
      test('prefers the booking the backend offers the profile for', () async {
        when(
          () => repo.getStylistAppointments(
            customerId: any(named: 'customerId'),
            perPage: any(named: 'perPage'),
            page: any(named: 'page'),
          ),
        ).thenAnswer(
          (_) async => _page([
            _booking(43, actions: [], status: 'canceled'),
            _booking(42, actions: ['view_customer_profile']),
          ]),
        );

        final result = await findCustomerProfileBooking(repo, _customerId);
        expect(result, const ApiResult<String?>.success(data: '42'));
      });

      test('follows the pages until an offered booking', () async {
        when(
          () => repo.getStylistAppointments(
            customerId: any(named: 'customerId'),
            perPage: any(named: 'perPage'),
          ),
        ).thenAnswer(
          (_) async => _page(
            [_booking(50, actions: [], status: 'canceled')],
            next: 'c2',
          ),
        );
        when(
          () => repo.getStylistAppointments(
            customerId: any(named: 'customerId'),
            perPage: any(named: 'perPage'),
            page: 'c2',
          ),
        ).thenAnswer(
          (_) async =>
              _page([_booking(42, actions: ['view_customer_profile'])]),
        );

        final result = await findCustomerProfileBooking(repo, _customerId);
        expect(result, const ApiResult<String?>.success(data: '42'));
      });

      test('none offered: the newest booking, for the backend to refuse',
          () async {
        when(
          () => repo.getStylistAppointments(
            customerId: any(named: 'customerId'),
            perPage: any(named: 'perPage'),
            page: any(named: 'page'),
          ),
        ).thenAnswer(
          (_) async => _page([
            _booking(43, actions: [], status: 'canceled'),
            _booking(42, actions: [], status: 'completed'),
          ]),
        );

        final result = await findCustomerProfileBooking(repo, _customerId);
        expect(result, const ApiResult<String?>.success(data: '43'));
      });

      test("never uses another customer's booking", () async {
        when(
          () => repo.getStylistAppointments(
            customerId: any(named: 'customerId'),
            perPage: any(named: 'perPage'),
            page: any(named: 'page'),
          ),
        ).thenAnswer(
          (_) async => _page([
            _booking(77, actions: ['view_customer_profile'], customerId: 12),
          ]),
        );

        final result = await findCustomerProfileBooking(repo, _customerId);
        expect(result, const ApiResult<String?>.success(data: null));
      });

      test('a repeated cursor stops the lookup', () async {
        when(
          () => repo.getStylistAppointments(
            customerId: any(named: 'customerId'),
            perPage: any(named: 'perPage'),
            page: any(named: 'page'),
          ),
        ).thenAnswer((_) async => _page([], next: 'same'));

        final result = await findCustomerProfileBooking(repo, _customerId);
        expect(result, const ApiResult<String?>.success(data: null));
        verify(
          () => repo.getStylistAppointments(
            customerId: _customerId,
            perPage: 50,
            page: any(named: 'page'),
          ),
        ).called(2);
      });
    });
  });

  group('Chats list', () {
    ChatConversation conversation({String customerRole = 'customer'}) =>
        ChatConversation(
          id: 5,
          initiatorId: _customerId,
          recipientId: _stylistId,
          initiator: Initiator.fromJson(
            _customerJson(
              role: customerRole,
              name: 'Nomvula Thandiwe Mokoena-Dlamini van der Merwe',
            ),
          ),
          recipient: Recipient.fromJson(_stylistJson()),
          unreadCount: 2,
          messages: [
            ChatMessage(
              id: 1,
              senderId: _customerId,
              text: 'Hi, can I book for Saturday afternoon?',
              isRead: false,
            ),
          ],
        );

    Future<void> pumpList(
      WidgetTester tester, {
      String viewerRole = 'stylist',
      String customerRole = 'customer',
      double width = 390,
    }) async {
      signInAs(
        viewerRole,
        viewerRole == 'stylist' ? _stylistId : _customerId,
      );
      final rows = [conversation(customerRole: customerRole)];
      if (viewerRole == 'customer') {
        // The customer sees the same thread from the other side.
        rows.first
          ..initiator = Initiator.fromJson(_stylistJson())
          ..initiatorId = _stylistId
          ..recipient = Recipient.fromJson(_customerJson())
          ..recipientId = _customerId;
      }
      when(() => conversations.state).thenReturn(
        ConversationsState.initial().copyWith(
          conversationsState: ProcessState.success(rows),
        ),
      );
      await pumpApp(tester, const ConversationListScreen(), width: width);
    }

    testWidgets("tapping a customer's photo opens their profile",
        (tester) async {
      await pumpList(tester);

      await tester
          .tap(find.byKey(const Key('conversation-customer-avatar-5')));
      await tester.pumpAndSettle();

      expectProfileOpenedFor(tester, '42');
      verifyNever(() => router.push<Object?>(any()));
    });

    testWidgets("tapping a customer's name opens their profile",
        (tester) async {
      await pumpList(tester);

      await tester.tap(find.byKey(const Key('conversation-customer-name-5')));
      await tester.pumpAndSettle();

      expectProfileOpenedFor(tester, '42');
      verifyNever(() => router.push<Object?>(any()));
    });

    testWidgets('tapping the message preview still opens the chat',
        (tester) async {
      await pumpList(tester);

      await tester.tap(find.text('Hi, can I book for Saturday afternoon?'));
      await tester.pumpAndSettle();

      final pushed = verify(() => router.push<Object?>(captureAny()))
          .captured
          .single as ConvesationChatRoute;
      expect(pushed.args?.conversationId, '5');
      expect(pushed.args?.currentUserId, _stylistId);
      expect(find.byType(ChatCustomerProfileScreen), findsNothing);
      verifyNever(
        () => repo.getStylistAppointments(
          customerId: any(named: 'customerId'),
          perPage: any(named: 'perPage'),
          page: any(named: 'page'),
        ),
      );
    });

    testWidgets('a customer viewer: the photo opens the chat as before',
        (tester) async {
      await pumpList(tester, viewerRole: 'customer');

      expect(
        find.byKey(const Key('conversation-customer-avatar-5')),
        findsNothing,
      );
      await tester.tap(find.byType(CircleAvatar));
      await tester.pumpAndSettle();
      expect(
        verify(() => router.push<Object?>(captureAny())).captured.single,
        isA<ConvesationChatRoute>(),
      );
      expect(find.byType(ChatCustomerProfileScreen), findsNothing);
    });

    for (final width in [320.0, 360.0, 390.0]) {
      testWidgets('no overflow at $width pt', (tester) async {
        await pumpList(tester, width: width);
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const Key('conversation-customer-name-5')),
          findsOneWidget,
        );
      });
    }
  });
}
