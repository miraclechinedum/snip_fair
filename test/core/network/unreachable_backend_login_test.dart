import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/datasources/remote/snip_fair_backend_remote_source.dart';
import 'package:snip_fair/core/data/models/remote/mapper/error_response_mapper.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/domain/params/login_params.dart';
import 'package:snip_fair/core/errors/error_handler/remote/remote_error_handler.dart';
import 'package:snip_fair/core/errors/error_handler/remote/remote_error_listener.dart';
import 'package:snip_fair/core/errors/exception/mapper/http_request_exception_mapper.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/network/http_service.dart';
import 'package:snip_fair/core/utils/environment/environment.dart';
import 'package:snip_fair/core/utils/environment/environment_configs.dart';
import 'package:snip_fair/core/utils/preferences/app_preferences.dart';

/// Regression: signing in while the development backend is not running (port
/// closed) showed "Error!! / An unexpected error occurred", which hid the
/// actual problem. A refused connection is now reported as an unreachable
/// server. Server answers (422, 429, 5xx) keep their own messages.

class _MockLocalKeyStorage extends Mock implements LocalKeyStorage {}

class _FakeContext extends Fake implements BuildContext {}

/// Records the message the app's error dialog would show.
class _RecordingListener implements RemoteErrorListener {
  String? shown;

  void _record(String message) => shown = message;

  @override
  void onNoInterNetConnectionError(BuildContext context, String message) => _record(message);
  @override
  void onNetworkError(BuildContext context, String message) => _record(message);
  @override
  void onHttpError(BuildContext context, String message) => _record(message);
  @override
  void onServerInternalError(BuildContext context, String message) => _record(message);
  @override
  void onServerError(BuildContext context, RemoteException exception) {
    final message = exception.errorResponse?.message.trim() ?? '';
    _record(message.isNotEmpty ? message : 'An unexpected error occurred');
  }

  @override
  void onTimeoutError(BuildContext context, String message) => _record(message);
  @override
  void onSessionExpiredError(BuildContext context, String message) => _record(message);
  @override
  void onUnexpectedError(BuildContext context, String message) => _record(message);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

String? dialogMessageFor(RemoteException error) {
  final listener = _RecordingListener();
  RemoteErrorHandler().proceed(_FakeContext(), error, listener);
  return listener.shown;
}

/// A local port with nothing listening on it: connecting is refused.
Future<int> closedLocalPort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

RemoteException mapped(DioException e) =>
    HttpRequestExceptionMapper(ErrorResponseMapper()).map(e);

DioException badResponse(int status, Object? body) {
  final options = RequestOptions(path: '/login', method: 'POST');
  return DioException.badResponse(
    statusCode: status,
    requestOptions: options,
    response: Response(requestOptions: options, statusCode: status, data: body),
  );
}

void main() {
  group('login while the backend is not running', () {
    setUp(() async {
      final storage = _MockLocalKeyStorage();
      when(() => storage.accessToken).thenReturn(null);
      Environment().config = DevConfig('http://127.0.0.1:${await closedLocalPort()}/api');
      getIt
        ..allowReassignment = true
        ..registerSingleton<LocalKeyStorage>(storage)
        ..registerSingleton<HttpRequestExceptionMapper>(
          HttpRequestExceptionMapper(ErrorResponseMapper()),
        )
        ..registerSingleton<HttpService>(HttpService());
    });

    tearDown(getIt.reset);

    test('the real login request fails as unreachable, not as an unexpected error', () async {
      final result = await SnipFairBackendRemoteSource().login(
        LoginParams(email: 'someone@example.test', password: 'not-a-real-password', deviceName: 'test'),
      );

      final error = result.when(
        success: (_) => fail('a closed port cannot sign in'),
        failure: (error) => error,
      );
      expect(error, isA<RemoteException>());
      expect(error.kind, RemoteExceptionKind.noInternet);
      expect(error.statusCode, isNull);

      final message = dialogMessageFor(error);
      expect(message, isNot('An unexpected error occurred'));
      expect(message, kUnreachableServerMessage);
    });
  });

  group('Dio failures map to what the user is told', () {
    final options = RequestOptions(path: '/login', method: 'POST');

    test('a socket failure reported as unknown is also unreachable', () {
      final error = mapped(
        DioException(
          requestOptions: options,
          error: const SocketException('Connection refused'),
        ),
      );
      expect(error.kind, RemoteExceptionKind.noInternet);
    });

    test('an unrecognised failure is still unexpected', () {
      expect(
        mapped(DioException(requestOptions: options, error: StateError('x'))).kind,
        RemoteExceptionKind.unexpected,
      );
      expect(
        mapped(DioException.badCertificate(requestOptions: options)).kind,
        RemoteExceptionKind.unexpected,
      );
    });

    test('wrong credentials still show the server message', () {
      final error = mapped(
        badResponse(422, {
          'message': 'The provided credentials are incorrect.',
          'errors': {
            'email': ['The provided credentials are incorrect.'],
          },
        }),
      );
      expect(error.statusCode, 422);
      expect(dialogMessageFor(error), 'The provided credentials are incorrect.');
    });

    test('rate limiting still shows the server message', () {
      final error = mapped(badResponse(429, {'message': 'Too Many Attempts.'}));
      expect(dialogMessageFor(error), 'Too Many Attempts.');
    });

    test('a deactivated account is still refused with its message', () {
      const text = 'This account has been deactivated. Please contact Snipfair support.';
      final error = mapped(
        badResponse(422, {
          'message': text,
          'errors': {
            'email': [text],
          },
        }),
      );
      expect(dialogMessageFor(error), text);
    });

    test('a server error is still reported as a server error', () {
      final error = mapped(badResponse(500, {'message': 'Server Error'}));
      expect(error.statusCode, 500);
      expect(dialogMessageFor(error), 'Server Error');
    });
  });
}
