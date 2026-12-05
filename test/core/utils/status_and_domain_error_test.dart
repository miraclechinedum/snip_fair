import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/core/data/models/server_error.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/customer_appointment.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/push_contract.dart';
import 'package:snip_fair/core/utils/app_extensions.dart';
import 'package:snip_fair/features/appointments/customer_appointments/views/appointements_main_screen.dart';
import 'package:snip_fair/features/appointments/lifecycle/cubit/appointment_lifecycle_cubit.dart';
import 'package:snip_fair/features/appointments/lifecycle/widgets/lifecycle_common.dart';
import 'package:snip_fair/features/stylists/onboard/data/identity_upload_rules.dart';

RemoteException _err(
  int status,
  String? code, {
  Map<String, dynamic> extra = const {},
  String message = '',
}) =>
    RemoteException.serverError(
      status,
      ServerError(message: message),
      code: code,
      responseBody: {'message': message, 'code': code, ...extra},
    );

void main() {
  group('StatusCodeMapper', () {
    test('legacy confirmed and v2 in_progress read "In progress"', () {
      expect('confirmed'.toStatusText(), 'In progress');
      expect('in_progress'.toStatusText(), 'In progress');
      expect('confirmed'.toStylistStatusText(), 'In progress');
      expect('confirmed'.isInProgressStatus, isTrue);
      expect('in_progress'.isInProgressStatus, isTrue);
      expect('approved'.isInProgressStatus, isFalse);
    });

    test('completion_requested is role-aware', () {
      expect(
        'completion_requested'.toCustomerStatusText(),
        'Awaiting your confirmation',
      );
      expect(
        'completion_requested'.toStylistStatusText(),
        'Waiting for customer',
      );
      expect('completion_requested'.isCompletionRequestedStatus, isTrue);
    });

    test('reschedule_requested', () {
      expect('reschedule_requested'.toStatusText(), 'Reschedule requested');
      expect('reschedule_requested'.isRescheduleRequestedStatus, isTrue);
      expect('reschedule_requested'.toStatusColor(), Colors.orange);
    });

    test('unknown statuses get a neutral label, null an empty one', () {
      expect('on_ice'.toStatusText(), 'Status updated');
      expect('on_ice'.toStatusColor(), Colors.grey);
      expect((null as String?).toStatusText(), '');
    });

    test('existing labels are unchanged', () {
      expect('pending'.toStatusText(), 'Awaiting stylist approval');
      expect('completed'.toStatusText(), 'Appointment Completed');
      expect('canceled'.toStatusText(), 'Appointment Canceled');
    });
  });

  group('DomainError', () {
    test('MEETUP_CODE_INVALID carries attempts_remaining', () {
      final e = DomainError.from(
        _err(422, 'MEETUP_CODE_INVALID', extra: {'attempts_remaining': 2}),
      );
      expect(e.kind, DomainErrorKind.meetupCodeInvalid);
      expect(e.attemptsRemaining, 2);
      expect(e.message, contains('2 attempts remaining'));
      final last = DomainError.from(
        _err(422, 'MEETUP_CODE_INVALID', extra: {'attempts_remaining': '1'}),
      );
      expect(last.message, contains('1 attempt remaining'));
    });

    test('MEETUP_LOCKED carries locked_until', () {
      final e = DomainError.from(
        _err(423, 'MEETUP_LOCKED', extra: {
          'locked_until': '2026-11-28T13:00:00Z',
        }),
      );
      expect(e.kind, DomainErrorKind.meetupLocked);
      expect(e.lockedUntil, DateTime.utc(2026, 11, 28, 13));
    });

    test('LEGACY_CODE_LOCKED carries retry_after', () {
      final e = DomainError.from(
        _err(429, 'LEGACY_CODE_LOCKED', extra: {'retry_after': 600}),
      );
      expect(e.retryAfter, const Duration(minutes: 10));
      expect(e.message, contains('10 minutes'));
    });

    test('codes map by code, not status', () {
      expect(
        DomainError.from(_err(401, 'ACCOUNT_SUSPENDED')).kind,
        DomainErrorKind.accountSuspended,
      );
      expect(
        DomainError.from(_err(403, 'ACCOUNT_SUSPENDED')).isGlobal,
        isTrue,
      );
      expect(
        DomainError.from(_err(400, 'STYLIST_NOT_BOOKABLE')).message,
        DomainError.stylistNotBookableMessage,
      );
      expect(
        DomainError.from(_err(403, 'STYLIST_NOT_ELIGIBLE')).message,
        'Your profile must be approved before you can accept bookings',
      );
      expect(
        DomainError.from(_err(423, 'SAFETY_HOLD')).message,
        'This booking is on hold while our team reviews a safety report',
      );
      expect(
        DomainError.from(_err(409, 'APPOINTMENT_STARTED')).shouldRefresh,
        isTrue,
      );
      expect(
        DomainError.from(_err(409, 'APP_UPDATE_REQUIRED')).kind,
        DomainErrorKind.appUpdateRequired,
      );
      expect(
        DomainError.from(_err(503, 'IDENTITY_PROVIDER_UNAVAILABLE')).message,
        "Identity verification isn't available yet. We'll let you know "
        'when it is.',
      );
      expect(
        DomainError.from(_err(403, 'IDENTITY_VERIFICATION_REQUIRED')).message,
        'Verify your identity to book in-person appointments',
      );
    });

    test('a 409 without code is a stale state; others use the server text', () {
      final stale = DomainError.from(_err(409, null));
      expect(stale.kind, DomainErrorKind.wrongState);
      expect(stale.shouldRefresh, isTrue);
      expect(
        DomainError.from(_err(422, null, message: 'The date is invalid.'))
            .message,
        'The date is invalid.',
      );
      expect(
        DomainError.from(Exception('x'), fallback: 'Fallback').message,
        'Fallback',
      );
    });

    test('backend "state moved on" codes refresh and keep the server text', () {
      for (final code in const [
        'INVALID_APPOINTMENT_STATE',
        'MEETUP_ALREADY_VERIFIED',
        'MEETUP_NOT_VERIFIED',
        'MEETUP_CODE_NOT_ISSUED',
        'RESCHEDULE_PENDING',
        'LIFECYCLE_VERSION_MISMATCH',
        'CHECKIN_ALREADY_ANSWERED',
      ]) {
        final error = DomainError.from(
          _err(409, code, message: 'The other person already did this.'),
        );
        expect(error.kind, DomainErrorKind.wrongState, reason: code);
        expect(error.shouldRefresh, isTrue, reason: code);
        expect(error.message, 'The other person already did this.');
      }
    });
  });

  group('GlobalDomainErrors', () {
    test('reports global errors once per quiet period', () {
      var now = DateTime(2026, 11, 27, 10);
      final notifier = GlobalDomainErrors(clock: () => now);
      final seen = <DomainErrorKind>[];
      notifier.stream.listen((e) => seen.add(e.kind));
      const suspended = DomainError(
        kind: DomainErrorKind.accountSuspended,
        message: 'x',
      );
      expect(notifier.report(suspended), isTrue);
      expect(notifier.report(suspended), isFalse);
      expect(
        notifier.report(
          const DomainError(kind: DomainErrorKind.safetyHold, message: 'x'),
        ),
        isFalse,
        reason: 'not global',
      );
      now = now.add(const Duration(seconds: 11));
      expect(notifier.report(suspended), isTrue);
    });

    test('the interceptor reports suspension and passes the error on',
        () async {
      final notifier = GlobalDomainErrors();
      final reported = <DomainError>[];
      notifier.stream.listen(reported.add);
      final dio = Dio()
        ..interceptors.addAll([
          InterceptorsWrapper(
            onRequest: (options, handler) => handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.badResponse,
                response: Response<Map<String, dynamic>>(
                  requestOptions: options,
                  statusCode: 401,
                  data: {
                    'message': 'Your account is suspended.',
                    'code': 'ACCOUNT_SUSPENDED',
                  },
                ),
              ),
              true,
            ),
          ),
          DomainErrorInterceptor(notifier: notifier),
        ]);
      await expectLater(
        dio.get<void>('http://127.0.0.1:1/x'),
        throwsA(isA<DioException>()),
      );
      await Future<void>.delayed(Duration.zero);
      expect(reported.single.kind, DomainErrorKind.accountSuspended);
      expect(reported.single.message, 'Your account is suspended.');
    });
  });

  group('helpers', () {
    test('codeSuffix copies the code exactly (leading zeros, letters)', () {
      expect(codeSuffix('SF-012345'), '012345');
      expect(codeSuffix('CP-0042AB'), '0042AB');
      expect(codeSuffix('123456'), '123456');
      expect(codeSuffix(null), '');
      expect(codeSuffix('  '), '');
      // The old copy used the first digit run: 'CP-0042AB' → 42.
      expect('CP-0042AB'.pickNumber(), 42);
    });

    test('reschedule date/time formats (Y-m-d, g:i A)', () {
      expect(formatRescheduleDate(DateTime(2026, 3, 7)), '2026-03-07');
      expect(
        formatRescheduleTime(const TimeOfDay(hour: 14, minute: 5)),
        '2:05 PM',
      );
      expect(
        formatRescheduleTime(const TimeOfDay(hour: 0, minute: 30)),
        '12:30 AM',
      );
      expect(
        formatRescheduleTime(const TimeOfDay(hour: 12, minute: 0)),
        '12:00 PM',
      );
      expect(
        formatRescheduleTime(const TimeOfDay(hour: 9, minute: 0)),
        '9:00 AM',
      );
    });

    test('countdown format', () {
      expect(formatCountdown(const Duration(minutes: 19, seconds: 5)), '19:05');
      expect(formatCountdown(const Duration(seconds: -3)), '00:00');
      expect(
        formatCountdown(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03',
      );
    });

    test('customer list location: distance, else address, never "null"', () {
      expect(
        customerAppointmentLocation(
          CustomerAppointment(distanceFromStylist: '3.4', serviceNotes: 'x'),
        ),
        '3.4 km away',
      );
      expect(
        customerAppointmentLocation(
          CustomerAppointment(serviceNotes: '12 Long Street'),
        ),
        '12 Long Street',
      );
      expect(
        customerAppointmentLocation(CustomerAppointment(serviceNotes: 'null')),
        isNull,
      );
      expect(customerAppointmentLocation(CustomerAppointment()), isNull);
    });

    test('identity upload rules: jpg/jpeg/png/pdf up to 10 MB', () {
      expect(validateIdentityUpload(path: '/a/id.JPG', sizeBytes: 100), isNull);
      expect(validateIdentityUpload(path: '/a/id.pdf', sizeBytes: 100), isNull);
      expect(
        validateIdentityUpload(path: '/a/id.heic', sizeBytes: 100),
        IdentityUploadRules.wrongTypeMessage,
      );
      expect(
        validateIdentityUpload(
          path: '/a/id.png',
          sizeBytes: IdentityUploadRules.maxBytes + 1,
        ),
        IdentityUploadRules.tooLargeMessage,
      );
    });

    test('every lifecycle push refreshes the open appointment', () {
      for (final event in [
        'appointment.meetup_code_verified',
        'appointment.started',
        'appointment.completion_requested',
        'appointment.completed',
        'appointment.reschedule_requested',
        'appointment.reschedule_accepted',
        'appointment.reschedule_declined',
        'appointment.safety_hold',
        'appointment.safety_hold_released',
      ]) {
        final topics = topicsForPush({
          'type': 'appointment',
          'type_identifier': '42',
          'event': event,
        });
        expect(
          topics,
          contains(const RefreshTopic.appointmentDetail('42')),
          reason: event,
        );
      }
      expect(
        topicsForPush({'type': 'identity', 'type_identifier': '9'}),
        contains(const RefreshTopic.profile()),
      );
    });
  });
}
