import 'package:snip_fair/core/errors/exception/remote_exception.dart';

/// How a safety request failed, as far as the UI needs to know.
enum SafetyFailureKind {
  /// No answer from the server (offline, timeout, connection error).
  offline,

  /// 429 — too fast; back off.
  rateLimited,

  /// 409 `LOCATION_NOT_ACTIVE` — sharing is off or the appointment ended.
  locationNotActive,

  /// 403 `USER_BLOCKED`.
  blocked,
  notFound,
  forbidden,
  conflict,
  validation,
  server,
  other,
}

SafetyFailureKind classifySafetyFailure(Object? error) {
  if (error is! RemoteException) return SafetyFailureKind.other;
  final status = error.statusCode;
  final code = error.code?.toUpperCase();
  if (status == null) {
    switch (error.kind) {
      case RemoteExceptionKind.noInternet:
      case RemoteExceptionKind.timeout:
      case RemoteExceptionKind.network:
      case RemoteExceptionKind.unexpected:
      case RemoteExceptionKind.cancellation:
        return SafetyFailureKind.offline;
      case RemoteExceptionKind.http:
      case RemoteExceptionKind.server:
        return SafetyFailureKind.other;
    }
  }
  if (code == 'USER_BLOCKED') return SafetyFailureKind.blocked;
  if (code == 'LOCATION_NOT_ACTIVE') return SafetyFailureKind.locationNotActive;
  if (status == 429) return SafetyFailureKind.rateLimited;
  if (status == 404) return SafetyFailureKind.notFound;
  if (status == 403) return SafetyFailureKind.forbidden;
  if (status == 409) return SafetyFailureKind.conflict;
  if (status == 422) return SafetyFailureKind.validation;
  if (status >= 500) return SafetyFailureKind.server;
  return SafetyFailureKind.other;
}

/// True for 403 `USER_BLOCKED` (booking, chat start/send).
bool isUserBlockedError(Object? error) =>
    classifySafetyFailure(error) == SafetyFailureKind.blocked;
