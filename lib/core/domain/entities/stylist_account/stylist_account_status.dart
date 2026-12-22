import 'package:equatable/equatable.dart';

/// The backend's activation states (`App\Services\StylistActivation`).
enum StylistAccountState {
  active,
  incomplete,
  notSubmitted,
  pendingApproval,
  rejected,
  unavailable,
  flagged,
  banned,

  /// A state this app version does not know yet.
  unknown;

  static StylistAccountState fromApi(Object? value) => switch (value) {
        'active' => active,
        'incomplete' => incomplete,
        'not_submitted' => notSubmitted,
        'pending_approval' => pendingApproval,
        'rejected' => rejected,
        'unavailable' => unavailable,
        'flagged' => flagged,
        'banned' => banned,
        _ => unknown,
      };
}

/// One verification step, as listed by the backend (in its order).
class StylistAccountRequirement extends Equatable {
  const StylistAccountRequirement({
    required this.key,
    required this.label,
    required this.completed,
  });

  final String key;
  final String label;
  final bool completed;

  static StylistAccountRequirement? tryParse(Object? json) {
    if (json is! Map) return null;
    final key = json['key'];
    if (key is! String || key.isEmpty) return null;
    final label = json['label'];
    return StylistAccountRequirement(
      key: key,
      label: label is String && label.isNotEmpty ? label : key,
      completed: json['completed'] == true,
    );
  }

  @override
  List<Object?> get props => [key, label, completed];
}

/// The `stylist_account` block returned by login, stylist registration and
/// `GET /stylist/profile`. The backend is the source of truth: [isActive]
/// alone decides whether the stylist is active.
class StylistAccountStatus extends Equatable {
  const StylistAccountStatus({
    required this.isActive,
    required this.state,
    required this.rawState,
    this.verificationComplete,
    this.approvalStatus,
    this.isAvailable,
    this.requirements = const [],
    this.missingRequirements = const [],
    this.completionPercent,
    this.message,
    this.availabilityOffReason,
    this.availabilityOffAt,
  });

  /// `availability_off_reason` value when the inactivity rule switched
  /// availability off.
  static const offForInactivity = 'inactivity';

  final bool isActive;
  final StylistAccountState state;

  /// The state string as sent, kept for diagnostics.
  final String? rawState;
  final bool? verificationComplete;
  final String? approvalStatus;
  final bool? isAvailable;
  final List<StylistAccountRequirement> requirements;
  final List<String> missingRequirements;

  /// `completion_percent` as sent: the share of required steps complete
  /// (0-100). Admin approval is not a step — see [approvalStatus].
  final int? completionPercent;
  final String? message;

  /// Why availability is off (`inactivity`, `account_deactivated`,
  /// `verification_incomplete`), or null (the stylist's own choice, unknown,
  /// or available).
  final String? availabilityOffReason;

  /// When availability was switched off, exactly as the backend sent it
  /// (ISO 8601). Identifies one switch-off, so a notice acknowledged for it is
  /// shown again only after the next one.
  final String? availabilityOffAt;

  /// The inactivity rule switched availability off and it is still off.
  bool get isOffForInactivity =>
      state == StylistAccountState.unavailable &&
      availabilityOffReason == offForInactivity;

  /// Null unless [json] is a map with a boolean `is_active` — without it the
  /// block cannot say whether the stylist is active, so it is not trusted.
  static StylistAccountStatus? tryParse(Object? json) {
    if (json is! Map) return null;
    final isActive = json['is_active'];
    if (isActive is! bool) return null;
    final rawState = json['state'];
    final requirements = json['requirements'];
    final missing = json['missing_requirements'];
    final message = json['message'];
    final approval = json['approval_status'];
    final percent = json['completion_percent'];
    final offReason = json['availability_off_reason'];
    final offAt = json['availability_off_at'];
    return StylistAccountStatus(
      isActive: isActive,
      state: StylistAccountState.fromApi(rawState),
      rawState: rawState is String ? rawState : null,
      verificationComplete: json['verification_complete'] is bool
          ? json['verification_complete'] as bool
          : null,
      approvalStatus: approval is String ? approval : null,
      isAvailable:
          json['is_available'] is bool ? json['is_available'] as bool : null,
      requirements: requirements is List
          ? requirements
              .map(StylistAccountRequirement.tryParse)
              .whereType<StylistAccountRequirement>()
              .toList()
          : const [],
      missingRequirements:
          missing is List ? missing.whereType<String>().toList() : const [],
      completionPercent: percent is num ? percent.toInt().clamp(0, 100) : null,
      message: message is String && message.trim().isNotEmpty
          ? message.trim()
          : null,
      availabilityOffReason:
          offReason is String && offReason.isNotEmpty ? offReason : null,
      availabilityOffAt: offAt is String && offAt.isNotEmpty ? offAt : null,
    );
  }

  /// Outstanding steps in the backend's order. Uses `missing_requirements`
  /// when sent, otherwise the incomplete entries of `requirements`.
  List<StylistAccountRequirement> get outstandingRequirements {
    if (missingRequirements.isEmpty) {
      return requirements.where((r) => !r.completed).toList();
    }
    final byKey = {for (final r in requirements) r.key: r};
    return [
      for (final key in missingRequirements)
        byKey[key] ??
            StylistAccountRequirement(key: key, label: key, completed: false),
    ];
  }

  /// Profile completion, 0-100, from the backend: `completion_percent` when
  /// sent, otherwise the share of completed [requirements] (rounded down, as
  /// the backend does). Null when the backend listed no requirements.
  int? get percentComplete {
    if (completionPercent != null) return completionPercent;
    if (requirements.isEmpty) return null;
    final done = requirements.where((r) => r.completed).length;
    return done * 100 ~/ requirements.length;
  }

  /// Every required step is complete, per the backend. Independent of admin
  /// approval and availability.
  /// Unknown (nothing sent) counts as not complete.
  bool get isVerificationComplete =>
      verificationComplete ??
      (requirements.isNotEmpty && outstandingRequirements.isEmpty);

  /// The first incomplete step, in the backend's order (the "next step").
  StylistAccountRequirement? get nextRequirement {
    final outstanding = outstandingRequirements;
    return outstanding.isEmpty ? null : outstanding.first;
  }

  @override
  List<Object?> get props => [
        isActive,
        state,
        rawState,
        verificationComplete,
        approvalStatus,
        isAvailable,
        requirements,
        missingRequirements,
        completionPercent,
        message,
        availabilityOffReason,
        availabilityOffAt,
      ];
}
