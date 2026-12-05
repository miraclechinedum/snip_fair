import 'package:flutter/foundation.dart';
import 'package:snip_fair/core/domain/entities/appointment_lifecycle/appointment_lifecycle.dart';

/// `users.face_verification_status` (Laravel docs/FACE_VERIFICATION.md).
///
/// Face verification is a LIVENESS check only: it shows a live person was
/// present during a selfie check. It is not an ID or identity check.
enum FaceStatus {
  unverified,
  pending,
  verified,
  failed,

  /// A value this version of the app does not know.
  unknown;

  static FaceStatus parse(Object? raw) {
    switch (raw?.toString().trim().toLowerCase()) {
      case null:
      case '':
      case 'unverified':
        return FaceStatus.unverified;
      case 'pending':
        return FaceStatus.pending;
      case 'verified':
        return FaceStatus.verified;
      case 'failed':
        return FaceStatus.failed;
      default:
        return FaceStatus.unknown;
    }
  }

  String get title => switch (this) {
        FaceStatus.unverified => 'Not face verified',
        FaceStatus.pending => 'Face check not finished',
        FaceStatus.verified => 'Face verified',
        FaceStatus.failed => 'Face check unsuccessful',
        FaceStatus.unknown => 'Status unavailable',
      };

  String get description => switch (this) {
        FaceStatus.unverified =>
          'A quick selfie check confirms a real, live person is using this '
              'account.',
        FaceStatus.pending =>
          "You started a face check but it hasn't finished. You can start "
              'again at any time.',
        FaceStatus.verified =>
          'A live person completed a face check on this account. This does '
              'not verify your ID or legal identity.',
        FaceStatus.failed =>
          "The last face check didn't pass. You can try again, ideally in "
              'good light with your face clearly visible.',
        FaceStatus.unknown =>
          "We couldn't read your face verification status. Please try again "
              'later.',
      };
}

/// Why the last check failed (server reason codes), in plain words.
String? faceReasonText(String? code) => switch (code) {
      null => null,
      'liveness_not_passed' => "The check couldn't confirm a live person.",
      'session_expired' => 'The check took too long and expired.',
      'session_replaced' => 'A newer check was started.',
      'session_not_started' => "The check couldn't be started.",
      'user_cancelled' => 'The check was cancelled.',
      'provider_rejected' => "The check wasn't completed.",
      'provider_misconfigured' =>
        "The check couldn't be completed. Please try again later.",
      'sandbox_result' =>
        'This is a test build: test (sandbox) face checks never verify an '
            'account. Use the Snipfair app from the store to get verified.',
      'result_not_recorded' =>
        "We couldn't save the last result. Please run a new check.",
      _ => null,
    };

/// `GET /user/face-verification` →
/// `{data:{status, verified, verified_at, provider_available, can_start,
/// can_withdraw, required, consent_version, reason}}`.
@immutable
class FaceVerificationStatus {
  const FaceVerificationStatus({
    required this.status,
    this.verified = false,
    this.verifiedAt,
    this.providerAvailable = false,
    this.canStart = false,
    this.canWithdraw = false,
    this.required = false,
    this.consentVersion,
    this.reason,
  });

  factory FaceVerificationStatus.fromJson(Object? raw) {
    final data = _data(raw);
    final status = FaceStatus.parse(data['status']);
    return FaceVerificationStatus(
      status: status,
      // Both must agree: the badge is never shown on a partial answer.
      verified: status == FaceStatus.verified &&
          (parseFlexibleBool(data['verified']) ?? false),
      verifiedAt: parseDateTimeOrNull(data['verified_at']),
      providerAvailable: parseFlexibleBool(data['provider_available']) ?? false,
      canStart: parseFlexibleBool(data['can_start']) ?? false,
      canWithdraw: parseFlexibleBool(data['can_withdraw']) ?? false,
      required: parseFlexibleBool(data['required']) ?? false,
      consentVersion: _string(data['consent_version']),
      reason: _string(data['reason']),
    );
  }

  final FaceStatus status;

