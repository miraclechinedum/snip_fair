import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';

/// The domain refusal codes the backend sends as
/// `{"message": "...", "code": "SNAKE_CASE_CODE", ...extra}`
/// (SAFETY_ARCHITECTURE.md §3, §4). Mapped by `code`, never by HTTP status
/// alone: the same code can arrive with different statuses (e.g.
/// `ACCOUNT_SUSPENDED` is 403 from middleware or 401 at token level).
enum DomainErrorKind {
  appUpdateRequired,
  accountSuspended,
  stylistNotBookable,
  stylistNotEligible,
  userBlocked,
  safetyHold,
  appointmentStarted,
  rescheduleWindowClosed,
  meetupCodeInvalid,
  meetupCodeExpired,
  meetupLocked,
  legacyCodeLocked,
  identityProviderUnavailable,
  identityAlreadyVerified,
  identityVerificationInProgress,
  identityVerificationRequired,
  faceVerificationUnavailable,
  faceAlreadyVerified,

  /// `FACE_VERIFICATION_REQUIRED`: booking (customers) or accepting a booking
  /// or a new time (stylists) needs a passed face check.
  faceVerificationRequired,
  googleTokenInvalid,
  googleEmailNotVerified,
  googleSignInUnavailable,

  /// `SLOT_UNAVAILABLE` (422, `reason`: `in_past` / `outside_schedule` /
  /// `conflict`): the chosen time can't be booked (or accepted). The
  /// customer picks another time; a stylist sees the booking refreshed.
  slotUnavailable,

  /// `MAIL_DELIVERY_FAILED` (503): the email (code, link) could not be sent
  /// right now. The server's message is shown; the user may retry.
  mailDeliveryFailed,

  /// A 409 without a known code: the appointment moved on (e.g. the other
  /// party acted first). Refresh and show the latest state.
  wrongState,

  /// Anything else: the server's own message (or a fallback) is shown.
  other,
}

const _kindsByCode = {
  'APP_UPDATE_REQUIRED': DomainErrorKind.appUpdateRequired,
  'ACCOUNT_SUSPENDED': DomainErrorKind.accountSuspended,
  'STYLIST_NOT_BOOKABLE': DomainErrorKind.stylistNotBookable,
  'STYLIST_NOT_ELIGIBLE': DomainErrorKind.stylistNotEligible,
  'USER_BLOCKED': DomainErrorKind.userBlocked,
  'SAFETY_HOLD': DomainErrorKind.safetyHold,
  'APPOINTMENT_STARTED': DomainErrorKind.appointmentStarted,
  'RESCHEDULE_WINDOW_CLOSED': DomainErrorKind.rescheduleWindowClosed,
  'MEETUP_CODE_INVALID': DomainErrorKind.meetupCodeInvalid,
  'MEETUP_CODE_EXPIRED': DomainErrorKind.meetupCodeExpired,
  'MEETUP_LOCKED': DomainErrorKind.meetupLocked,
  'LEGACY_CODE_LOCKED': DomainErrorKind.legacyCodeLocked,
  'IDENTITY_PROVIDER_UNAVAILABLE': DomainErrorKind.identityProviderUnavailable,
  'IDENTITY_ALREADY_VERIFIED': DomainErrorKind.identityAlreadyVerified,
  'IDENTITY_VERIFICATION_IN_PROGRESS':
      DomainErrorKind.identityVerificationInProgress,
  'IDENTITY_VERIFICATION_REQUIRED':
      DomainErrorKind.identityVerificationRequired,
  'FACE_VERIFICATION_UNAVAILABLE': DomainErrorKind.faceVerificationUnavailable,
  'FACE_ALREADY_VERIFIED': DomainErrorKind.faceAlreadyVerified,
  'FACE_VERIFICATION_REQUIRED': DomainErrorKind.faceVerificationRequired,
  'GOOGLE_TOKEN_INVALID': DomainErrorKind.googleTokenInvalid,
  'GOOGLE_EMAIL_NOT_VERIFIED': DomainErrorKind.googleEmailNotVerified,
  'GOOGLE_SIGN_IN_UNAVAILABLE': DomainErrorKind.googleSignInUnavailable,
  'MAIL_DELIVERY_FAILED': DomainErrorKind.mailDeliveryFailed,
  'SLOT_UNAVAILABLE': DomainErrorKind.slotUnavailable,
  // The appointment moved on (usually the other party acted first): the
  // screen refetches and shows the server's explanation.
  'INVALID_APPOINTMENT_STATE': DomainErrorKind.wrongState,
  'MEETUP_ALREADY_VERIFIED': DomainErrorKind.wrongState,
  'MEETUP_NOT_VERIFIED': DomainErrorKind.wrongState,
  'MEETUP_CODE_NOT_ISSUED': DomainErrorKind.wrongState,
  'RESCHEDULE_PENDING': DomainErrorKind.wrongState,
  'LIFECYCLE_VERSION_MISMATCH': DomainErrorKind.wrongState,
  'CHECKIN_ALREADY_ANSWERED': DomainErrorKind.wrongState,
};

