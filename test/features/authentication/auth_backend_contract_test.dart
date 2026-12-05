import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/models/remote/login_response.dart';
import 'package:snip_fair/core/data/models/remote/simple_response.dart';
import 'package:snip_fair/core/data/models/server_error.dart';
import 'package:snip_fair/core/data/repositories/authentication_repository.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/features/authentication/forgot_password/cubit/forgot_password_cubit.dart';
import 'package:snip_fair/features/authentication/verify_email/cubit/verify_email_cubit.dart';
import 'package:snip_fair/features/authentication/verify_email/email_verification_notice.dart';

class _MockAuthRepository extends Mock implements AuthenticationRepository {}

RemoteException _coded(int status, String code, {String message = ''}) =>
    RemoteException.serverError(
      status,
      ServerError(message: message),
      code: code,
      responseBody: {'code': code, 'message': message},
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    EmailVerificationNotice.clearAll();
    // Toasts are a platform call; answer it locally.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('PonnamKarthik/fluttertoast'),
      (_) async => true,
    );
  });

  group('registration: email_verification_sent', () {
    test('false: account created, the verify screen gets the message', () {
      final response = LoginResponse.fromJson({
        'token': '1|t',
        'email_verification_sent': false,
        'message': "Account created, but we couldn't send the email.",
      });

      EmailVerificationNotice.recordRegistration(' Ada@Example.com ', response);

      expect(response.token, '1|t');
      expect(
        EmailVerificationNotice.forEmail('ada@example.com'),
        "Account created, but we couldn't send the email.",
      );
    });

    test('false without a message: a fallback pointing at Resend code', () {
      EmailVerificationNotice.recordRegistration(
        'ada@example.com',
        LoginResponse.fromJson({'email_verification_sent': false}),
      );

      expect(
        EmailVerificationNotice.forEmail('ada@example.com'),
        EmailVerificationNotice.fallbackMessage,
      );
      expect(EmailVerificationNotice.fallbackMessage, contains('Resend code'));
    });

    test('true (or an older server that omits it): no notice', () {
      EmailVerificationNotice.recordRegistration(
        'a@b.co',
        LoginResponse.fromJson({'email_verification_sent': true}),
      );
      EmailVerificationNotice.recordRegistration(
        'c@d.co',
        LoginResponse.fromJson({'token': 'x'}),
      );

      expect(EmailVerificationNotice.forEmail('a@b.co'), isNull);
      expect(EmailVerificationNotice.forEmail('c@d.co'), isNull);
    });
  });

  group('resend code: 503 MAIL_DELIVERY_FAILED', () {
    test('shows the server message and allows an immediate retry', () async {
      final repo = _MockAuthRepository();
      final cubit = VerifyEmailCubit(repo);
      addTearDown(cubit.close);
      EmailVerificationNotice.recordRegistration(
        'ada@example.com',
        LoginResponse.fromJson({'email_verification_sent': false}),
      );
      when(() => repo.resendVerificationEmail(any())).thenAnswer(
        (_) async => ApiResult.failure(
          error: _coded(
            503,
            'MAIL_DELIVERY_FAILED',
            message: "We couldn't send the email. Try again shortly.",
          ),
        ),
      );

      expect(await cubit.resendVerificationEmail('ada@example.com'), isFalse);
      expect(
        EmailVerificationNotice.forEmail('ada@example.com'),
        isNotNull,
        reason: 'still not sent',
      );

      when(() => repo.resendVerificationEmail(any())).thenAnswer(
        (_) async => ApiResult.success(data: SimpleResponse.fromJson({})),
      );
      expect(await cubit.resendVerificationEmail('ada@example.com'), isTrue);
      expect(EmailVerificationNotice.forEmail('ada@example.com'), isNull);
    });

    test('DomainError: server message, or a clear fallback', () {
      final withMessage = DomainError.from(
        _coded(503, 'MAIL_DELIVERY_FAILED', message: 'Mail is down.'),
      );
      expect(withMessage.kind, DomainErrorKind.mailDeliveryFailed);
      expect(withMessage.message, 'Mail is down.');
      expect(
        DomainError.from(_coded(503, 'MAIL_DELIVERY_FAILED')).message,
        DomainError.mailDeliveryFailedMessage,
      );
    });
  });

  test('503 GOOGLE_SIGN_IN_UNAVAILABLE: use email instead', () {
    final error = DomainError.from(_coded(503, 'GOOGLE_SIGN_IN_UNAVAILABLE'));

    expect(error.kind, DomainErrorKind.googleSignInUnavailable);
    expect(error.message, contains("isn't available right now"));
    expect(error.message, contains('email'));
  });

  group('forgot password: always 204', () {
    test('the success message never implies the account exists', () async {
      final repo = _MockAuthRepository();
      when(() => repo.forgotPassowrd(any())).thenAnswer(
        (_) async => ApiResult.success(data: SimpleResponse.fromJson({})),
      );
      final cubit = ForgotPasswordCubit(repo)
        ..onEmailChanged('nobody@example.com');
      addTearDown(cubit.close);

      await cubit.forgotPassword();

      expect(cubit.state.result.hasSuccess, isTrue);
      expect(ForgotPasswordCubit.sentMessage, startsWith('If an account'));
      expect(
        ForgotPasswordCubit.sentMessage,
        isNot(contains('has been sent to you')),
      );
    });
  });
}
