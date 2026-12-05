import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/domain/entities/apointment/appointment.dart';
import 'package:snip_fair/core/domain/entities/appointment_lifecycle/counterparty_block_state.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/customer_appointment.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/features/safety/cubit/blocked_users.dart';
import 'package:snip_fair/features/safety/data/safety_copy.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';
import 'package:snip_fair/features/safety/data/safety_repository.dart';
import 'package:snip_fair/features/safety/widgets/appointment_messaging_section.dart';

import '../../helpers/appointment_fixtures.dart';
import 'safety_fakes.dart';

/// The appointment details messaging action follows the backend's
/// counterparty_block_state: Send a Message, Unblock (only for the person who
/// blocked) or an explanation (for the person who was blocked).
void main() {
  late FakeSafetyRepository repo;
  late SessionStatusHolder session;
  late BlockedUsersStore store;

  setUp(() {
    repo = FakeSafetyRepository();
    session = SessionStatusHolder()
      ..update(status: AuthStatus.authenticated, role: 'customer', userId: '9');
    store = BlockedUsersStore(repo, sessionStatus: session);
    getIt
      ..allowReassignment = true
      ..registerSingleton<SafetyRepository>(repo)
      ..registerSingleton<BlockedUsersStore>(store);
  });

  tearDown(getIt.reset);

  final sendButton = find.byKey(const ValueKey('appointment-send-message'));
  final unblockButton = find.byKey(const ValueKey('appointment-unblock'));
  final blockedByThem = find.byKey(const ValueKey('appointment-blocked-by-them'));
  final blockedByMe = find.byKey(const ValueKey('appointment-blocked-by-me'));

  Future<({List<String> messages, List<String> refreshes})> pump(
    WidgetTester tester,
    CounterpartyBlockState state,
  ) async {
    final messages = <String>[];
    final refreshes = <String>[];
    tester.view
      ..physicalSize = const Size(1170, 2532)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (_, __) => MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: AppointmentMessagingSection(
                blockState: state,
                counterpartyUserId: '77',
                counterpartyName: 'Thandi',
                onMessage: () => messages.add('message'),
                onRefresh: () async => refreshes.add('refresh'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (messages: messages, refreshes: refreshes);
  }

  group('payload', () {
    test('counterparty_block_state parses on both appointment views', () {
      for (final (raw, expected) in [
        ('none', CounterpartyBlockState.none),
        ('blocked_by_me', CounterpartyBlockState.blockedByMe),
        ('blocked_by_them', CounterpartyBlockState.blockedByThem),
        (null, CounterpartyBlockState.unknown),
        ('something_new', CounterpartyBlockState.unknown),
      ]) {
        final customer = CustomerAppointment.fromJson(
          v2CustomerPayload()..['counterparty_block_state'] = raw,
        );
        final stylist = StylistAppointment.fromJson(
          v2StylistPayload()..['counterparty_block_state'] = raw,
        );
        expect(customer.blockState, expected, reason: '$raw customer');
        expect(stylist.blockState, expected, reason: '$raw stylist');
      }
    });
  });

  group('messaging action', () {
    testWidgets('neither blocked: Send a Message, nothing else',
        (tester) async {
      final calls = await pump(tester, CounterpartyBlockState.none);
      expect(sendButton, findsOneWidget);
      expect(unblockButton, findsNothing);
      expect(blockedByThem, findsNothing);

      await tester.tap(sendButton);
      expect(calls.messages, ['message']);
    });

    testWidgets('I blocked them: Unblock instead of Send a Message',
        (tester) async {
      await pump(tester, CounterpartyBlockState.blockedByMe);
      expect(sendButton, findsNothing);
      expect(blockedByMe, findsOneWidget);
      expect(find.text(SafetyCopy.blockedByMeMessage('Thandi')), findsOneWidget);
      expect(find.text('Unblock Thandi'), findsOneWidget);
      expect(blockedByThem, findsNothing);
    });

    testWidgets('they blocked me: an explanation and no Unblock',
        (tester) async {
      await pump(tester, CounterpartyBlockState.blockedByThem);
      expect(sendButton, findsNothing);
      expect(unblockButton, findsNothing);
      expect(find.textContaining('Unblock'), findsNothing);
      expect(find.text(SafetyCopy.blockedByThemMessage), findsOneWidget);
    });

    testWidgets('unknown (older backend): no messaging action at all',
        (tester) async {
      await pump(tester, CounterpartyBlockState.unknown);
      expect(sendButton, findsNothing);
      expect(unblockButton, findsNothing);
      expect(blockedByThem, findsNothing);
    });

    testWidgets('unblock: confirm, call the API, then re-read the appointment',
        (tester) async {
      final calls = await pump(tester, CounterpartyBlockState.blockedByMe);

      await tester.tap(unblockButton);
      await tester.pumpAndSettle();
      expect(find.text('Unblock Thandi?'), findsOneWidget);
      await tester.tap(find.text('Unblock').last);
      await tester.pumpAndSettle();

      expect(repo.callsNamed('unblock').single.args, {'userId': '77'});
      expect(calls.refreshes, isNotEmpty, reason: 'the block state is re-read');
      expect(find.text('Unblocked.'), findsOneWidget);
    });

    testWidgets('unblock cancelled: no API call, no refresh', (tester) async {
      final calls = await pump(tester, CounterpartyBlockState.blockedByMe);
      await tester.tap(unblockButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(repo.callsNamed('unblock'), isEmpty);
      expect(calls.refreshes, isEmpty);
      expect(unblockButton, findsOneWidget);
    });

    testWidgets('unblock failure: says so and keeps the state', (tester) async {
      repo.unblock = () => err(httpFailure(500, message: 'Server down'));
      final calls = await pump(tester, CounterpartyBlockState.blockedByMe);
      await tester.tap(unblockButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unblock').last);
      await tester.pumpAndSettle();

      expect(calls.refreshes, isEmpty);
      expect(find.text('Server down'), findsOneWidget);
      expect(unblockButton, findsOneWidget);
    });

    testWidgets('a block made elsewhere in the app re-reads the state',
        (tester) async {
      repo.blocked = () => ok(const []);
      await store.load();
      final calls = await pump(tester, CounterpartyBlockState.none);

      // e.g. "Block Thandi" in the Safety panel.
      repo.blocked = () => ok([const BlockedUser(userId: '77', name: 'Thandi')]);
      await store.block('77', name: 'Thandi');
      await tester.pumpAndSettle();

      expect(calls.refreshes, isNotEmpty);
    });

    testWidgets('after the refresh the new state is shown', (tester) async {
      await pump(tester, CounterpartyBlockState.blockedByMe);
      expect(sendButton, findsNothing);
      await pump(tester, CounterpartyBlockState.none);
      expect(sendButton, findsOneWidget);
      expect(unblockButton, findsNothing);
    });
  });

  group('the details screens use the backend state', () {
    final customerScreen = File(
      'lib/features/appointments/update_create_appointment/views/'
      'update_create_appointment_screen.dart',
    ).readAsStringSync();
    final stylistScreen = File(
      'lib/features/appointments/stylist_appointments/details/views/'
      'seller_appointment_details_screen.dart',
    ).readAsStringSync();

    test('stylist: no unconditional Send a Message', () {
      expect(stylistScreen, contains('AppointmentMessagingSection('));
      expect(stylistScreen, contains('blockState: appointment.blockState'));
      expect(stylistScreen, isNot(contains("title: 'Send a Message'")));
    });

    test('customer: the booked appointment uses the section; the only plain '
        'button is the pre-booking enquiry', () {
      expect(customerScreen, contains('AppointmentMessagingSection('));
      expect(
        customerScreen,
        contains('blockState: state.fetchAppointmentState.data!.blockState'),
      );
      expect("title: 'Send a Message'".allMatches(customerScreen).length, 1);
      final plain = customerScreen.indexOf("title: 'Send a Message'");
      final guard = customerScreen.lastIndexOf('if (', plain);
      expect(
        customerScreen.substring(guard, plain),
        contains('fetchAppointmentState.isIdle'),
      );
    });
  });
}
