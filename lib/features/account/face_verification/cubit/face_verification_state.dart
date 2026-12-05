part of 'face_verification_cubit.dart';

/// Where the "Verify my face" flow is.
enum FaceFlowPhase { idle, starting, capturing, checking }

/// What the last attempt ended with, shown on the status screen.
enum FaceFlowMessageKind {
  verified,
  notPassed,
  canceled,
  cameraPermission,
  timeout,
  unsupported,
  error,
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
  });

  /// `GET /user/face-verification`; the ONLY source for the badge.
  final ProcessState<FaceVerificationStatus> status;
  final FaceFlowPhase phase;
  final FaceFlowMessage? message;
  final bool withdrawing;

  bool get busy => phase != FaceFlowPhase.idle || withdrawing;

  /// True only when the backend says this account is face verified.
  bool get verified => status.data?.verified ?? false;

  FaceVerificationState copyWith({
    ProcessState<FaceVerificationStatus>? status,
    FaceFlowPhase? phase,
    FaceFlowMessage? message,
    bool clearMessage = false,
    bool? withdrawing,
  }) {
    return FaceVerificationState(
      status: status ?? this.status,
      phase: phase ?? this.phase,
      message: clearMessage ? null : message ?? this.message,
      withdrawing: withdrawing ?? this.withdrawing,
    );
  }

  @override
  List<Object?> get props => [status, phase, message, withdrawing];
}
