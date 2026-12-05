import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/core/network/http_service.dart';
import 'package:snip_fair/core/services/web_session_service.dart';

/// Answers `POST /user/web-session-code` locally — never a real host.
class _FakeHttpService implements HttpService {
  _FakeHttpService(this.status, {this.body});

  final int status;
  final Map<String, dynamic>? body;
  final requests = <RequestOptions>[];

  @override
  Dio client({
    bool requireAuth = true,
    bool optionalAuth = false,
    bool isFormDataRequest = false,
  }) =>
      Dio(BaseOptions(baseUrl: 'http://127.0.0.1:9/api'))
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              requests.add(options);
              final response = Response<dynamic>(
                requestOptions: options,
                statusCode: status,
                data: body,
              );
              if (status >= 200 && status < 300) {
                handler.resolve(response);
              } else {
                handler.reject(
                  DioException(
                    requestOptions: options,
                    type: DioExceptionType.badResponse,
                    response: response,
                  ),
                );
              }
            },
          ),
        );

  @override
  Dio retryingClient({bool requireAuth = true, bool optionalAuth = false}) =>
      client(requireAuth: requireAuth, optionalAuth: optionalAuth);
}

const _token = 'api-token-not-real';
final _base = Uri.parse('https://snipfair.com');

void main() {
  group('webBaseUri', () {
    test('drops the /api segment instead of string-replacing "api"', () {
      expect(
        webBaseUri('https://snipfair.com/api').toString(),
        'https://snipfair.com',
      );
      expect(
        webBaseUri('https://api-staging.example.com/api').toString(),
        'https://api-staging.example.com',
      );
      expect(
        webBaseUri('http://10.0.2.2:8000/api').toString(),
        'http://10.0.2.2:8000',
      );
    });

    test('builds page URLs on the base', () {
      expect(
        buildWebPageUrl(_base, 'disputes', query: {'session_code': 'abc'})
            .toString(),
        'https://snipfair.com/disputes?session_code=abc',
      );
    });
  });

  group('authenticatedUrl', () {
    test('uses a one-time session_code — never the token in the URL', () async {
      final http = _FakeHttpService(
        200,
        body: {
          'data': {'code': 'one-time-code', 'expires_at': '2026-11-27T10:00Z'},
        },
      );
      final service = WebSessionService.withOverrides(
        http,
        webBase: _base,
        readToken: () => _token,
      );

      final url = await service.authenticatedUrl('disputes');

      expect(
        url.toString(),
        'https://snipfair.com/disputes?session_code=one-time-code',
      );
      expect(url!.queryParameters.containsKey('auth_token'), isFalse);
      expect(url.toString(), isNot(contains(_token)));
      expect(http.requests.single.method, 'POST');
      expect(http.requests.single.path, kWebSessionCodePath);
    });

    // Was: a 404 fell back to the legacy `?auth_token=` URL. The token must
    // never be put in a URL, so a missing endpoint now opens nothing (the
    // caller shows an error with Retry).
    test('a missing endpoint (404) never falls back to the token', () async {
      final http = _FakeHttpService(404);
      final service = WebSessionService.withOverrides(
        http,
        webBase: _base,
        readToken: () => _token,
      );

      final url = await service.authenticatedUrl('support');

      expect(url, isNull);
      expect(http.requests, hasLength(1));
    });

    test('an empty session_code opens nothing', () async {
      final service = WebSessionService.withOverrides(
        _FakeHttpService(200, body: {'data': <String, dynamic>{}}),
        webBase: _base,
        readToken: () => _token,
      );

      expect(await service.authenticatedUrl('support'), isNull);
    });

    test('no code in lib puts the token in a URL (auth_token)', () {
      // Guards against the legacy fallback coming back.
      final offenders = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .where((f) => f.readAsStringSync().contains("'auth_token'"))
          .map((f) => f.path)
          .toList();
      expect(offenders, isEmpty);
    });

    for (final status in [401, 429, 500, 503]) {
      test('gives up (no token in a URL) on $status', () async {
        final service = WebSessionService.withOverrides(
          _FakeHttpService(status),
          webBase: _base,
          readToken: () => _token,
        );

        expect(await service.authenticatedUrl('support'), isNull);
      });
    }

    test('signed out: nothing to open', () async {
      final http = _FakeHttpService(
        200,
        body: {
          'data': {'code': 'x'},
        },
      );
      final service = WebSessionService.withOverrides(
        http,
        webBase: _base,
        readToken: () => null,
      );

      expect(await service.authenticatedUrl('support'), isNull);
      expect(http.requests, isEmpty);
    });
  });

  group('web view navigation allow-list', () {
    test('allows only the Snipfair web host(s)', () {
      expect(
        isAllowedWebViewNavigation('https://snipfair.com/disputes/3', _base),
        isTrue,
      );
      expect(
        isAllowedWebViewNavigation('https://www.snipfair.com/support', _base),
        isTrue,
      );
      expect(isAllowedWebViewNavigation('about:blank', _base), isTrue);
      expect(
        isAllowedWebViewNavigation(
          'https://evil.example/snipfair.com',
          _base,
        ),
        isFalse,
      );
      expect(
        isAllowedWebViewNavigation(
          'https://snipfair.com.evil.example/',
          _base,
        ),
        isFalse,
      );
      expect(
        isAllowedWebViewNavigation('http://snipfair.com/', _base),
        isFalse,
      );
      expect(isAllowedWebViewNavigation('javascript:alert(1)', _base), isFalse);
      expect(isAllowedWebViewNavigation('file:///etc/passwd', _base), isFalse);
    });
  });
}
