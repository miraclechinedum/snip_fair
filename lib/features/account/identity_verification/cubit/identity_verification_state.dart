part of 'identity_verification_cubit.dart';

class IdentityVerificationState extends Equatable {
  const IdentityVerificationState({
    this.status = const ProcessState.init(null),
    this.starting = false,
    this.session,
    this.startError,
    this.startRevision = 0,
  });

  /// `GET /user/identity-verification`; its error is a [DomainError].
  final ProcessState<IdentityVerificationStatus> status;

  /// `POST .../sessions` in flight.
  final bool starting;

  /// The last session started (holds an `sdk_token` credential: never log).
  final IdentityVerificationSession? session;

  /// Why starting failed (e.g. `IDENTITY_PROVIDER_UNAVAILABLE`).
  final DomainError? startError;
  final int startRevision;

  bool get providerUnavailable =>
      startError?.kind == DomainErrorKind.identityProviderUnavailable;

  IdentityVerificationState copyWith({
    ProcessState<IdentityVerificationStatus>? status,
    bool? starting,
    IdentityVerificationSession? session,
    DomainError? startError,
    bool clearStartError = false,
    int? startRevision,
  }) {
    return IdentityVerificationState(
      status: status ?? this.status,
      starting: starting ?? this.starting,
      session: session ?? this.session,
      startError: clearStartError ? null : startError ?? this.startError,
      startRevision: startRevision ?? this.startRevision,
    );
  }

  @override
  List<Object?> get props => [
        status,
        starting,
        identityHashCode(session),
        startError?.kind,
        startError?.message,
        startRevision,
      ];
}
