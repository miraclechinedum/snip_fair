import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/core/data/datasources/remote/snip_fair_backend_remote_source.dart';
import 'package:snip_fair/core/data/models/remote/mapper/error_response_mapper.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/errors/exception/mapper/http_request_exception_mapper.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/network/http_service.dart';
import 'package:snip_fair/core/domain/entities/identity_verification/identity_verification.dart';

/// Never a real host: every request is answered by [_FakeHttpService].
const _kBaseUrl = 'http://127.0.0.1:8002/api';

typedef _Reply = void Function(RequestOptions, RequestInterceptorHandler);

class _FakeHttpService implements HttpService {
  _FakeHttpService(this.reply);

  final _Reply reply;
  final requests = <RequestOptions>[];

  @override
  Dio retryingClient({bool requireAuth = true, bool optionalAuth = false}) =>
      client(requireAuth: requireAuth, optionalAuth: optionalAuth);

  @override
  Dio client({
    bool requireAuth = true,
    bool optionalAuth = false,
    bool isFormDataRequest = false,
  }) =>
      Dio(BaseOptions(baseUrl: _kBaseUrl))
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              requests.add(options);
              reply(options, handler);
            },
          ),
        );
}

_Reply _ok(int status, Map<String, dynamic> body) =>
    (options, handler) => handler.resolve(
          Response<Map<String, dynamic>>(
            requestOptions: options,
            statusCode: status,
            data: body,
          ),
        );

_Reply _fail(int status, Map<String, dynamic> body) =>
    (options, handler) => handler.reject(
          DioException(
            requestOptions: options,
            type: DioExceptionType.badResponse,
            response: Response<Map<String, dynamic>>(
              requestOptions: options,
              statusCode: status,
              data: body,
            ),
          ),
        );

