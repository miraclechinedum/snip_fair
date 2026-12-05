import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/core/network/http_service.dart';
import 'package:snip_fair/core/network/retry_policy.dart';
import 'package:snip_fair/core/utils/environment/base_config.dart';
import 'package:snip_fair/core/utils/environment/environment.dart';

DioException _error(String method, DioExceptionType type, {int? status}) {
  final options = RequestOptions(path: '/x', method: method);
  return DioException(
    requestOptions: options,
    type: type,
    response: status == null
        ? null
        : Response<dynamic>(requestOptions: options, statusCode: status),
  );
}

/// Fails the first [failures] requests with [status] (or a connection error
/// when null), then answers 200. Never a real host.
class _FlakyAdapter implements HttpClientAdapter {
  _FlakyAdapter(this.failures, {this.status});

  final int failures;
  final int? status;
  int calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    if (calls <= failures) {
      if (status == null) {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'offline',
        );
      }
      return ResponseBody.fromString(
        '{}',
        status!,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    return ResponseBody.fromString(
      '{}',
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _TestConfig implements BaseConfig {
  @override
  String get apiHost => 'http://127.0.0.1:9/api';
  @override
  bool get reportErrors => false;
  @override
  bool get trackEvents => false;
  @override
  bool get useHttpsScheme => false;
}

void main() {
  group('shouldRetryRequest', () {
    test('retries a GET on connection errors and timeouts', () {
      for (final type in [
        DioExceptionType.connectionError,
        DioExceptionType.connectionTimeout,
        DioExceptionType.receiveTimeout,
        DioExceptionType.sendTimeout,
      ]) {
        expect(
          shouldRetryRequest(_error('GET', type)),
          isTrue,
          reason: '$type',
        );
      }
    });

    test('retries a GET on 502 / 503 / 504 only', () {
      for (final status in [502, 503, 504]) {
        expect(
          shouldRetryRequest(
            _error('GET', DioExceptionType.badResponse, status: status),
          ),
          isTrue,
        );
      }
      for (final status in [500, 400, 401, 403, 404, 409, 422, 429]) {
        expect(
          shouldRetryRequest(
            _error('GET', DioExceptionType.badResponse, status: status),
          ),
          isFalse,
          reason: '$status',
        );
      }
    });

    test('never retries a non-GET', () {
      for (final method in ['POST', 'PUT', 'PATCH', 'DELETE']) {
        expect(
          shouldRetryRequest(_error(method, DioExceptionType.connectionError)),
          isFalse,
        );
        expect(
          shouldRetryRequest(
            _error(method, DioExceptionType.badResponse, status: 503),
          ),
          isFalse,
        );
      }
    });

    test('never retries a cancelled request', () {
      expect(
        shouldRetryRequest(_error('GET', DioExceptionType.cancel)),
        isFalse,
      );
    });
  });

  group('buildGetRetryInterceptor', () {
    Dio dio(_FlakyAdapter adapter) {
      final client = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:9'))
        ..httpClientAdapter = adapter;
      client.interceptors.add(
        buildGetRetryInterceptor(
          client,
          delays: const [Duration.zero, Duration.zero],
        ),
      );
      return client;
    }

    test('a GET hitting 503 is retried and then succeeds', () async {
      final adapter = _FlakyAdapter(2, status: 503);
      final response = await dio(adapter).get<dynamic>('/x');

      expect(response.statusCode, 200);
      expect(adapter.calls, 3);
    });

    test('a GET gives up after two retries', () async {
      final adapter = _FlakyAdapter(5);
      await expectLater(
        dio(adapter).get<dynamic>('/x'),
        throwsA(isA<DioException>()),
      );
      expect(adapter.calls, 3);
    });

    test('a GET hitting 500 is not retried', () async {
      final adapter = _FlakyAdapter(1, status: 500);
      await expectLater(
        dio(adapter).get<dynamic>('/x'),
        throwsA(isA<DioException>()),
      );
      expect(adapter.calls, 1);
    });

    test('a POST is never retried', () async {
      final adapter = _FlakyAdapter(1, status: 503);
      await expectLater(
        dio(adapter).post<dynamic>('/x'),
        throwsA(isA<DioException>()),
      );
      expect(adapter.calls, 1);
    });
  });

  group('HttpService', () {
    setUp(() => Environment().config = _TestConfig());

    test('uses short timeouts (15 s connect, 30 s receive, 60 s send)', () {
      final options = HttpService().client().options;
      expect(options.connectTimeout, const Duration(seconds: 15));
      expect(options.receiveTimeout, const Duration(seconds: 30));
      expect(options.sendTimeout, const Duration(seconds: 60));
    });

    test('reuses one Dio per configuration', () {
      final http = HttpService();
      expect(identical(http.client(), http.client()), isTrue);
      expect(
        identical(http.client(), http.client(requireAuth: false)),
        isFalse,
      );
      expect(identical(http.client(), http.retryingClient()), isFalse);
    });

    test('only the retrying client carries a retry interceptor', () {
      final http = HttpService();
      bool hasRetry(Dio dio) => dio.interceptors
          .any((i) => i.runtimeType.toString() == 'RetryInterceptor');
      expect(hasRetry(http.client()), isFalse);
      expect(hasRetry(http.retryingClient()), isTrue);
    });
  });
}