/// The app's single mapping from a failed request to what the user is told.
@immutable
class DomainError {
  const DomainError({
    required this.kind,
    required this.message,
    this.code,
    this.statusCode,
    this.attemptsRemaining,
    this.lockedUntil,
    this.retryAfter,
  });

  /// Maps any error (normally a [RemoteException]) onto a [DomainError].
  /// [fallback] is used when neither the code nor the server says anything
  /// useful.
  factory DomainError.from(
    Object? error, {
    String fallback = genericMessage,
  }) {
    if (error is! RemoteException) {
      return DomainError(kind: DomainErrorKind.other, message: fallback);
    }
    final code = error.code?.trim().toUpperCase();
    final status = error.statusCode;
    final serverMessage = error.errorResponse?.message.trim();
    final hasServerMessage = serverMessage != null &&
        serverMessage.isNotEmpty &&
        serverMessage != 'Server Error';
    var kind = _kindsByCode[code] ?? DomainErrorKind.other;
    if (kind == DomainErrorKind.other && status == 409 && code == null) {
      kind = DomainErrorKind.wrongState;
    }

    final attempts = error.numberField('attempts_remaining')?.toInt();
    final lockedUntil = _date(error.responseBody?['locked_until']);
    final retryAfterSeconds = error.numberField('retry_after')?.toInt();
    final retryAfter = retryAfterSeconds == null || retryAfterSeconds < 0
        ? null
        : Duration(seconds: retryAfterSeconds);

    final message = switch (kind) {
      DomainErrorKind.appUpdateRequired => appUpdateRequiredMessage,
      DomainErrorKind.accountSuspended =>
        hasServerMessage ? serverMessage : accountSuspendedMessage,
      DomainErrorKind.stylistNotBookable => stylistNotBookableMessage,
      DomainErrorKind.stylistNotEligible => stylistNotEligibleMessage,
      DomainErrorKind.userBlocked => userBlockedMessage,
      DomainErrorKind.safetyHold => safetyHoldMessage,
      DomainErrorKind.appointmentStarted => appointmentStartedMessage,
      DomainErrorKind.rescheduleWindowClosed => rescheduleWindowClosedMessage,
      DomainErrorKind.meetupCodeInvalid => attempts == null
          ? meetupCodeInvalidMessage
          : attempts <= 0
              ? '$meetupCodeInvalidMessage No attempts left for this code.'
              : '$meetupCodeInvalidMessage $attempts '
                  '${attempts == 1 ? 'attempt' : 'attempts'} remaining.',
      DomainErrorKind.meetupCodeExpired => meetupCodeExpiredMessage,
      DomainErrorKind.meetupLocked => meetupLockedMessage,
      DomainErrorKind.legacyCodeLocked => retryAfter == null
          ? legacyCodeLockedMessage
          : '$legacyCodeLockedMessage Try again in '
              '${_minutes(retryAfter)}.',
      DomainErrorKind.identityProviderUnavailable =>
        identityProviderUnavailableMessage,
      DomainErrorKind.identityAlreadyVerified => identityAlreadyVerifiedMessage,
      DomainErrorKind.identityVerificationInProgress =>
        identityVerificationInProgressMessage,
      DomainErrorKind.identityVerificationRequired =>
        identityVerificationRequiredMessage,
      DomainErrorKind.faceVerificationUnavailable =>
        faceVerificationUnavailableMessage,
      DomainErrorKind.faceAlreadyVerified => faceAlreadyVerifiedMessage,
      // The server says what to do (and which devices are supported).
      DomainErrorKind.faceVerificationRequired =>
        hasServerMessage ? serverMessage : faceVerificationRequiredMessage,
      DomainErrorKind.googleTokenInvalid => googleTokenInvalidMessage,
      DomainErrorKind.googleEmailNotVerified => googleEmailNotVerifiedMessage,
      DomainErrorKind.googleSignInUnavailable => googleSignInUnavailableMessage,
      DomainErrorKind.slotUnavailable => hasServerMessage
          ? serverMessage
          : switch (error.responseBody?['reason']) {
              'in_past' => slotInPastMessage,
              'outside_schedule' => slotOutsideScheduleMessage,
              _ => slotUnavailableMessage,
            },
      DomainErrorKind.mailDeliveryFailed =>
        hasServerMessage ? serverMessage : mailDeliveryFailedMessage,
      DomainErrorKind.wrongState =>
        hasServerMessage ? serverMessage : wrongStateMessage,
      DomainErrorKind.other => hasServerMessage
          ? serverMessage
          : status == 429
              ? tooManyAttemptsMessage
              : fallback,
    };

    return DomainError(
      kind: kind,
      message: message,
      code: code,
      statusCode: status,
      attemptsRemaining: attempts,
      lockedUntil: lockedUntil,
      retryAfter: retryAfter,
    );
  }