  /// True only when the backend confirmed the check. The only source for
  /// the "Face verified" badge.
  final bool verified;
  final DateTime? verifiedAt;
  final bool providerAvailable;
  final bool canStart;

  /// Snipfair holds something for this account (a verification, a pending
  /// or past check) that the user can remove.
  final bool canWithdraw;

  /// Booking and accepting appointments need a passed check right now.
  final bool required;
  final String? consentVersion;
  final String? reason;

  @override
  bool operator ==(Object other) =>
      other is FaceVerificationStatus &&
      other.status == status &&
      other.verified == verified &&
      other.verifiedAt == verifiedAt &&
      other.providerAvailable == providerAvailable &&
      other.canStart == canStart &&
      other.canWithdraw == canWithdraw &&
      other.required == required &&
      other.consentVersion == consentVersion &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(
        status,
        verified,
        verifiedAt,
        providerAvailable,
        canStart,
        canWithdraw,
        required,
        consentVersion,
        reason,
      );
}

/// `POST /user/face-verification/sessions` →
/// `{data:{reference, provider, token, sdk_url, expires_at}}`, plus for Veris
/// `{init_nonce, environment}`. The Veris license key is never sent by the
/// backend: the app has it from build time (`VERIS_LICENSE_KEY`).
///
/// [token] (Veris: the single-use session nonce) and [initNonce] are
/// short-lived launch values for ONE check, held in memory only: never logged
/// or stored ([toString] hides them).
@immutable
class FaceVerificationSession {
  const FaceVerificationSession({
    required this.reference,
    required this.token,
    this.provider,
    this.sdkUrl,
    this.expiresAt,
    this.initNonce,
    this.environment,
  });

  factory FaceVerificationSession.fromJson(Object? raw) {
    final data = _data(raw);
    return FaceVerificationSession(
      reference: _string(data['reference']) ?? '',
      token: _string(data['token']) ?? '',
      provider: _string(data['provider']),
      sdkUrl: _string(data['sdk_url']),
      expiresAt: parseDateTimeOrNull(data['expires_at']),
      initNonce: _string(data['init_nonce']),
      environment: _string(data['environment']),
    );
  }

  final String reference;
  final String token;
  final String? provider;
  final String? sdkUrl;
  final DateTime? expiresAt;

  /// Veris: the nonce for `VerisConfig.initNonce`.
  final String? initNonce;

  /// Veris: `sandbox` | `production`.
  final String? environment;

  bool get isUsable => reference.isNotEmpty && token.isNotEmpty;

  @override
  String toString() => 'FaceVerificationSession(reference: $reference, '
      'provider: $provider, environment: $environment, '
      'hasToken: ${token.isNotEmpty})';
}

/// `POST /user/face-verification/sessions/{reference}/complete` →
/// `{data:{reference, status, verified, reason, already_completed}}`: the
/// backend's verdict from the provider's server-side validation.
@immutable
class FaceVerificationResult {
  const FaceVerificationResult({
    required this.status,
    this.verified = false,
    this.reason,
    this.alreadyCompleted = false,
  });

  factory FaceVerificationResult.fromJson(Object? raw) {
    final data = _data(raw);
    final status = FaceStatus.parse(data['status']);
    return FaceVerificationResult(
      status: status,
      verified: status == FaceStatus.verified &&
          (parseFlexibleBool(data['verified']) ?? false),
      reason: _string(data['reason']),
      alreadyCompleted: parseFlexibleBool(data['already_completed']) ?? false,
    );
  }

  final FaceStatus status;
  final bool verified;
  final String? reason;
  final bool alreadyCompleted;
}

Map<String, dynamic> _data(Object? raw) {
  if (raw is! Map) return const {};
  final json = raw.map((k, v) => MapEntry(k.toString(), v));
  final data = json['data'];
  if (data is Map) return data.map((k, v) => MapEntry(k.toString(), v));
  return json;
}

String? _string(Object? raw) {
  if (raw == null) return null;
  final value = raw.toString().trim();
  return value.isEmpty || value == 'null' ? null : value;
}
