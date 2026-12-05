import 'package:flutter/foundation.dart';
import 'package:snip_fair/core/domain/entities/appointment_lifecycle/appointment_lifecycle.dart';

/// The states of `GET /user/identity-verification` (SAFETY_ARCHITECTURE.md
/// §4 Identity verification).
enum IdentityStatus {
  unverified,
  pending,
  processing,
  verified,
  failed,
  manualReview,
  reverificationRequired,
  revoked,

  /// A value this version of the app does not know.
  unknown;

  static IdentityStatus parse(Object? raw) {
    switch (raw?.toString().trim().toLowerCase()) {
      case null:
      case '':
      case 'unverified':
        return IdentityStatus.unverified;
      case 'pending':
        return IdentityStatus.pending;
      case 'processing':
        return IdentityStatus.processing;
      case 'verified':
        return IdentityStatus.verified;
      case 'failed':
        return IdentityStatus.failed;
      case 'manual_review':
        return IdentityStatus.manualReview;
      case 'reverification_required':
        return IdentityStatus.reverificationRequired;
      case 'revoked':
        return IdentityStatus.revoked;
      default:
        return IdentityStatus.unknown;
    }
  }

  String get title => switch (this) {
        IdentityStatus.unverified => 'Not verified',
        IdentityStatus.pending => 'Verification started',
        IdentityStatus.processing => 'Checking your documents',
        IdentityStatus.verified => 'Identity verified',
        IdentityStatus.failed => 'Verification unsuccessful',
        IdentityStatus.manualReview => 'Under review',
        IdentityStatus.reverificationRequired => 'Please verify again',
        IdentityStatus.revoked => 'Verification removed',
        IdentityStatus.unknown => 'Status unavailable',
      };

  String get description => switch (this) {
        IdentityStatus.unverified =>
          "You haven't verified your identity yet. Verified members get a "
              'badge next to their name.',
        IdentityStatus.pending =>
          "You started verifying your identity but haven't finished. "
              'You can continue at any time.',
        IdentityStatus.processing =>
          "We're checking your ID and selfie. This usually takes a few "
              'minutes. We will let you know when it is done.',
        IdentityStatus.verified =>
          'Your identity has been verified. A verified badge is shown next '
              'to your name.',
        IdentityStatus.failed =>
          "We couldn't verify your identity. You can try again with a clear "
              'photo of a valid ID.',
        IdentityStatus.manualReview =>
          'A member of our team is reviewing your verification. We will let '
              'you know the outcome.',
        IdentityStatus.reverificationRequired =>
          'We need you to verify your identity again to keep your verified '
              'badge.',
        IdentityStatus.revoked =>
          'Your verification was removed. Contact support if you think this '
              'is a mistake.',
        IdentityStatus.unknown =>
          "We couldn't read your verification status. Please try again "
              'later.',
      };
}

/// `GET /user/identity-verification` →
/// `{data:{status, provider_available, verified_at, can_start,
/// consent_version, reason}}`.
@immutable
class IdentityVerificationStatus {
  const IdentityVerificationStatus({
    required this.status,
    this.providerAvailable = false,
    this.verifiedAt,
    this.canStart = false,
    this.consentVersion,
    this.reason,
  });

  factory IdentityVerificationStatus.fromJson(Object? raw) {
    final data = _data(raw);
    return IdentityVerificationStatus(
      status: IdentityStatus.parse(data['status']),
      providerAvailable: parseFlexibleBool(data['provider_available']) ?? false,
      verifiedAt: parseDateTimeOrNull(data['verified_at']),
      canStart: parseFlexibleBool(data['can_start']) ?? false,
      consentVersion: _string(data['consent_version']),
      reason: _string(data['reason']),
    );
  }

  final IdentityStatus status;
  final bool providerAvailable;
  final DateTime? verifiedAt;
  final bool canStart;
  final String? consentVersion;

  /// Server explanation (e.g. why it failed); shown as given.
  final String? reason;

  @override
  bool operator ==(Object other) =>
      other is IdentityVerificationStatus &&
      other.status == status &&
      other.providerAvailable == providerAvailable &&
      other.verifiedAt == verifiedAt &&
      other.canStart == canStart &&
      other.consentVersion == consentVersion &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(
        status,
        providerAvailable,
        verifiedAt,
        canStart,
        consentVersion,
        reason,
      );
}

/// `POST /user/identity-verification/sessions` →
/// `{data:{reference, provider, redirect_url, sdk_token}}`.
///
/// [sdkToken] is a credential: never logged ([toString] hides it).
@immutable
class IdentityVerificationSession {
  const IdentityVerificationSession({
    this.reference,
    this.provider,
    this.redirectUrl,
    this.sdkToken,
    this.status,
    this.reused = false,
  });

  factory IdentityVerificationSession.fromJson(Object? raw) {
    final data = _data(raw);
    return IdentityVerificationSession(
      reference: _string(data['reference']),
      provider: _string(data['provider']),
      redirectUrl: _string(data['redirect_url']),
      sdkToken: _string(data['sdk_token']),
      status: data.containsKey('status')
          ? IdentityStatus.parse(data['status'])
          : null,
      reused: parseFlexibleBool(data['reused']) ?? false,
    );
  }

  final String? reference;
  final String? provider;
  final String? redirectUrl;
  final String? sdkToken;

  /// The verification's status after starting (`pending` normally).
  final IdentityStatus? status;

  /// True when the backend resumed a pending session (HTTP 200) instead of
  /// creating one (201). Both are success.
  final bool reused;

  /// The hosted verification page, when the provider has one and it is an
  /// absolute https URL.
  Uri? get redirectUri {
    final url = redirectUrl;
    if (url == null) return null;
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
    return uri;
  }

  @override
  String toString() => 'IdentityVerificationSession(reference: $reference, '
      'provider: $provider, hasRedirect: ${redirectUri != null}, '
      'hasSdkToken: ${sdkToken != null})';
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