  final DomainErrorKind kind;

  /// What to show the user.
  final String message;
  final String? code;
  final int? statusCode;

  /// `MEETUP_CODE_INVALID`: guesses left for the current code.
  final int? attemptsRemaining;

  /// `MEETUP_LOCKED`: when the stylist may try again.
  final DateTime? lockedUntil;

  /// `LEGACY_CODE_LOCKED`: `retry_after` seconds.
  final Duration? retryAfter;

  /// Handled app-wide (update prompt / sign-out), wherever it happens.
  bool get isGlobal =>
      kind == DomainErrorKind.appUpdateRequired ||
      kind == DomainErrorKind.accountSuspended;

  /// The appointment changed on the server; the screen should refetch.
  bool get shouldRefresh =>
      kind == DomainErrorKind.wrongState ||
      kind == DomainErrorKind.slotUnavailable ||
      kind == DomainErrorKind.appointmentStarted ||
      kind == DomainErrorKind.safetyHold ||
      kind == DomainErrorKind.meetupCodeExpired;

  static const genericMessage = 'Something went wrong. Please try again.';
  static const appUpdateRequiredMessage =
      'Please update Snipfair to continue. This action needs the latest '
      'version of the app.';
  static const accountSuspendedMessage =
      'Your account has been suspended. Please contact support for help.';
  static const stylistNotBookableMessage =
      "This stylist isn't taking bookings right now. Please choose another "
      'stylist or try again later.';
  static const stylistNotEligibleMessage =
      'Your profile must be approved before you can accept bookings';
  static const userBlockedMessage = "You can't book or message this person.";
  static const safetyHoldMessage =
      'This booking is on hold while our team reviews a safety report';
  static const appointmentStartedMessage =
      "This appointment has already started, so it can't be cancelled. If "
      'something is wrong, use "Report a problem".';
  static const rescheduleWindowClosedMessage =
      "It's too close to the appointment to reschedule. You can message "
      'your stylist, or cancel under the cancellation policy.';
  static const meetupCodeInvalidMessage = "That code isn't right.";
  static const meetupCodeExpiredMessage =
      'That code has expired. Ask the customer to show you a new code.';
  static const meetupLockedMessage =
      'Too many incorrect codes. Code entry is locked for now.';
  static const legacyCodeLockedMessage = 'Too many incorrect codes.';
  static const identityProviderUnavailableMessage =
      "Identity verification isn't available yet. We'll let you know when "
      'it is.';
  static const identityAlreadyVerifiedMessage =
      'Your identity is already verified.';
  static const identityVerificationInProgressMessage =
      'Your verification is already in progress.';
  static const identityVerificationRequiredMessage =
      'Verify your identity to book in-person appointments';
  static const faceVerificationUnavailableMessage =
      "Face verification isn't available right now. Please try again "
      'later.';
  static const faceAlreadyVerifiedMessage = 'Your face is already verified.';
  static const faceVerificationRequiredMessage =
      'Please complete face verification first. Go to Account > Face '
      'verification.';
  static const tooManyAttemptsMessage =
      'Too many attempts. Please wait a while and try again.';
  static const googleTokenInvalidMessage =
      "We couldn't confirm your Google sign-in. Please try again.";
  static const googleEmailNotVerifiedMessage =
      'Your Google email address is not verified. Verify it with Google, '
      'or sign in with your email and password.';
  static const googleSignInUnavailableMessage =
      "Google sign-in isn't available right now. Please sign in with your "
      'email and password.';
  static const slotUnavailableMessage =
      'That time is no longer available. Please choose another time.';
  static const slotInPastMessage =
      'That time has already passed. Please choose another time.';
  static const slotOutsideScheduleMessage =
      "That time is outside the stylist's working hours. Please choose "
      'another time.';
  static const mailDeliveryFailedMessage =
      "We couldn't send the email right now. Please try again in a moment.";
  static const wrongStateMessage =
      'This booking has changed. Showing its latest status.';

