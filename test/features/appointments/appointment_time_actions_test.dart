import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/domain/entities/appointment_lifecycle/appointment_lifecycle.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/customer_appointment.dart';
import 'package:snip_fair/core/domain/entities/apointment/appointment.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/features/appointments/lifecycle/cubit/appointment_lifecycle_cubit.dart';
import 'package:snip_fair/features/appointments/lifecycle/widgets/customer_lifecycle_section.dart';
import 'package:snip_fair/features/appointments/lifecycle/widgets/stylist_lifecycle_section.dart';

import '../../helpers/appointment_fixtures.dart';

class _MockAppointmentRepository extends Mock
    implements AppointmentRepository {}

/// The app shows only the actions the backend lists for the appointment
/// (status AND time). The reported booking: approved for 2026-10-07 07:52,
/// never started — the backend now lists only `dispute`.
void main() {
  /// Appointment 74 as the backend now sends it to the customer.
  Map<String, dynamic> appointment74Customer() => v2CustomerPayload(
        actions: const ['dispute'],
      )
        ..['appointment_date'] = '2026-10-07'
        ..['appointment_time'] = '07:52:00'
        ..['appointment_code'] = null
        ..['completion_code'] = null;

  Map<String, dynamic> appointment74Stylist() =>
      v2StylistPayload(actions: const ['dispute'])
        ..['appointment_date'] = '2026-10-07'
        ..['appointment_time'] = '07:52:00';

  group('lifecycleAllows', () {
    test('only what the backend lists', () {
      final lifecycle =
          CustomerAppointment.fromJson(appointment74Customer()).lifecycle;
      for (final action in [
        AppointmentAction.cancel,
        AppointmentAction.reschedule,
        AppointmentAction.issueMeetupCode,
        AppointmentAction.share,
        AppointmentAction.safety,
        AppointmentAction.shareLocation,
        AppointmentAction.requestPayment,
        AppointmentAction.legacyConfirmCode,
      ]) {
        expect(lifecycleAllows(lifecycle, action), isFalse, reason: action);
      }
      expect(lifecycleAllows(lifecycle, AppointmentAction.dispute), isTrue);
    });

    test('no lifecycle block: nothing, whatever the status says', () {
      for (final action in [
        AppointmentAction.approve,
        AppointmentAction.cancel,
        AppointmentAction.dispute,
        AppointmentAction.requestPayment,
        AppointmentAction.legacyConfirmCode,
      ]) {
        expect(lifecycleAllows(null, action), isFalse, reason: action);
      }
    });

    test('request_payment is a known action name', () {
      expect(AppointmentAction.requestPayment, 'request_payment');
    });
  });

  group('lifecycle sections for the long-past booking', () {
    late _MockAppointmentRepository repo;
    late AppRefreshBus bus;

    setUp(() {
      repo = _MockAppointmentRepository();
      bus = AppRefreshBus();
    });

    tearDown(() => bus.dispose());

    Future<void> pump(WidgetTester tester, Widget section) async {
      final cubit = AppointmentLifecycleCubit(
        repo,
        refreshBus: bus,
        clock: () => DateTime.utc(2026, 11, 27, 10),
      );
      addTearDown(cubit.close);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BlocProvider.value(
              value: cubit,
              child: SingleChildScrollView(child: section),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('customer: no cancel, reschedule or meet-up code',
        (tester) async {
      await pump(
        tester,
        CustomerLifecycleSection(
          appointment: CustomerAppointment.fromJson(appointment74Customer()),
          onReschedule: () {},
          onCancel: () {},
          clock: () => DateTime.utc(2026, 11, 27, 10),
        ),
      );
      expect(find.text('Cancel Booking'), findsNothing);
      expect(find.text('Reschedule'), findsNothing);
      expect(find.text('Show meet-up code'), findsNothing);
    });

    testWidgets('customer: the same booking upcoming still offers them',
        (tester) async {
      await pump(
        tester,
        CustomerLifecycleSection(
          appointment: CustomerAppointment.fromJson(
            v2CustomerPayload(actions: const ['cancel', 'reschedule']),
          ),
          onReschedule: () {},
          onCancel: () {},
          clock: () => DateTime.utc(2026, 11, 27, 10),
        ),
      );
      expect(find.text('Cancel Booking'), findsOneWidget);
      expect(find.text('Reschedule'), findsOneWidget);
    });

    testWidgets('stylist: no check-in or start', (tester) async {
      await pump(
        tester,
        StylistLifecycleSection(
          appointment: StylistAppointment.fromJson(appointment74Stylist()),
        ),
      );
      expect(find.text("Enter the customer's meet-up code"), findsNothing);
      expect(find.text('Mark service finished'), findsNothing);
    });
  });

  group('the detail screens never decide actions from the status', () {
    final stylistScreen = File(
      'lib/features/appointments/stylist_appointments/details/views/'
      'seller_appointment_details_screen.dart',
    ).readAsStringSync();
    final customerScreen = File(
      'lib/features/appointments/update_create_appointment/views/'
      'update_create_appointment_screen.dart',
    ).readAsStringSync();

    test('no status fallback for actions', () {
      expect(stylistScreen, isNot(contains('legacy:')));
      expect(stylistScreen, contains('lifecycleAllows(lifecycle, action)'));
      expect(
        customerScreen,
        isNot(contains('status-based actions')),
        reason: 'the old-backend cancel/reschedule block is gone',
      );
    });

    test('payment requests follow request_payment, not "approved"', () {
      final button = stylistScreen.indexOf("'Request Additional Payment'");
      final gate = stylistScreen.lastIndexOf('if (', button);
      expect(
        stylistScreen.substring(gate, button),
        contains('allows(AppointmentAction.requestPayment)'),
      );
      expect(
        stylistScreen.substring(gate, button),
        isNot(contains('isApprovedStatus')),
      );
    });

    test('disputes follow the backend only', () {
      final dispute = customerScreen.indexOf('SubmitDisputeBottomSheet(');
      final gate = customerScreen.lastIndexOf('if (', dispute);
      final condition = customerScreen.substring(gate, dispute);
      expect(condition, contains('AppointmentAction.dispute'));
      expect(condition, isNot(contains('isApprovedStatus')));
      expect(condition, isNot(contains('?? true')));
    });
  });
}
