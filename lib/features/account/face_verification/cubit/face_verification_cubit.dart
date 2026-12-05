import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/face_verification/face_verification.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/utils/base/process_state.dart';
import 'package:snip_fair/features/account/face_verification/liveness_launcher.dart';

part 'face_verification_state.dart';

/// Face verification (liveness only) for the signed-in user:
///
/// 1. `POST /user/face-verification/sessions` (after explicit consent)
///    returns a single-use nonce (and the SDK launch values);
/// 2. the provider's camera flow runs through [LivenessLauncher];
/// 3. on a completed capture, `POST .../sessions/{reference}/complete` sends
///    the SDK's signed result to the BACKEND, which verifies it with the
///    provider server-side; any other outcome closes the session instead;
/// 4. the status is re-read from the backend.
///
/// The SDK's own success never marks the user verified: only the status the
/// backend returns does (see [FaceVerificationState.verified]).
class FaceVerificationCubit extends Cubit<FaceVerificationState> {
  FaceVerificationCubit(
    this._repository, {
    LivenessLauncher launcher = appLivenessLauncher,
    this.captureTimeout = const Duration(minutes: 3),
    this.showReasonCodes = kDebugMode,
  })  : _launcher = launcher,
        super(const FaceVerificationState());

  final ProfileRepository _repository;
  final LivenessLauncher _launcher;
  final Duration captureTimeout;

  /// Appends the server's reason code to a "not passed" message (debug
  /// builds only), so a rejected sandbox result is easy to diagnose.
  final bool showReasonCodes;

  /// Whether this build can run the provider's camera flow. When false the
  /// screens offer no way to start a check (only status and withdrawal).
  bool get launcherSupported => _launcher.isSupported;

  static const notSupportedMessage =
      "Face verification is not available yet. We're preparing this feature "
      "and will notify you when it's ready.";
  static const verifiedMessage = 'Face verified. Thanks for completing the '
      'check.';
  static const notPassedMessage =
      "The check didn't pass. You can try again, ideally in good light with "
      'your face clearly visible.';
  static const canceledMessage =
      'Face check cancelled. You can try again whenever you like.';
  static const cameraPermissionMessage =
      'Snipfair needs camera access for the face check. Allow camera access '
      'in your phone settings, then try again.';
  static const timeoutMessage =
      'The face check took too long. Please try again.';
  static const networkMessage =
      "We couldn't reach the verification service. Check your connection and "
      'try again.';
  static const unsupportedDeviceMessage =
      "This phone can't run the face check. Face verification needs iOS 16 "
      'or Android 10 or newer. Without it you cannot book or accept '
      'appointments once face verification is required.';
  static const resultUnknownMessage =
      "We couldn't confirm the result. Please try again.";
  static const setupNeedsConnectionMessage =
      'The face check needs an internet connection to get ready. Connect to '
      'Wi-Fi or mobile data, then try again.';
  static const providerUnavailableMessage =
      "Face verification isn't available right now. Please try again later.";

  Future<void> load({bool silent = false}) async {
    if (!silent) {
      emit(state.copyWith(status: ProcessState.loading(state.status.data)));
    }
    final result = await _repository.getFaceVerification();
    if (isClosed) return;
    switch (result) {
      case Success(:final data):
        emit(state.copyWith(status: ProcessState.success(data)));
      case Failure(:final error):
        if (silent && state.status.hasSuccess) return;
        emit(
          state.copyWith(
            status: ProcessState.error(
              DomainError.from(
                error,
                fallback: "We couldn't load your face verification status.",
              ),
              state.status.data,
            ),
          ),
        );
    }
  }