  @override
  String toString() => 'DomainError($kind, code: $code, status: $statusCode)';
}

String _minutes(Duration d) {
  final minutes = (d.inSeconds / 60).ceil();
  if (minutes <= 1) return '1 minute';
  return '$minutes minutes';
}

DateTime? _date(Object? raw) {
  if (raw is! String) return null;
  return DateTime.tryParse(raw.trim());
}

/// The domain code of a failed HTTP response, upper-cased; null if none.
String? domainCodeOfResponse(Response<dynamic>? response) {
  final data = response?.data;
  if (data is! Map) return null;
  final code = data['code'];
  if (code is! String || code.trim().isEmpty) return null;
  return code.trim().toUpperCase();
}

/// App-wide reaction to the global codes (`APP_UPDATE_REQUIRED`,
/// `ACCOUNT_SUSPENDED`), whichever request hit them. The `App` widget
/// listens and prompts / signs out; repeats within [_quietPeriod] are
/// dropped so a burst of failing requests produces one reaction.
@LazySingleton()
class GlobalDomainErrors {
  GlobalDomainErrors({@ignoreParam DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final _controller = StreamController<DomainError>.broadcast();
  final Map<DomainErrorKind, DateTime> _lastReported = {};
  static const _quietPeriod = Duration(seconds: 10);

  Stream<DomainError> get stream => _controller.stream;

  /// Reports [error] when it is global; returns whether it was emitted.
  bool report(DomainError error) {
    if (!error.isGlobal || _controller.isClosed) return false;
    final now = _clock();
    final last = _lastReported[error.kind];
    if (last != null && now.difference(last) < _quietPeriod) return false;
    _lastReported[error.kind] = now;
    _controller.add(error);
    return true;
  }

  /// After sign-out, the next suspension must be reported again.
  void reset() => _lastReported.clear();

  @disposeMethod
  Future<void> dispose() => _controller.close();
}

/// The registered notifier, or null (unit tests without DI).
GlobalDomainErrors? get registeredGlobalDomainErrors =>
    getIt.isRegistered<GlobalDomainErrors>()
        ? getIt<GlobalDomainErrors>()
        : null;

/// Dio interceptor: any failed response carrying a global code is reported
/// to [GlobalDomainErrors]. The error still reaches the caller unchanged.
class DomainErrorInterceptor extends Interceptor {
  DomainErrorInterceptor({GlobalDomainErrors? notifier}) : _notifier = notifier;

  final GlobalDomainErrors? _notifier;

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final code = domainCodeOfResponse(err.response);
    final kind = _kindsByCode[code];
    if (kind == DomainErrorKind.appUpdateRequired ||
        kind == DomainErrorKind.accountSuspended) {
      final body = err.response?.data;
      final message = body is Map ? body['message'] : null;
      final notifier = _notifier ?? registeredGlobalDomainErrors;
      notifier?.report(
        DomainError(
          kind: kind!,
          code: code,
          statusCode: err.response?.statusCode,
          message: kind == DomainErrorKind.accountSuspended &&
                  message is String &&
                  message.trim().isNotEmpty
              ? message.trim()
              : kind == DomainErrorKind.accountSuspended
                  ? DomainError.accountSuspendedMessage
                  : DomainError.appUpdateRequiredMessage,
        ),
      );
    }
    handler.next(err);
  }
}

/// True when a failed response is an account suspension (the 401 "session
/// expired" handling must then stay out of the way).
bool isAccountSuspendedResponse(Response<dynamic>? response) =>
    domainCodeOfResponse(response) == 'ACCOUNT_SUSPENDED';
