import 'package:flutter/foundation.dart';

/// The `lifecycle` block of an appointment payload
/// (SAFETY_ARCHITECTURE.md §3). Absent on older backends: the app then
/// falls back to its status-based UI.
///
/// Parsed by hand and tolerantly — a missing, null or oddly typed field is
/// simply unknown; parsing never throws.
@immutable
class AppointmentLifecycle {
  const AppointmentLifecycle({
    this.version,
    this.meetup,
    this.startedAt,
    this.expectedEndAt,
    this.completionRequestedAt,
    this.safetyHold = false,
    this.rescheduleRequest,
    this.availableActions = const [],
  });

  /// `null` when [raw] is not a JSON object.
  static AppointmentLifecycle? tryParse(Object? raw) {
    final json = _asMap(raw);
    if (json == null) return null;
    return AppointmentLifecycle(
      version: _asInt(json['version']),
      meetup: MeetupInfo.tryParse(json['meetup']),
      startedAt: parseDateTimeOrNull(json['started_at']),
      expectedEndAt: parseDateTimeOrNull(json['expected_end_at']),
      completionRequestedAt:
          parseDateTimeOrNull(json['completion_requested_at']),
      safetyHold: parseFlexibleBool(json['safety_hold']) ?? false,
      rescheduleRequest: RescheduleRequest.tryParse(json['reschedule_request']),
      availableActions: parseStringList(json['available_actions']),
    );
  }

  /// 1 (legacy code flow) or 2 (two-party meet-up + customer completion).
  final int? version;
  final MeetupInfo? meetup;
  final DateTime? startedAt;
  final DateTime? expectedEndAt;
  final DateTime? completionRequestedAt;
  final bool safetyHold;
  final RescheduleRequest? rescheduleRequest;

  /// What the viewer may do now, computed by the server
  /// (see [AppointmentAction]).
  final List<String> availableActions;

  bool get isV2 => version == 2;

  bool can(String action) => availableActions.contains(action);

  bool canAny(Iterable<String> actions) => actions.any(can);

  Map<String, dynamic> toJson() => {
        'version': version,
        'meetup': meetup?.toJson(),
        'started_at': startedAt?.toIso8601String(),
        'expected_end_at': expectedEndAt?.toIso8601String(),
        'completion_requested_at': completionRequestedAt?.toIso8601String(),
        'safety_hold': safetyHold,
        'reschedule_request': rescheduleRequest?.toJson(),
        'available_actions': availableActions,
      };
}

/// `lifecycle.meetup`.
@immutable
class MeetupInfo {
  const MeetupInfo({
    this.state,
    this.codeExpiresAt,
    this.stylistVerifiedAt,
    this.customerConfirmedAt,
    this.lockedUntil,
  });

  static MeetupInfo? tryParse(Object? raw) {
    final json = _asMap(raw);
    if (json == null) return null;
    return MeetupInfo(
      state: _asString(json['state']),
      codeExpiresAt: parseDateTimeOrNull(json['code_expires_at']),
      stylistVerifiedAt: parseDateTimeOrNull(json['stylist_verified_at']),
      customerConfirmedAt: parseDateTimeOrNull(json['customer_confirmed_at']),
      lockedUntil: parseDateTimeOrNull(json['locked_until']),
    );
  }

  static const notStarted = 'not_started';
  static const codeIssued = 'code_issued';
  static const stylistVerified = 'stylist_verified';
  static const confirmed = 'confirmed';

  /// `not_started` | `code_issued` | `stylist_verified` | `confirmed`.
  final String? state;
  final DateTime? codeExpiresAt;
  final DateTime? stylistVerifiedAt;
  final DateTime? customerConfirmedAt;
  final DateTime? lockedUntil;

  bool get isStylistVerified => state == stylistVerified;

  Map<String, dynamic> toJson() => {
        'state': state,
        'code_expires_at': codeExpiresAt?.toIso8601String(),
        'stylist_verified_at': stylistVerifiedAt?.toIso8601String(),
        'customer_confirmed_at': customerConfirmedAt?.toIso8601String(),
        'locked_until': lockedUntil?.toIso8601String(),
      };
}

/// `lifecycle.reschedule_request`: the customer's proposed new time.
@immutable
class RescheduleRequest {
  const RescheduleRequest({
    this.proposedDate,
    this.proposedTime,
    this.requestedAt,
  });

  static RescheduleRequest? tryParse(Object? raw) {
    final json = _asMap(raw);
    if (json == null) return null;
    final request = RescheduleRequest(
      proposedDate: _asString(json['proposed_date']),
      proposedTime: _asString(json['proposed_time']),
      requestedAt: parseDateTimeOrNull(json['requested_at']),
    );
    return request.proposedDate == null && request.proposedTime == null
        ? null
        : request;
  }

  /// `Y-m-d`, local (Africa/Johannesburg) wall-clock date.
  final String? proposedDate;

  /// `g:i A`, e.g. `2:30 PM`.
  final String? proposedTime;
  final DateTime? requestedAt;

  Map<String, dynamic> toJson() => {
        'proposed_date': proposedDate,
        'proposed_time': proposedTime,
        'requested_at': requestedAt?.toIso8601String(),
      };
}

