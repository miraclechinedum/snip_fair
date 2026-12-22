part of 'face_verification_cubit.dart';

/// Where the "Verify my face" flow is.
enum FaceFlowPhase { idle, starting, capturing, checking }

/// What the last attempt ended with, shown on the status screen.
enum FaceFlowMessageKind {
  verified,
  notPassed,

  /// The camera never got a usable view of the face: what to change is in
  /// the text (from the provider's detector), then try again.
  positioning,
  canceled,
  cameraPermission,

  /// The front camera could not be opened.
  cameraUnavailable,
  timeout,
  unsupported,
  error,
}

extension FaceFlowMessageKindX on FaceFlowMessageKind {
  /// Outcomes where the same person can simply try again (after following
  /// the advice shown): the screen offers "Try again" and capture tips.
  bool get retryable => switch (this) {
        FaceFlowMessageKind.notPassed ||
        FaceFlowMessageKind.positioning ||
        FaceFlowMessageKind.cameraUnavailable ||
        FaceFlowMessageKind.timeout ||
        FaceFlowMessageKind.error =>
          true,
        _ => false,
      };

  /// Outcomes after which the consent screen stays open (with what to do
  /// and "Try again"): retryable ones, and a blocked camera (fixed in
  /// Settings, then try again).
  bool get staysOnConsent =>
      retryable || this == FaceFlowMessageKind.cameraPermission;

  /// Outcomes where capture tips help.
  bool get showTips => switch (this) {
        FaceFlowMessageKind.notPassed ||
        FaceFlowMessageKind.positioning ||
        FaceFlowMessageKind.timeout =>
          true,
        _ => false,
      };
}

class FaceFlowMessage extends Equatable {
  const FaceFlowMessage(this.kind, this.text);

  final FaceFlowMessageKind kind;
  final String text;

  @override
  List<Object?> get props => [kind, text];
}

class FaceVerificationState extends Equatable {
  const FaceVerificationState({
    this.status = const ProcessState.init(null),
    this.phase = FaceFlowPhase.idle,
    this.message,
    this.withdrawing = false,
    this.diagnostics,
  });

  /// `GET /user/face-verification`; the ONLY source for the badge.
  final ProcessState<FaceVerificationStatus> status;
  final FaceFlowPhase phase;
  final FaceFlowMessage? message;
  final bool withdrawing;

  /// Non-biometric facts about the last attempt, for "Copy diagnostic
  /// details" (only ever copied when the user asks).
  final FaceCaptureDiagnostics? diagnostics;

  bool get busy => phase != FaceFlowPhase.idle || withdrawing;

  /// What is happening right now, in words (null when idle). "Face captured"
  /// is deliberately not "verified": only the backend's verdict verifies.
  String? get progressText => switch (phase) {
        FaceFlowPhase.idle => null,
        FaceFlowPhase.starting => 'Preparing a secure face check…',
        FaceFlowPhase.capturing =>
          'Camera open. Follow the instructions on the camera screen and '
              "hold still when asked. If it can't see your face clearly, it "
              'stops after about a minute and you can try again.',
        FaceFlowPhase.checking =>
          'Face captured. Checking the result. You are not verified until '
              'this check finishes.',
      };

  /// True only when the backend says this account is face verified.
  bool get verified => status.data?.verified ?? false;

  FaceVerificationState copyWith({
    ProcessState<FaceVerificationStatus>? status,
    FaceFlowPhase? phase,
    FaceFlowMessage? message,
    bool clearMessage = false,
    bool? withdrawing,
    FaceCaptureDiagnostics? diagnostics,
    bool clearDiagnostics = false,
  }) {
    return FaceVerificationState(
      status: status ?? this.status,
      phase: phase ?? this.phase,
      message: clearMessage ? null : message ?? this.message,
      withdrawing: withdrawing ?? this.withdrawing,
      diagnostics: clearDiagnostics ? null : diagnostics ?? this.diagnostics,
    );
  }

  @override
  List<Object?> get props => [status, phase, message, withdrawing, diagnostics];
}
