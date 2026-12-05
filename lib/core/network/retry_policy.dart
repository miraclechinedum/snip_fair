import 'dart:math';

import 'package:dio/dio.dart';
import 'package:dio_smart_retry/dio_smart_retry.dart';

/// Retry policy for idempotent reads.
///
/// A request is retried at most [kGetRetryDelays].length times, only when it
/// is a GET and only for failures that are likely transient: no connection,
/// a timeout, or a gateway/availability error (502/503/504). A 500 or any
/// 4xx is a real answer and is never retried; non-GET requests (which may
/// have side effects) are never retried. Polling calls use a client without
/// this interceptor — the next tick is their retry.
const kGetRetryDelays = [Duration(seconds: 1), Duration(seconds: 3)];

/// Status codes worth retrying a GET for.
const kRetryableStatusCodes = {502, 503, 504};

bool shouldRetryRequest(DioException error) {
  if (error.requestOptions.method.toUpperCase() != 'GET') return false;
  switch (error.type) {
    case DioExceptionType.connectionError:
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.sendTimeout:
      return true;
    case DioExceptionType.badResponse:
      return kRetryableStatusCodes.contains(error.response?.statusCode);
    case DioExceptionType.cancel:
    case DioExceptionType.badCertificate:
    case DioExceptionType.unknown:
      return false;
  }
}

/// The retry interceptor for [dio] following [shouldRetryRequest]. Never
/// logs (the default logger printed every retry).
RetryInterceptor buildGetRetryInterceptor(
  Dio dio, {
  List<Duration> delays = kGetRetryDelays,
  Random? random,
}) =>
    RetryInterceptor(
      dio: dio,
      retries: delays.length,
      retryDelays: jitteredDelays(delays, random ?? Random()),
      retryEvaluator: (error, _) => shouldRetryRequest(error),
    );

/// [delays] each stretched by a random 0-50 %, so devices that failed
/// together (an outage) do not all retry at the same instant. Bounded: never
/// more than 1.5x the base delay, never more retries.
List<Duration> jitteredDelays(List<Duration> delays, Random random) => [
      for (final d in delays)
        d + Duration(milliseconds: (d.inMilliseconds * 0.5 * random.nextDouble()).round()),
    ];
