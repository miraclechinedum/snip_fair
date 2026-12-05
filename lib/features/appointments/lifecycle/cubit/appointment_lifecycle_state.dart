part of 'appointment_lifecycle_cubit.dart';

class AppointmentLifecycleState extends Equatable {
  const AppointmentLifecycleState({
    this.busyAction,
    this.meetupCode,
    this.meetupVerified = false,
    this.attemptsRemaining,
    this.lockedUntil,
    this.error,
    this.failedAction,
    this.errorRevision = 0,
    this.lastSuccess,
    this.successRevision = 0,
    this.lastIssueReport,
  });

  /// The [AppointmentAction] whose request is in flight, if any.
  final String? busyAction;

  /// Customer: the meet-up code to show. In memory only; never persisted,
  /// logged or copied automatically.
  final MeetupCode? meetupCode;

  /// Stylist: the customer's code was accepted on this screen (the server
  /// state follows on refresh).
  final bool meetupVerified;

  /// Stylist: guesses left for the current code after a wrong one.
  final int? attemptsRemaining;

  /// Stylist: code entry locked until then (`MEETUP_LOCKED`).
  final DateTime? lockedUntil;

  /// The last refusal, mapped for display; [errorRevision] changes on every
  /// new one, so a repeat still notifies.
  final DomainError? error;

  /// The [AppointmentAction] that produced [error].
  final String? failedAction;
  final int errorRevision;

  /// The last action that succeeded; [successRevision] changes every time.
  final String? lastSuccess;
  final int successRevision;

  final IssueReportResult? lastIssueReport;

  bool isBusyWith(String action) => busyAction == action;

  AppointmentLifecycleState copyWith({
    String? busyAction,
    bool clearBusy = false,
    MeetupCode? meetupCode,
    bool clearMeetupCode = false,
    bool? meetupVerified,
    int? attemptsRemaining,
    bool clearAttempts = false,
    DateTime? lockedUntil,
    bool clearLockedUntil = false,
    DomainError? error,
    String? failedAction,
    bool clearError = false,
    int? errorRevision,
    String? lastSuccess,
    int? successRevision,
    IssueReportResult? lastIssueReport,
  }) {
    return AppointmentLifecycleState(
      busyAction: clearBusy ? null : busyAction ?? this.busyAction,
      meetupCode: clearMeetupCode ? null : meetupCode ?? this.meetupCode,
      meetupVerified: meetupVerified ?? this.meetupVerified,
      attemptsRemaining:
          clearAttempts ? null : attemptsRemaining ?? this.attemptsRemaining,
      lockedUntil: clearLockedUntil ? null : lockedUntil ?? this.lockedUntil,
      error: clearError ? null : error ?? this.error,
      failedAction: clearError ? null : failedAction ?? this.failedAction,
      errorRevision: errorRevision ?? this.errorRevision,
      lastSuccess: lastSuccess ?? this.lastSuccess,
      successRevision: successRevision ?? this.successRevision,
      lastIssueReport: lastIssueReport ?? this.lastIssueReport,
    );
  }

  @override
  List<Object?> get props => [
        busyAction,
        // Identity, not value: the code itself never enters a props dump.
        identityHashCode(meetupCode),
        meetupVerified,
        attemptsRemaining,
        lockedUntil,
        error?.kind,
        error?.message,
        failedAction,
        errorRevision,
        lastSuccess,
        successRevision,
        lastIssueReport,
      ];
}