/// Whether the backend offers [action] now. The backend decides from the
/// appointment's status AND time; the app never adds an action of its own,
/// so without a lifecycle block (an older backend) nothing is offered.
bool lifecycleAllows(AppointmentLifecycle? lifecycle, String action) =>
    lifecycle?.can(action) ?? false;

/// The values of `lifecycle.available_actions`.
abstract final class AppointmentAction {
  static const approve = 'approve';
  static const reject = 'reject';
  static const cancel = 'cancel';
  static const reschedule = 'reschedule';
  static const respondReschedule = 'respond_reschedule';
  static const issueMeetupCode = 'issue_meetup_code';
  static const verifyMeetupCode = 'verify_meetup_code';
  static const confirmMeetup = 'confirm_meetup';
  static const legacyConfirmCode = 'legacy_confirm_code';
  static const legacyCompleteCode = 'legacy_complete_code';
  static const requestCompletion = 'request_completion';
  static const confirmCompletion = 'confirm_completion';
  static const reportIssue = 'report_issue';
  static const dispute = 'dispute';
  static const review = 'review';
  static const tip = 'tip';
  static const share = 'share';
  static const shareLocation = 'share_location';
  static const safety = 'safety';
  static const checkin = 'checkin';
  static const requestPayment = 'request_payment';

  /// Two-way reviews (stylist): this booking's customer profile, and
  /// reviewing that customer after completion.
  static const viewCustomerProfile = 'view_customer_profile';
  static const reviewCustomer = 'review_customer';

  /// Any of these shows the safety panel.
  static const safetyPanelActions = {share, shareLocation, safety, checkin};
}

/// `POST /customer/appointment/{id}/meetup-code` → `{data:{code, expires_at}}`.
///
/// The code is a secret: it is shown once, never logged ([toString] hides
/// it) and never copied automatically.
@immutable
class MeetupCode {
  const MeetupCode({required this.code, this.expiresAt});

  static MeetupCode? tryParse(Object? raw) {
    final json = _asMap(raw);
    if (json == null) return null;
    final data = _asMap(json['data']) ?? json;
    final code = _asString(data['code']);
    if (code == null || code.isEmpty) return null;
    return MeetupCode(
      code: code,
      expiresAt: parseDateTimeOrNull(data['expires_at']),
    );
  }

  final String code;
  final DateTime? expiresAt;

  bool isExpiredAt(DateTime now) =>
      expiresAt != null && !now.isBefore(expiresAt!);

  @override
  String toString() => 'MeetupCode(******, expiresAt: $expiresAt)';
}

/// `POST /customer/appointment/{id}/completion/report-issue` →
/// `{data:{dispute_id?, safety_case_reference?}}`.
@immutable
class IssueReportResult {
  const IssueReportResult({this.disputeId, this.safetyCaseReference});

  factory IssueReportResult.fromJson(Object? raw) {
    final json = _asMap(raw);
    final data = _asMap(json?['data']) ?? json ?? const {};
    return IssueReportResult(
      disputeId: _asString(data['dispute_id']),
      safetyCaseReference: _asString(data['safety_case_reference']),
    );
  }

  final String? disputeId;
  final String? safetyCaseReference;
}

// ---------------------------------------------------------------------------
// Tolerant JSON helpers (also used as `@JsonKey(fromJson: ...)`).
// ---------------------------------------------------------------------------

/// `true`/`false`, `1`/`0`, `"1"`/`"0"`, `"true"`/`"false"`; else null.
bool? parseFlexibleBool(Object? value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    switch (value.trim().toLowerCase()) {
      case 'true':
      case '1':
        return true;
      case 'false':
      case '0':
        return false;
    }
  }
  return null;
}

/// An ISO-8601 string as a [DateTime]; anything else (or garbage) is null.
DateTime? parseDateTimeOrNull(Object? value) {
  if (value is! String || value.trim().isEmpty) return null;
  return DateTime.tryParse(value.trim());
}

/// A JSON list of strings; non-string entries are dropped.
List<String> parseStringList(Object? value) {
  if (value is! List) return const [];
  return List.unmodifiable(
    value.whereType<String>().map((e) => e.trim()).where((e) => e.isNotEmpty),
  );
}

/// `@JsonKey(fromJson:)` for a nullable `lifecycle` block.
AppointmentLifecycle? lifecycleFromJson(Object? value) =>
    AppointmentLifecycle.tryParse(value);

/// `@JsonKey(toJson:)` for a nullable `lifecycle` block.
Map<String, dynamic>? lifecycleToJson(AppointmentLifecycle? value) =>
    value?.toJson();

Map<String, dynamic>? _asMap(Object? raw) {
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map) return raw.map((k, v) => MapEntry(k.toString(), v));
  return null;
}

String? _asString(Object? raw) {
  if (raw == null) return null;
  final value = raw.toString().trim();
  return value.isEmpty || value == 'null' ? null : value;
}

int? _asInt(Object? raw) {
  if (raw is int) return raw;
  if (raw is num && raw == raw.truncate()) return raw.toInt();
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}
