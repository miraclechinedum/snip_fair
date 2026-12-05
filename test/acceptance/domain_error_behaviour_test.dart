import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/core/data/models/server_error.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/error_interceptor.dart';
import 'package:snip_fair/core/presentation/widgets/global_domain_error_listener.dart';

/// Boundary 7: DomainError → user-facing behaviour. Already proven
/// elsewhere (not repeated): MEETUP_CODE_INVALID / MEETUP_LOCKED /
/// APPOINTMENT_STARTED / SAFETY_HOLD in the lifecycle cubit
/// (test/features/appointments/appointment_lifecycle_cubit_test.dart) and
/// widgets (lifecycle_widgets_test.dart); USER_BLOCKED in chat
/// (test/features/safety/chat_user_blocked_test.dart). Added here: the
/// mapping table in one place, and the app-wide listener + interceptor.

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
  group('mapping (code first, never only the status)', () {
    test('USER_BLOCKED: clear message, local, no refresh', () {
      final e = DomainError.from(
        _err(403, 'USER_BLOCKED', message: 'Forbidden'),
      );
      expect(e.kind, DomainErrorKind.userBlocked);
      expect(e.message, DomainError.userBlockedMessage);
      expect(e.isGlobal, isFalse);
      expect(e.shouldRefresh, isFalse);
    });

    test('SAFETY_HOLD 423: hold message, refresh, not global', () {
      final e = DomainError.from(_err(423, 'SAFETY_HOLD'));
      expect(e.kind, DomainErrorKind.safetyHold);
      expect(e.statusCode, 423);
      expect(e.message, DomainError.safetyHoldMessage);
      expect(e.shouldRefresh, isTrue);
      expect(e.isGlobal, isFalse);
      // A 423 is not a meet-up lock unless the code says so.
      expect(
        DomainError.from(_err(423, 'MEETUP_LOCKED')).kind,
        DomainErrorKind.meetupLocked,
      );
    });

    test('APPOINTMENT_STARTED 409: says why cancel is refused, refreshes', () {
      final e = DomainError.from(_err(409, 'APPOINTMENT_STARTED'));
      expect(e.message, DomainError.appointmentStartedMessage);
      expect(e.message, contains('Report a problem'));
      expect(e.shouldRefresh, isTrue);
    });

    test('MEETUP_CODE_INVALID: attempts_remaining 0 says none left', () {
      final e = DomainError.from(
        _err(422, 'MEETUP_CODE_INVALID', extra: {'attempts_remaining': 0}),
      );
      expect(e.attemptsRemaining, 0);
      expect(e.message, contains('No attempts left'));
      expect(e.shouldRefresh, isFalse);
    });

    test('MEETUP_LOCKED: locked_until parsed, lock message', () {
      final e = DomainError.from(
        _err(
          423,
          'MEETUP_LOCKED',
          extra: {'locked_until': '2026-11-28T13:00:00+00:00'},
        ),
      );
      expect(e.lockedUntil, DateTime.utc(2026, 11, 28, 13));
      expect(e.message, DomainError.meetupLockedMessage);
    });

    test('ACCOUNT_SUSPENDED and APP_UPDATE_REQUIRED are global', () {
      final suspended = DomainError.from(
        _err(403, 'ACCOUNT_SUSPENDED', message: 'Suspended for review.'),
      );
      expect(suspended.isGlobal, isTrue);
      expect(suspended.message, 'Suspended for review.');
      expect(
        DomainError.from(_err(403, 'ACCOUNT_SUSPENDED')).message,
        DomainError.accountSuspendedMessage,
      );
      final update = DomainError.from(
        _err(409, 'APP_UPDATE_REQUIRED', message: 'old'),
      );
      expect(update.isGlobal, isTrue);
      expect(update.message, DomainError.appUpdateRequiredMessage);
    });

    test('codes are matched case-insensitively', () {
      expect(
        DomainError.from(_err(403, 'user_blocked')).kind,
        DomainErrorKind.userBlocked,
      );
    });
  });

  group('401 ACCOUNT_SUSPENDED is not an expired session', () {
    Future<void> answer(Dio dio) => expectLater(
          dio.get<void>('http://127.0.0.1:1/x'),
          throwsA(isA<DioException>()),
        );

    Dio dioAnswering401(Map<String, dynamic> body, List<String> expired) =>
        Dio()
          ..interceptors.addAll([
            InterceptorsWrapper(
              onRequest: (options, handler) => handler.reject(
                DioException(
                  requestOptions: options,
                  type: DioExceptionType.badResponse,
                  response: Response<Map<String, dynamic>>(
                    requestOptions: options,
                    statusCode: 401,
                    data: body,
                  ),
                ),
                true,
              ),
            ),
            ErrorInterceptor(
              onAuthTokenExpired: (options) => expired.add(options.path),
            ),
          ]);

    test('the session-expired callback runs only for a plain 401', () async {
      final expired = <String>[];
      const suspended = {'message': 'x', 'code': 'ACCOUNT_SUSPENDED'};
      await answer(dioAnswering401(suspended, expired));
      expect(expired, isEmpty);

      const plain = {'message': 'Unauthenticated.'};
      await answer(dioAnswering401(plain, expired));
      expect(expired, ['http://127.0.0.1:1/x']);
    });
  });

  group('GlobalDomainErrorListener', () {
    late GlobalDomainErrors notifier;
    late int signOuts;
    late GlobalKey<NavigatorState> navigator;

    setUp(() {
      notifier = GlobalDomainErrors();
      signOuts = 0;
      navigator = GlobalKey<NavigatorState>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('PonnamKarthik/fluttertoast'),
        (call) async => true,
      );
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('PonnamKarthik/fluttertoast'),
        null,
      );
      await notifier.dispose();
    });

    Future<void> pump(WidgetTester tester) => tester.pumpWidget(
          MaterialApp(
            navigatorKey: navigator,
            builder: (context, child) => GlobalDomainErrorListener(
              notifier: notifier,
              onSignOut: () async => signOuts++,
              dialogContext: () => navigator.currentContext,
              child: child!,
            ),
            home: const Scaffold(body: Text('home')),
          ),
        );

    testWidgets('ACCOUNT_SUSPENDED: says why and signs out once',
        (tester) async {
      await pump(tester);
      notifier
        ..report(
          const DomainError(
            kind: DomainErrorKind.accountSuspended,
            message: 'Your account is suspended.',
          ),
        )
        // A burst of parallel 403s is reported once.
        ..report(
          const DomainError(
            kind: DomainErrorKind.accountSuspended,
            message: 'Your account is suspended.',
          ),
        );
      await tester.pump();
      await tester.pump();
      expect(find.text('Your account is suspended.'), findsOneWidget);
      expect(signOuts, 1);
    });

    testWidgets('APP_UPDATE_REQUIRED: one "Update required" prompt',
        (tester) async {
      await pump(tester);
      for (var i = 0; i < 3; i++) {
        notifier
          ..reset()
          ..report(
            const DomainError(
              kind: DomainErrorKind.appUpdateRequired,
              message: DomainError.appUpdateRequiredMessage,
            ),
          );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.text('Update required'), findsOneWidget);
      expect(find.text(DomainError.appUpdateRequiredMessage), findsOneWidget);
      expect(find.text('Update'), findsOneWidget);
      expect(signOuts, 0);

      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(find.text('Update required'), findsNothing);
    });

    testWidgets('local errors (SAFETY_HOLD, USER_BLOCKED) are not global',
        (tester) async {
      await pump(tester);
      expect(
        notifier.report(DomainError.from(_err(423, 'SAFETY_HOLD'))),
        isFalse,
      );
      expect(
        notifier.report(DomainError.from(_err(403, 'USER_BLOCKED'))),
        isFalse,
      );
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(signOuts, 0);
    });
  });
}
