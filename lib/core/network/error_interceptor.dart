import 'dart:async';
import 'package:dio/dio.dart';
import 'package:snip_fair/core/errors/domain_error.dart';

/// Callback invoked when auth token is expired (HTTP 401).
/// Optionally receives the failed request's [RequestOptions].
typedef OnAuthTokenExpired = FutureOr<void> Function(
  RequestOptions failedRequest,
);

/// Dio interceptor that detects 401 responses and invokes [onAuthTokenExpired].
class ErrorInterceptor extends Interceptor {
  ErrorInterceptor({this.onAuthTokenExpired});
  final OnAuthTokenExpired? onAuthTokenExpired;

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final statusCode = err.response?.statusCode;
    // A suspended account (401 at token level) is signed out with its own
    // message by GlobalDomainErrors, not treated as an expired session.
    if (statusCode == 401 &&
        onAuthTokenExpired != null &&
        !isAccountSuspendedResponse(err.response)) {
      // Call the callback but don't block the error propagation.
      try {
        final result = onAuthTokenExpired!(err.requestOptions);
        if (result is Future) {
          result.catchError((_) {});
        }
      } catch (_) {
        // Swallow callback errors to avoid interfering with normal error flow.
      }
    }

    // Continue the error chain.
    handler.next(err);
  }
}
