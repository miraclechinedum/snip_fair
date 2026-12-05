import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/models/remote/simple_response.dart';
import 'package:snip_fair/core/data/models/server_error.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/domain/entities/appointment_lifecycle/appointment_lifecycle.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/features/appointments/lifecycle/cubit/appointment_lifecycle_cubit.dart';

class _MockAppointmentRepository extends Mock
    implements AppointmentRepository {}

ApiResult<T> _fail<T>(
  int status,
  String? code, [
  Map<String, dynamic> extra = const {},
]) =>
    ApiResult.failure(
      error: RemoteException.serverError(
        status,
        const ServerError(message: 'Refused'),
        code: code,
        responseBody: {'code': code, ...extra},
      ),
    );

void main() {
  late _MockAppointmentRepository repo;
  late AppRefreshBus bus;
  late List<RefreshTopic> published;
  late StreamSubscription<RefreshTopic> sub;
  var now = DateTime.utc(2026, 11, 28, 12, 30);

  AppointmentLifecycleCubit build() =>
      AppointmentLifecycleCubit(repo, refreshBus: bus, clock: () => now);

  setUp(() {
    repo = _MockAppointmentRepository();
    bus = AppRefreshBus();
    published = [];
    sub = bus.stream.listen(published.add);
    now = DateTime.utc(2026, 11, 28, 12, 30);
  });

  tearDown(() async {
    await sub.cancel();
    await bus.dispose();
  });

  Future<void> flush() => Future<void>.delayed(Duration.zero);

  group('customer: meet-up code', () {
    test('issues and shows the code; publishes the appointment topics',
        () async {
      when(() => repo.issueMeetupCode('42')).thenAnswer(
        (_) async => ApiResult.success(
          data: MeetupCode(
            code: '012345',
            expiresAt: now.add(const Duration(minutes: 20)),
          ),
        ),
      );
      final cubit = build();
      expect(await cubit.issueMeetupCode('42'), isTrue);
      expect(cubit.state.meetupCode?.code, '012345');
      await flush();
      expect(published, contains(const RefreshTopic.appointmentDetail('42')));
      expect(published, contains(const RefreshTopic.appointments('42')));
      await cubit.close();
    });

    test('the code is cleared when it expires', () async {
      // Real clock, short validity: the expiry timer must clear the code.
      final cubit = AppointmentLifecycleCubit(repo, refreshBus: bus);
      when(() => repo.issueMeetupCode('42')).thenAnswer(
        (_) async => ApiResult.success(
          data: MeetupCode(
            code: '654321',
            expiresAt: DateTime.now().add(const Duration(milliseconds: 150)),
          ),
        ),
      );
      await cubit.issueMeetupCode('42');
      expect(cubit.state.meetupCode, isNotNull);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(cubit.state.meetupCode, isNull);
      await cubit.close();
    });

    test('an already-expired code is never shown', () async {
      when(() => repo.issueMeetupCode('42')).thenAnswer(
        (_) async => ApiResult.success(
          data: MeetupCode(
            code: '111111',
            expiresAt: now.subtract(const Duration(seconds: 1)),
          ),
        ),
      );
      final cubit = build();
      await cubit.issueMeetupCode('42');
      expect(cubit.state.meetupCode, isNull);
      await cubit.close();
    });

    test('a double tap sends one request', () async {
      final answer = Completer<ApiResult<MeetupCode>>();
      when(() => repo.issueMeetupCode('42')).thenAnswer((_) => answer.future);
      final cubit = build();
      final first = cubit.issueMeetupCode('42');
      expect(await cubit.issueMeetupCode('42'), isFalse);
      expect(await cubit.confirmMeetup('42'), isFalse, reason: 'busy');
      answer.complete(
        const ApiResult.success(data: MeetupCode(code: '222222')),
      );
      expect(await first, isTrue);
      verify(() => repo.issueMeetupCode('42')).called(1);
      verifyNever(() => repo.confirmMeetup(any()));
      await cubit.close();
    });

    test('confirming the meet-up clears the code', () async {
      when(() => repo.issueMeetupCode('42')).thenAnswer(
        (_) async => const ApiResult.success(data: MeetupCode(code: '333333')),
      );
      when(() => repo.confirmMeetup('42'))
          .thenAnswer((_) async => const ApiResult.success(data: null));
      final cubit = build();
      await cubit.issueMeetupCode('42');
      expect(await cubit.confirmMeetup('42'), isTrue);
      expect(cubit.state.meetupCode, isNull);
      expect(cubit.state.lastSuccess, AppointmentAction.confirmMeetup);
      await cubit.close();
    });
  });

  group('customer: completion and issues', () {
    test('confirming completion refreshes money topics', () async {
      when(() => repo.confirmCompletion('42'))
          .thenAnswer((_) async => const ApiResult.success(data: null));
      final cubit = build();
      expect(await cubit.confirmCompletion('42'), isTrue);
      await flush();
      expect(
        published,
        containsAll(const [
          RefreshTopic.appointmentDetail('42'),
          RefreshTopic.wallet(),
          RefreshTopic.earnings(),
        ]),
      );
      await cubit.close();
    });

    test('SAFETY_HOLD refuses and refreshes the appointment', () async {
      when(() => repo.confirmCompletion('42'))
          .thenAnswer((_) async => _fail(423, 'SAFETY_HOLD'));
      final cubit = build();
      expect(await cubit.confirmCompletion('42'), isFalse);
      expect(cubit.state.error?.kind, DomainErrorKind.safetyHold);
      expect(
        cubit.state.error?.message,
        'This booking is on hold while our team reviews a safety report',
      );
      expect(cubit.state.failedAction, AppointmentAction.confirmCompletion);
      await flush();
      expect(published, contains(const RefreshTopic.appointmentDetail('42')));
      await cubit.close();
    });

    test('report a problem sends type and trimmed description', () async {
      when(
        () => repo.reportCompletionIssue(
          '42',
          type: any(named: 'type'),
          description: any(named: 'description'),
        ),
      ).thenAnswer(
        (_) async => const ApiResult.success(
          data: IssueReportResult(safetyCaseReference: 'SC-1'),
        ),
      );
      final cubit = build();
      expect(
        await cubit.reportIssue(
          '42',
          type: IssueType.safetyConcern,
          description: '  He was aggressive.  ',
        ),
        isTrue,
      );
      verify(
        () => repo.reportCompletionIssue(
          '42',
          type: 'safety_concern',
          description: 'He was aggressive.',
        ),
      ).called(1);
      expect(cubit.state.lastIssueReport?.safetyCaseReference, 'SC-1');
      await flush();
      expect(published, contains(const RefreshTopic.safety('42')));
      await cubit.close();
    });
  });

  group('customer: reschedule', () {
    test('sends Y-m-d and g:i A', () async {
      when(
        () => repo.requestReschedule(
          '42',
          newDate: any(named: 'newDate'),
          newTime: any(named: 'newTime'),
        ),
      ).thenAnswer((_) async => ApiResult.success(data: SimpleResponse()));
      final cubit = build();
      expect(
        await cubit.requestReschedule(
          '42',
          date: DateTime(2026, 12, 2),
          time: const TimeOfDay(hour: 15, minute: 0),
        ),
        isTrue,
      );
      verify(
        () => repo.requestReschedule(
          '42',
          newDate: '2026-12-02',
          newTime: '3:00 PM',
        ),
      ).called(1);
      await cubit.close();
    });

    test('RESCHEDULE_WINDOW_CLOSED gives a clear message', () async {
      when(
        () => repo.requestReschedule(
          '42',
          newDate: any(named: 'newDate'),
          newTime: any(named: 'newTime'),
        ),
      ).thenAnswer((_) async => _fail(422, 'RESCHEDULE_WINDOW_CLOSED'));
      final cubit = build();
      expect(
        await cubit.requestReschedule(
          '42',
          date: DateTime(2026, 12, 2),
          time: const TimeOfDay(hour: 9, minute: 0),
        ),
        isFalse,
      );
      expect(cubit.state.error?.kind, DomainErrorKind.rescheduleWindowClosed);
      expect(cubit.state.error?.message, contains('too close'));
      await cubit.close();
    });

    test('APP_UPDATE_REQUIRED is mapped (and is global)', () async {
      when(
        () => repo.requestReschedule(
          '42',
          newDate: any(named: 'newDate'),
          newTime: any(named: 'newTime'),
        ),
      ).thenAnswer((_) async => _fail(409, 'APP_UPDATE_REQUIRED'));
      final cubit = build();
      await cubit.requestReschedule(
        '42',
        date: DateTime(2026, 12, 2),
        time: const TimeOfDay(hour: 9, minute: 0),
      );
      expect(cubit.state.error?.kind, DomainErrorKind.appUpdateRequired);
      expect(cubit.state.error?.isGlobal, isTrue);
      await cubit.close();
    });
  });

  group('stylist', () {
    test('a correct code marks the meet-up verified', () async {
      when(() => repo.verifyMeetupCode('42', code: '012345'))
          .thenAnswer((_) async => const ApiResult.success(data: null));
      final cubit = build();
      expect(await cubit.verifyMeetupCode('42', '012345'), isTrue);
      expect(cubit.state.meetupVerified, isTrue);
      await cubit.close();
    });

    test('anything but six digits is never sent', () async {
      final cubit = build();
      expect(await cubit.verifyMeetupCode('42', '12345'), isFalse);
      expect(await cubit.verifyMeetupCode('42', '12a456'), isFalse);
      verifyNever(() => repo.verifyMeetupCode(any(), code: any(named: 'code')));
      await cubit.close();
    });

    test('MEETUP_CODE_INVALID keeps attempts_remaining', () async {
      when(() => repo.verifyMeetupCode('42', code: '000000')).thenAnswer(
        (_) async => _fail(422, 'MEETUP_CODE_INVALID', {
          'attempts_remaining': 3,
        }),
      );
      final cubit = build();
      expect(await cubit.verifyMeetupCode('42', '000000'), isFalse);
      expect(cubit.state.attemptsRemaining, 3);
      expect(cubit.state.error?.message, contains('3 attempts remaining'));
      expect(cubit.state.lockedUntil, isNull);
      await cubit.close();
    });

    test('MEETUP_LOCKED keeps locked_until', () async {
      when(() => repo.verifyMeetupCode('42', code: '000000')).thenAnswer(
        (_) async => _fail(423, 'MEETUP_LOCKED', {
          'locked_until': '2026-11-28T12:45:00Z',
        }),
      );
      final cubit = build();
      await cubit.verifyMeetupCode('42', '000000');
      expect(cubit.state.lockedUntil, DateTime.utc(2026, 11, 28, 12, 45));
      expect(cubit.state.error?.kind, DomainErrorKind.meetupLocked);
      await cubit.close();
    });

    test('MEETUP_CODE_EXPIRED and a 409 wrong state refresh', () async {
      when(() => repo.verifyMeetupCode('42', code: '000000'))
          .thenAnswer((_) async => _fail(422, 'MEETUP_CODE_EXPIRED'));
      final cubit = build();
      await cubit.verifyMeetupCode('42', '000000');
      expect(cubit.state.error?.kind, DomainErrorKind.meetupCodeExpired);
      when(() => repo.verifyMeetupCode('42', code: '000000'))
          .thenAnswer((_) async => _fail(409, null));
      await cubit.verifyMeetupCode('42', '000000');
      expect(cubit.state.error?.kind, DomainErrorKind.wrongState);
      await flush();
      expect(
        published.where((t) => t == const RefreshTopic.appointmentDetail('42')),
        hasLength(2),
      );
      await cubit.close();
    });

    test('request completion and respond to a reschedule', () async {
      when(() => repo.requestCompletion('42'))
          .thenAnswer((_) async => const ApiResult.success(data: null));
      when(() => repo.respondReschedule('42', accept: false))
          .thenAnswer((_) async => const ApiResult.success(data: null));
      final cubit = build();
      expect(await cubit.requestCompletion('42'), isTrue);
      expect(await cubit.respondReschedule('42', accept: false), isTrue);
      verify(() => repo.respondReschedule('42', accept: false)).called(1);
      await flush();
      expect(published, contains(const RefreshTopic.dashboard()));
      await cubit.close();
    });

    test('APPOINTMENT_STARTED is mapped and refreshes', () async {
      when(() => repo.requestCompletion('42'))
          .thenAnswer((_) async => _fail(409, 'APPOINTMENT_STARTED'));
      final cubit = build();
      await cubit.requestCompletion('42');
      expect(cubit.state.error?.kind, DomainErrorKind.appointmentStarted);
      expect(cubit.state.error?.shouldRefresh, isTrue);
      await cubit.close();
    });
  });

  test('closing forgets the meet-up code timer', () async {
    when(() => repo.issueMeetupCode('42')).thenAnswer(
      (_) async => ApiResult.success(
        data: MeetupCode(
          code: '444444',
          expiresAt: now.add(const Duration(minutes: 5)),
        ),
      ),
    );
    final cubit = build();
    await cubit.issueMeetupCode('42');
    await cubit.close();
    expect(cubit.isClosed, isTrue);
  });
}
