import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/routing/routes.dart';
import 'package:snip_fair/core/presentation/app_config/app_access_policy.dart';
import 'package:snip_fair/core/routing/routes.gr.dart';
import 'package:injectable/injectable.dart' hide Environment;
import 'package:snip_fair/core/network/error_interceptor.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/network/redacting_log_interceptor.dart';
import 'package:snip_fair/core/network/retry_policy.dart';
import 'package:snip_fair/core/network/session_expiry.dart';
import 'package:snip_fair/core/network/token_interceptor.dart';
import 'package:snip_fair/core/utils/environment/environment.dart';

/// Temporary switch for the verbose global Dio request/response logging.
///
/// Kept `false` while the Peach Payments flows are being tested so the console
/// only carries the concise `[PEACH]` payment logs. Flip to `true` to restore
/// the HTTP dumps — always through [RedactingLogInterceptor], so tokens,
/// idempotency keys, cookies and sensitive body fields are never printed.
const bool kEnableVerboseHttpLogging = false;

/// Default timeouts. Connect and receive are short so a dead network fails
/// fast; send is long enough for image uploads.
const kConnectTimeout = Duration(seconds: 15);
const kReceiveTimeout = Duration(seconds: 30);
const kSendTimeout = Duration(seconds: 60);

/// Builds the app's Dio clients.
///
/// One Dio instance is reused per configuration (base URL, auth mode, body
/// type, retry, logging) instead of building one per request. That is safe
/// because nothing is captured per instance: [TokenInterceptor] reads the
/// current token and session on every request, and callers never mutate a
/// shared client.
@LazySingleton()
class HttpService {
  /// Whether clients log every request and response (redacted). Defaults to
  /// [kEnableVerboseHttpLogging]; tests switch it on to check the redaction.
  @visibleForTesting
  static bool verboseLogging = kEnableVerboseHttpLogging;

  final Map<Object, Dio> _clients = {};

  /// One for every client: a 401 is reported once per expired session,
  /// however many requests fail with it.
  late final SessionExpiryHandler _sessionExpiry = SessionExpiryHandler(
    isOnLanding: () => getIt<AppRouter>().current.name == LandingRoute.name,
    showNotice: (message) => Fluttertoast.showToast(msg: message),
    signOut: () => registeredSessionStatus?.markExpired() ?? false,
    leaveToLanding: () => getIt<AppRouter>().replaceAll([const LandingRoute()]),
  );

  Dio client({
    bool requireAuth = true,
    bool optionalAuth = false,
    bool isFormDataRequest = false,
  }) =>
      _cached(
        requireAuth: requireAuth,
        optionalAuth: optionalAuth,
        isFormDataRequest: isFormDataRequest,
        retry: false,
      );

  /// A client that retries GETs on transient failures only (see
  /// [shouldRetryRequest]). Never use it for polling.
  Dio retryingClient({
    bool requireAuth = true,
    bool optionalAuth = false,
  }) =>
      _cached(
        requireAuth: requireAuth,
        optionalAuth: optionalAuth,
        isFormDataRequest: false,
        retry: true,
      );

  Dio _cached({
    required bool requireAuth,
    required bool optionalAuth,
    required bool isFormDataRequest,
    required bool retry,
  }) {
    final baseUrl = Environment().config.apiHost;
    final key = (
      baseUrl,
      requireAuth,
      optionalAuth,
      isFormDataRequest,
      retry,
      verboseLogging,
    );
    return _clients[key] ??= _build(
      baseUrl: baseUrl,
      requireAuth: requireAuth,
      optionalAuth: optionalAuth,
      isFormDataRequest: isFormDataRequest,
      retry: retry,
    );
  }

  Dio _build({
    required String baseUrl,
    required bool requireAuth,
    required bool optionalAuth,
    required bool isFormDataRequest,
    required bool retry,
  }) {
    final dio = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: kConnectTimeout,
        receiveTimeout: kReceiveTimeout,
        sendTimeout: kSendTimeout,
        validateStatus: (status) =>
            status != null && status >= 200 && status < 300,
        headers: {
          'Accept':
              'application/json, application/geo+json, application/gpx+xml, img/png; charset=utf-8',
          if (isFormDataRequest)
            'Content-Type': 'application/x-www-form-urlencoded'
          else
            'Content-type': 'application/json',
        },
      ),
    );
    dio.interceptors
      ..add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final isAppConfigRequest = options.path == '/app-config';
            final accessIsBlocked = getIt.isRegistered<AppAccessPolicy>() &&
                getIt<AppAccessPolicy>().shouldBlockApiRequests;

            if (!isAppConfigRequest && accessIsBlocked) {
              handler.reject(
                DioException(
                  requestOptions: options,
                  type: DioExceptionType.cancel,
                  error: 'App access is blocked by remote configuration.',
                ),
              );
              return;
            }

            handler.next(options);
          },
        ),
      )
      // ..add(CookieManager(getIt<CookieJar>()))
      ..add(
        TokenInterceptor(
          requireAuth: requireAuth,
          optionalAuth: optionalAuth,
        ),
      )
      // APP_UPDATE_REQUIRED / ACCOUNT_SUSPENDED are handled app-wide.
      ..add(DomainErrorInterceptor())
      ..add(
        ErrorInterceptor(onAuthTokenExpired: _sessionExpiry.onUnauthorized),
      )
      ..addAll([
        // Last, so it sees the Authorization header TokenInterceptor adds.
        if (verboseLogging) RedactingLogInterceptor(),
        if (retry) buildGetRetryInterceptor(dio),
      ]);
    return dio;
  }
}
