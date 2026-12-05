import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/network/http_service.dart';
import 'package:snip_fair/core/network/retry_policy.dart';
import 'package:snip_fair/core/utils/environment/base_config.dart';
import 'package:snip_fair/core/utils/environment/environment.dart';
import 'package:snip_fair/core/utils/preferences/access_token_store.dart';
import 'package:snip_fair/core/utils/preferences/app_preferences.dart';
import 'package:snip_fair/core/utils/preferences/config/shared_pref_key.dart';

import '../features/earnings/withdrawal_test_support.dart';

/// Boundary 8 on the app's REAL retrying client (HttpService
/// .retryingClient(): token, domain-error and error interceptors + the
/// retry interceptor with its production delays). The policy function and
/// the interceptor in isolation are covered by
/// test/core/network/retry_policy_test.dart.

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

/// Counts requests per method; answers [status] or a connection error.
class _CountingAdapter implements HttpClientAdapter {
  _CountingAdapter({this.status});

  final int? status;
  final calls = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add(options.method);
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

  @override
  void close({bool force = false}) {}
}

void main() {
  setUp(() async {
    Environment().config = _TestConfig();
    final prefs = await stylistPrefs(
      values: {SharedPrefKey.accessToken: '1|test-token'},
    );
    getIt
      ..allowReassignment = true
      ..registerSingleton<LocalKeyStorage>(
        LocalKeyStorage(
          prefs,
          // The token lives in secure storage now, not in prefs.
          tokenStore: AccessTokenStore.inMemory('1|test-token'),
        ),
      );
  });

  tearDown(getIt.reset);

  test('production policy: at most 2 retries', () {
    expect(kGetRetryDelays, hasLength(2));
  });

  Future<Response<dynamic>> send(Dio dio, String method) =>
      dio.request<dynamic>(
        '/customer/appointment/42/meetup/confirm',
        data: method == 'GET' ? null : {'x': 1},
        options: Options(method: method),
      );

  for (final method in ['POST', 'PATCH', 'PUT', 'DELETE']) {
    for (final status in [null, 502, 503, 504]) {
      test('$method on ${status ?? 'connection error'}: sent exactly once',
          () async {
        final adapter = _CountingAdapter(status: status);
        final dio = HttpService().retryingClient()..httpClientAdapter = adapter;
        await expectLater(send(dio, method), throwsA(isA<DioException>()));
        expect(adapter.calls, [method]);
      });
    }
  }

  test(
    'GET on a connection error: 1 + 2 retries, then gives up',
    () async {
      final adapter = _CountingAdapter();
      final dio = HttpService().retryingClient()..httpClientAdapter = adapter;
      await expectLater(send(dio, 'GET'), throwsA(isA<DioException>()));
      expect(adapter.calls, ['GET', 'GET', 'GET']);
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  test('every retrying-client call in the data layer is a GET', () {
    final verb = RegExp(
      r'(\bclient|retryingClient\([^)]*\))\s*\.(get|post|put|patch|delete|'
      r'request|fetch|download)\b',
    );
    final hits = <String>[];
    var checked = 0;
    for (final path in [
      'lib/core/data/datasources/remote/snip_fair_backend_remote_source.dart',
      'lib/features/safety/data/safety_repository.dart',
    ]) {
      // One method per @override block.
      for (final block in File(path).readAsStringSync().split('@override')) {
        if (!block.contains('_clientWithRetry(') &&
            !block.contains('.retryingClient(')) {
          continue;
        }
        for (final use in verb.allMatches(block)) {
          checked++;
          if (use.group(2) != 'get') hits.add('$path: ${use.group(0)}');
        }
      }
    }
    expect(checked, greaterThan(20), reason: 'retrying calls were found');
    expect(hits, isEmpty, reason: hits.join('\n'));
  });
}