  /// Runs one face check after explicit consent. Returns when the flow is
  /// over; the outcome is in [FaceVerificationState.message] and the status
  /// is refreshed from the backend.
  Future<void> verify({required bool consented}) async {
    if (!consented || state.busy) return;
    final version = state.status.data?.consentVersion;
    if (version == null || version.isEmpty) {
      _finish(FaceFlowMessageKind.error, resultUnknownMessage);
      return;
    }
    // Never request a provider token the app cannot use.
    if (!_launcher.isSupported) {
      _finish(FaceFlowMessageKind.unsupported, notSupportedMessage);
      return;
    }

    emit(state.copyWith(phase: FaceFlowPhase.starting, clearMessage: true));
    final started =
        await _repository.startFaceVerification(consentVersion: version);
    if (isClosed) return;
    final FaceVerificationSession session;
    switch (started) {
      case Success(:final data):
        session = data;
      case Failure(:final error):
        final mapped = DomainError.from(
          error,
          fallback: "We couldn't start the face check. Please try again.",
        );
        _finish(FaceFlowMessageKind.error, mapped.message);
        await load(silent: true);
        return;
    }
    if (!session.isUsable) {
      _finish(FaceFlowMessageKind.error, resultUnknownMessage);
      return;
    }

    emit(state.copyWith(phase: FaceFlowPhase.capturing));
    final run = await _capture(session);
    if (isClosed) return;
    final outcome = run.outcome;

    if (outcome != LivenessOutcome.completed) {
      // No result to verify: close the session now (its nonce can then never
      // be used). Best effort: the backend also closes abandoned sessions on
      // its own schedule. A failed capture is recorded as such; it can only
      // ever fail the check.
      await _repository.cancelFaceVerification(
        reference: session.reference,
        reason:
            outcome == LivenessOutcome.failed ? 'liveness_not_passed' : null,
      );
      if (isClosed) return;
    }

    switch (outcome) {
      case LivenessOutcome.completed:
        // Whatever the SDK said, the backend decides (it verifies the signed
        // result with the provider).
        await _complete(session.reference, run.signedResult);
      case LivenessOutcome.failed:
        _finish(FaceFlowMessageKind.notPassed, notPassedMessage);
      case LivenessOutcome.providerUnavailable:
        _finish(FaceFlowMessageKind.error, providerUnavailableMessage);
      case LivenessOutcome.canceled:
        _finish(FaceFlowMessageKind.canceled, canceledMessage);
      case LivenessOutcome.cameraPermissionDenied:
        _finish(FaceFlowMessageKind.cameraPermission, cameraPermissionMessage);
      case LivenessOutcome.timeout:
        _finish(FaceFlowMessageKind.timeout, timeoutMessage);
      case LivenessOutcome.networkError:
        _finish(FaceFlowMessageKind.error, networkMessage);
      case LivenessOutcome.setupNeedsConnection:
        _finish(FaceFlowMessageKind.error, setupNeedsConnectionMessage);
      case LivenessOutcome.unsupportedDevice:
        _finish(FaceFlowMessageKind.unsupported, unsupportedDeviceMessage);
      case LivenessOutcome.notSupported:
        _finish(FaceFlowMessageKind.unsupported, notSupportedMessage);
      case LivenessOutcome.error:
        _finish(FaceFlowMessageKind.error, resultUnknownMessage);
    }
    await load(silent: true);
  }

  /// Withdraws consent: the account is no longer face verified, Snipfair
  /// removes the references it holds, and asks the provider to delete its
  /// record (that deletion is confirmed by the provider later).
  Future<bool> withdraw() async {
    if (state.busy) return false;
    emit(state.copyWith(withdrawing: true, clearMessage: true));
    final result = await _repository.withdrawFaceVerification();
    if (isClosed) return false;
    switch (result) {
      case Success(:final data):
        emit(
          state.copyWith(
            withdrawing: false,
            status: ProcessState.success(data),
          ),
        );
        return true;
      case Failure(:final error):
        emit(
          state.copyWith(
            withdrawing: false,
            message: FaceFlowMessage(
              FaceFlowMessageKind.error,
              DomainError.from(
                error,
                fallback: "We couldn't remove your face verification. "
                    'Please try again.',
              ).message,
            ),
          ),
        );
        return false;
    }
  }

  Future<LivenessRunResult> _capture(FaceVerificationSession session) async {
    try {
      return await _launcher.run(session).timeout(captureTimeout);
    } on TimeoutException {
      unawaited(_launcher.cancel());
      return const LivenessRunResult(LivenessOutcome.timeout);
    } catch (_) {
      return const LivenessRunResult(LivenessOutcome.error);
    }
  }

  Future<void> _complete(String reference, String? signedResult) async {
    emit(state.copyWith(phase: FaceFlowPhase.checking));
    final result = await _repository.completeFaceVerification(
      reference: reference,
      signedResult: signedResult,
    );
    if (isClosed) return;
    switch (result) {
      case Success(:final data):
        if (data.verified) {
          _finish(FaceFlowMessageKind.verified, verifiedMessage);
        } else {
          final reasonText = faceReasonText(data.reason);
          final text = reasonText == null
              ? notPassedMessage
              // A sandbox capture can never pass (Veris never verifies
              // sandbox results): "try again" advice would mislead.
              : data.reason == 'sandbox_result'
                  ? reasonText
                  : '$reasonText $notPassedMessage';
          _finish(
            FaceFlowMessageKind.notPassed,
            // Debug builds (local sandbox testing) also show the server's
            // reason code, e.g. provider_misconfigured. Never in release.
            showReasonCodes && data.reason != null
                ? '$text (test detail: ${data.reason})'
                : text,
          );
        }
      case Failure(:final error):
        _finish(
          FaceFlowMessageKind.error,
          DomainError.from(error, fallback: resultUnknownMessage).message,
        );
    }
  }

  void _finish(FaceFlowMessageKind kind, String text) {
    if (isClosed) return;
    emit(
      state.copyWith(
        phase: FaceFlowPhase.idle,
        message: FaceFlowMessage(kind, text),
      ),
    );
  }
}