void main() {
  late _FakeHttpService http;
  late SnipFairBackendRemoteSource remote;

  void useTransport(_Reply reply) {
    http = _FakeHttpService(reply);
    getIt
      ..allowReassignment = true
      ..registerSingleton<HttpService>(http);
  }

  setUp(() {
    getIt
      ..allowReassignment = true
      ..registerSingleton<HttpRequestExceptionMapper>(
        HttpRequestExceptionMapper(ErrorResponseMapper()),
      );
    remote = SnipFairBackendRemoteSource();
  });

  tearDown(getIt.reset);

  T successOf<T>(ApiResult<T> result) => result.when(
        success: (data) => data,
        failure: (error) => fail('unexpected failure: $error'),
      );

  RemoteException failureOf<T>(ApiResult<T> result) => result.when(
        success: (data) => fail('expected a failure, got $data'),
        failure: (error) => error,
      );

  final appointment = {
    'data': {
      'id': 42,
      'status': 'in_progress',
      'lifecycle': {
        'version': 2,
        'available_actions': ['request_completion'],
      },
    },
  };

  group('lifecycle v2 endpoints', () {
    test('customer meet-up code', () async {
      useTransport(
        _ok(201, {
          'data': {'code': '012345', 'expires_at': '2026-11-28T12:50:00Z'},
        }),
      );
      final code = successOf(await remote.issueMeetupCode('42'));
      final request = http.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '/customer/appointment/42/meetup-code');
      expect(request.data, isNull);
      expect(code.code, '012345');
    });

    test('customer meet-up confirm / completion confirm', () async {
      useTransport(_ok(200, appointment));
      final met = successOf(await remote.confirmMeetup('42'));
      expect(met?.lifecycle?.version, 2);
      successOf(await remote.confirmCompletion('42'));
      expect(http.requests.map((r) => '${r.method} ${r.path}'), [
        'POST /customer/appointment/42/meetup/confirm',
        'POST /customer/appointment/42/completion/confirm',
      ]);
    });

    test('customer report issue', () async {
      useTransport(
        _ok(201, {
          'data': {'dispute_id': 5},
        }),
      );
      final result = successOf(
        await remote.reportCompletionIssue(
          '42',
          type: 'service_issue',
          description: 'Not finished',
        ),
      );
      final request = http.requests.single;
      expect(request.path, '/customer/appointment/42/completion/report-issue');
      expect(request.data, {
        'type': 'service_issue',
        'description': 'Not finished',
      });
      expect(result.disputeId, '5');
    });

    test('customer reschedule: PATCH with new_date and new_time', () async {
      useTransport(_ok(204, {}));
      successOf(
        await remote.requestReschedule(
          '42',
          newDate: '2026-12-02',
          newTime: '3:00 PM',
        ),
      );
      final request = http.requests.single;
      expect(request.method, 'PATCH');
      expect(request.path, '/customer/appointment/42');
      expect(request.data, {
        'verdict': 'reschedule',
        'new_date': '2026-12-02',
        'new_time': '3:00 PM',
      });
    });

    test('stylist verify / request completion / respond', () async {
      useTransport(_ok(200, appointment));
      final verified =
          successOf(await remote.verifyMeetupCode('42', code: '012345'));
      expect(verified?.lifecycle?.can('request_completion'), isTrue);
      successOf(await remote.requestCompletion('42'));
      successOf(await remote.respondReschedule('42', accept: true));
      successOf(await remote.respondReschedule('42', accept: false));
      expect(
        http.requests.map((r) => '${r.method} ${r.path} ${r.data}'),
        [
          'POST /stylist/appointment/42/meetup/verify {code: 012345}',
          'POST /stylist/appointment/42/completion/request null',
          'POST /stylist/appointment/42/reschedule/respond {decision: accept}',
          'POST /stylist/appointment/42/reschedule/respond {decision: decline}',
        ],
      );
    });

    test('refusals keep code and structured fields', () async {
      useTransport(
        _fail(423, {
          'message': 'Locked',
          'code': 'MEETUP_LOCKED',
          'locked_until': '2026-11-28T13:00:00Z',
        }),
      );
      final error =
          failureOf(await remote.verifyMeetupCode('42', code: '000000'));
      expect(error.statusCode, 423);
      expect(error.code, 'MEETUP_LOCKED');
      expect(error.responseBody?['locked_until'], '2026-11-28T13:00:00Z');
    });
  });

  group('identity verification endpoints', () {
    test('GET status', () async {
      useTransport(
        _ok(200, {
          'data': {
            'status': 'unverified',
            'provider_available': false,
            'can_start': true,
            'consent_version': '2026-11-v1',
          },
        }),
      );
      final status = successOf(await remote.getIdentityVerification());
      expect(http.requests.single.path, '/user/identity-verification');
      expect(status.status, IdentityStatus.unverified);
      expect(status.providerAvailable, isFalse);
    });

    test('POST session with explicit consent and version', () async {
      useTransport(
        _ok(201, {
          'data': {
            'reference': 'IDV-1',
            'provider': 'sandbox',
            'redirect_url': 'https://verify.example.com/s/1',
            'sdk_token': null,
            'status': 'pending',
            'reused': false,
          },
        }),
      );
      final session = successOf(
        await remote.startIdentityVerification(consentVersion: '2026-11-v1'),
      );
      final request = http.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '/user/identity-verification/sessions');
      expect(request.data, {'consent': true, 'consent_version': '2026-11-v1'});
      expect(session.redirectUri?.host, 'verify.example.com');
    });

    test('503 IDENTITY_PROVIDER_UNAVAILABLE is a failure', () async {
      useTransport(
        _fail(503, {
          'message': 'Unavailable',
          'code': 'IDENTITY_PROVIDER_UNAVAILABLE',
        }),
      );
      final error = failureOf(
        await remote.startIdentityVerification(consentVersion: 'v'),
      );
      expect(error.code, 'IDENTITY_PROVIDER_UNAVAILABLE');
    });
  });
}
