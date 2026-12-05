import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/models/server_error.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/domain/entities/apointment/appointment.dart';
import 'package:snip_fair/core/domain/entities/appointment_lifecycle/appointment_lifecycle.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/customer_appointment.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/widgets/verified_badge.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/features/appointments/lifecycle/cubit/appointment_lifecycle_cubit.dart';
import 'package:snip_fair/features/appointments/lifecycle/widgets/customer_lifecycle_section.dart';
import 'package:snip_fair/features/appointments/lifecycle/widgets/stylist_lifecycle_section.dart';

import '../../helpers/appointment_fixtures.dart';

class _MockAppointmentRepository extends Mock
    implements AppointmentRepository {}

void main() {
  late _MockAppointmentRepository repo;
  late AppRefreshBus bus;
  late DateTime now;

  setUp(() {
    repo = _MockAppointmentRepository();
    bus = AppRefreshBus();
    now = DateTime.utc(2026, 11, 28, 12, 30);
  });

  tearDown(() => bus.dispose());

  // Pinput's cursor blinks forever, so pumpAndSettle never settles.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<AppointmentLifecycleCubit> pump(
    WidgetTester tester,
    Widget Function(DateTime Function() clock) section,
  ) async {
    final cubit = AppointmentLifecycleCubit(
      repo,
      refreshBus: bus,
      clock: () => now,
    );
    addTearDown(cubit.close);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BlocProvider.value(
            value: cubit,
            child: SingleChildScrollView(child: section(() => now)),
          ),
        ),
      ),
    );
    return cubit;
  }

  CustomerAppointment customer({
    String status = 'approved',
    String meetupState = 'not_started',
    required List<String> actions,
  }) =>
      CustomerAppointment.fromJson(
        v2CustomerPayload(
          status: status,
          meetupState: meetupState,
          actions: actions,
        ),
      );

  group('customer', () {
    testWidgets('actions come strictly from available_actions', (tester) async {
      await pump(
        tester,
        (clock) => CustomerLifecycleSection(
          appointment: customer(actions: ['issue_meetup_code']),
          onReschedule: () {},
          onCancel: () {},
          clock: clock,
        ),
      );
      expect(find.text('Show meet-up code'), findsOneWidget);
      expect(find.text('Cancel Booking'), findsNothing);
      expect(find.text('Reschedule'), findsNothing);
      expect(find.text('Confirm service completed'), findsNothing);
      expect(find.text('Report a problem'), findsNothing);
    });

    testWidgets('completion requested: confirm and report only',
        (tester) async {
      await pump(
        tester,
        (clock) => CustomerLifecycleSection(
          appointment: customer(
            status: 'completion_requested',
            actions: ['confirm_completion', 'report_issue'],
          ),
          onReschedule: () {},
          onCancel: () {},
          clock: clock,
        ),
      );
      expect(find.text('Confirm service completed'), findsOneWidget);
      expect(find.text('Report a problem'), findsOneWidget);
      expect(find.text('Show meet-up code'), findsNothing);
      expect(find.text('Cancel Booking'), findsNothing);

      when(() => repo.confirmCompletion('42'))
          .thenAnswer((_) async => const ApiResult.success(data: null));
      await tester.tap(find.text('Confirm service completed'));
      await tester.pumpAndSettle();
      expect(find.textContaining('normal review window'), findsOneWidget);
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      verify(() => repo.confirmCompletion('42')).called(1);
    });

    testWidgets('report a problem: type and description are required',
        (tester) async {
      await pump(
        tester,
        (clock) => CustomerLifecycleSection(
          appointment: customer(
            status: 'completion_requested',
            actions: ['report_issue'],
          ),
          clock: clock,
        ),
      );
      when(
        () => repo.reportCompletionIssue(
          '42',
          type: any(named: 'type'),
          description: any(named: 'description'),
        ),
      ).thenAnswer(
        (_) async => const ApiResult.success(data: IssueReportResult()),
      );
      await tester.tap(find.text('Report a problem'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send report'));
      await tester.pump();
      expect(find.text('Choose what kind of problem this is.'), findsOneWidget);
      await tester.tap(find.text('Service issue'));
      await tester.enterText(
        find.byKey(const Key('issue-description')),
        'The braids were not finished.',
      );
      await tester.tap(find.text('Send report'));
      await tester.pumpAndSettle();
      verify(
        () => repo.reportCompletionIssue(
          '42',
          type: 'service_issue',
          description: 'The braids were not finished.',
        ),
      ).called(1);
      expect(find.text('Send report'), findsNothing, reason: 'sheet closed');
    });

    testWidgets('meet-up code: shown large, no copy, cleared on expiry',
        (tester) async {
      when(() => repo.issueMeetupCode('42')).thenAnswer(
        (_) async => ApiResult.success(
          data: MeetupCode(
            code: '012345',
            expiresAt: now.add(const Duration(minutes: 20)),
          ),
        ),
      );
      final cubit = await pump(
        tester,
        (clock) => CustomerLifecycleSection(
          appointment: customer(actions: ['issue_meetup_code', 'cancel']),
          onCancel: () {},
          clock: clock,
        ),
      );
      await tester.tap(find.text('Show meet-up code'));
      await tester.pump();
      expect(find.text('0 1 2 3 4 5'), findsOneWidget);
      expect(find.text('Expires in 20:00'), findsOneWidget);
      expect(
        find.textContaining('Never share it before you meet'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.copy), findsNothing);

      now = now.add(const Duration(minutes: 5));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Expires in 15:00'), findsOneWidget);

      now = now.add(const Duration(minutes: 15));
      await tester.pump(const Duration(minutes: 15));
      await tester.pump();
      expect(find.text('0 1 2 3 4 5'), findsNothing);
      expect(cubit.state.meetupCode, isNull);
      expect(find.text('Show meet-up code'), findsOneWidget);
    });

    testWidgets('stylist verified: confirm with name and identity badge',
        (tester) async {
      when(() => repo.confirmMeetup('42'))
          .thenAnswer((_) async => const ApiResult.success(data: null));
      await pump(
        tester,
        (clock) => CustomerLifecycleSection(
          appointment: customer(
            meetupState: 'stylist_verified',
            actions: ['confirm_meetup'],
          ),
          clock: clock,
        ),
      );
      expect(find.text('Lerato Dube'), findsOneWidget);
      expect(find.bySemanticsLabel(VerifiedBadge.semanticLabel), findsWidgets);
      await tester.tap(find.text("Confirm you've met Lerato Dube"));
      await tester.pumpAndSettle();
      verify(() => repo.confirmMeetup('42')).called(1);
      expect(
        find.textContaining('Your appointment has started'),
        findsOneWidget,
      );
    });

    testWidgets('older backend (no lifecycle): renders nothing',
        (tester) async {
      await pump(
        tester,
        (clock) => CustomerLifecycleSection(
          appointment: CustomerAppointment.fromJson(oldAppointmentPayload()),
          onReschedule: () {},
          onCancel: () {},
        ),
      );
      expect(find.byType(OutlinedButton), findsNothing);
      expect(find.byType(FilledButton), findsNothing);
    });

    testWidgets('safety hold banner', (tester) async {
      await pump(
        tester,
        (clock) => CustomerLifecycleSection(
          appointment: CustomerAppointment.fromJson(
            v2CustomerPayload(actions: const [], safetyHold: true),
          ),
        ),
      );
      expect(
        find.text(
          'This booking is on hold while our team reviews a safety report',
        ),
        findsOneWidget,
      );
    });
  });

  group('stylist', () {
    StylistAppointment stylistView({
      String status = 'approved',
      String meetupState = 'not_started',
      List<String> actions = const ['verify_meetup_code'],
      String? lockedUntil,
      Map<String, dynamic>? reschedule,
    }) =>
        StylistAppointment.fromJson(
          v2StylistPayload(
            status: status,
            meetupState: meetupState,
            actions: actions,
            lockedUntil: lockedUntil,
            reschedule: reschedule,
          ),
        );

    testWidgets('Pinput flow: wrong code shows attempts, right code closes',
        (tester) async {
      when(() => repo.verifyMeetupCode('42', code: '000000')).thenAnswer(
        (_) async => ApiResult.failure(
          error: RemoteException.serverError(
            422,
            const ServerError(message: 'Invalid'),
            code: 'MEETUP_CODE_INVALID',
            responseBody: const {
              'code': 'MEETUP_CODE_INVALID',
              'attempts_remaining': 2,
            },
          ),
        ),
      );
      when(() => repo.verifyMeetupCode('42', code: '012345'))
          .thenAnswer((_) async => const ApiResult.success(data: null));
      await pump(
        tester,
        (clock) => StylistLifecycleSection(
          appointment: stylistView(),
          clock: clock,
        ),
      );
      await tester.tap(find.text("Enter the customer's meet-up code"));
      await settle(tester);
      expect(find.byKey(const Key('meetup-code-input')), findsOneWidget);

      await tester.enterText(find.byType(EditableText), '000000');
      await settle(tester);
      verify(() => repo.verifyMeetupCode('42', code: '000000')).called(1);
      expect(
        find.text("That code isn't right. 2 attempts remaining."),
        findsOneWidget,
      );

      await tester.enterText(find.byType(EditableText), '012345');
      await settle(tester);
      verify(() => repo.verifyMeetupCode('42', code: '012345')).called(1);
      expect(find.byKey(const Key('meetup-code-input')), findsNothing);
      expect(
        find.text('Code accepted. Waiting for Thandi to confirm.'),
        findsOneWidget,
      );
    });

    testWidgets('letters cannot be typed into the code', (tester) async {
      await pump(
        tester,
        (clock) => StylistLifecycleSection(
          appointment: stylistView(),
          clock: clock,
        ),
      );
      await tester.tap(find.text("Enter the customer's meet-up code"));
      await settle(tester);
      await tester.enterText(find.byType(EditableText), '12ab');
      await tester.pump();
      final field = tester.widget<EditableText>(find.byType(EditableText));
      expect(field.controller.text, '12');
      verifyNever(() => repo.verifyMeetupCode(any(), code: any(named: 'code')));
    });

    testWidgets('locked: countdown and no code entry', (tester) async {
      await pump(
        tester,
        (clock) => StylistLifecycleSection(
          appointment: stylistView(
            lockedUntil: now.add(const Duration(minutes: 10)).toIso8601String(),
          ),
          clock: clock,
        ),
      );
      expect(find.text('Code entry locked'), findsOneWidget);
      expect(find.textContaining('Try again in 10:00'), findsOneWidget);
      final button = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text("Enter the customer's meet-up code"),
          matching: find.byType(FilledButton),
        ),
      );
      expect(button.onPressed, isNull);
    });

    testWidgets('after verification: waiting for the customer', (tester) async {
      await pump(
        tester,
        (clock) => StylistLifecycleSection(
          appointment: stylistView(
            meetupState: 'stylist_verified',
            actions: const ['share'],
          ),
          clock: clock,
        ),
      );
      expect(find.text('Waiting for Thandi to confirm'), findsOneWidget);
      expect(find.text("Enter the customer's meet-up code"), findsNothing);
    });

    testWidgets('in progress: request completion with confirmation',
        (tester) async {
      when(() => repo.requestCompletion('42'))
          .thenAnswer((_) async => const ApiResult.success(data: null));
      await pump(
        tester,
        (clock) => StylistLifecycleSection(
          appointment: stylistView(
            status: 'in_progress',
            actions: const ['request_completion'],
          ),
          clock: clock,
        ),
      );
      await tester.tap(find.text('Request completion'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Request'));
      await tester.pumpAndSettle();
      verify(() => repo.requestCompletion('42')).called(1);
    });

    testWidgets('reschedule request: proposed vs original, accept',
        (tester) async {
      when(() => repo.respondReschedule('42', accept: true))
          .thenAnswer((_) async => const ApiResult.success(data: null));
      await pump(
        tester,
        (clock) => StylistLifecycleSection(
          appointment: stylistView(
            status: 'reschedule_requested',
            actions: const ['respond_reschedule'],
            reschedule: const {
              'proposed_date': '2026-11-30',
              'proposed_time': '9:00 AM',
            },
          ),
          clock: clock,
        ),
      );
      expect(find.text('Original: 2026-11-28 at 2:30 PM'), findsOneWidget);
      expect(find.text('Proposed: 2026-11-30 at 9:00 AM'), findsOneWidget);
      await tester.tap(find.text('Accept new time'));
      await tester.pumpAndSettle();
      verify(() => repo.respondReschedule('42', accept: true)).called(1);
    });

    testWidgets('older backend: nothing from the section', (tester) async {
      await pump(
        tester,
        (clock) => StylistLifecycleSection(
          appointment: StylistAppointment.fromJson(oldAppointmentPayload()),
        ),
      );
      expect(find.byType(FilledButton), findsNothing);
    });
  });

  group('VerifiedBadge', () {
    for (final (value, shown) in [
      (true, true),
      (false, false),
      (null, false)
    ]) {
      testWidgets('identity_verified=$value → shown=$shown', (tester) async {
        await tester.pumpWidget(
          MaterialApp(home: VerifiedBadge(verified: value)),
        );
        expect(
          find.bySemanticsLabel(VerifiedBadge.semanticLabel),
          shown ? findsOneWidget : findsNothing,
        );
      });
    }
  });
}
