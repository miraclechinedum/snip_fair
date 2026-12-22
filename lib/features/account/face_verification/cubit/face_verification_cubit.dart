import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/face_verification/face_verification.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/utils/base/process_state.dart';
import 'package:snip_fair/features/account/face_verification/face_capture_diagnostics.dart';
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
    FaceDeviceProbe probe = const PlatformFaceDeviceProbe(),
    this.captureTimeout = const Duration(minutes: 3),
    this.showReasonCodes = kDebugMode,
  })  : _launcher = launcher,
        _probe = probe,
        super(const FaceVerificationState());

  final ProfileRepository _repository;
  final LivenessLauncher _launcher;
  final FaceDeviceProbe _probe;

  /// Provider session timeouts in a row (reset by any other outcome).
  int _consecutiveTimeouts = 0;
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
      "The face check stopped because it couldn't see your face clearly in "
      'time. Hold your phone upright at eye level, keep your face inside '
      'the oval in good light, then try again.';

  /// Added after repeated timeouts on iPhone: an iOS camera-orientation
  /// problem in the provider's SDK is being investigated with Veris.
  static const iosKnownIssueNote =
      ' If this keeps happening on your iPhone, it may be a known camera '
      'problem we are fixing with our verification provider. Please try '
      'again later.';
  static const cameraUnavailableMessage =
      "The front camera couldn't be opened. Close any other app that may be "
      'using the camera, then try again.';

  /// What to change after the provider's camera could not get a usable view
  /// of the face (its detector's reason; see [FaceGuidance]).
  static String guidanceMessage(FaceGuidance? guidance) => switch (guidance) {
        FaceGuidance.noFace => "We couldn't see your face. Hold your phone "
            'upright at eye level and position your face inside the oval.',
        FaceGuidance.multipleFaces => 'Only one person should be visible. '
            "Make sure you're alone in the frame, then try again.",
        FaceGuidance.tooClose => 'You were too close to the camera. Move your '
            'phone slightly farther away, then try again.',
        FaceGuidance.tooFar => 'You were too far from the camera. Move your '
            'phone a little closer so your face fills the oval.',
        FaceGuidance.poorLighting => 'It was too dark to see your face '
            'clearly. Move to a brighter area, facing the light, then try '
            'again.',
        FaceGuidance.motion => 'The camera moved too much. Hold your phone '
            'steady with both hands and keep still when asked.',
        FaceGuidance.occluded => 'Something covered part of your face. Remove '
            'sunglasses, masks or hats and keep hair away from your face.',
        FaceGuidance.unclearImage || null => "The picture wasn't clear "
            'enough. Wipe the camera lens and try again in good, even light.',
      };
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

    emit(
      state.copyWith(
        phase: FaceFlowPhase.starting,
        clearMessage: true,
        clearDiagnostics: true,
      ),
    );
    final startedAt = DateTime.now();
    final total = Stopwatch()..start();
    final deviceFacts = _probe.facts();
    final camera = await _probe.cameraAuthorization();
    if (isClosed) return;
    FaceCaptureDiagnostics diagnostics({
      required String outcome,
      FaceVerificationSession? session,
      LivenessRunResult? run,
      bool watchdog = false,
      String? verdict,
      String? reason,
    }) =>
        FaceCaptureDiagnostics(
          startedAt: startedAt,
          device: _lastFacts,
          cameraAuthorization: camera,
          environment: session?.environment,
          run: run?.diagnostics,
          outcome: outcome,
          guidance: run?.guidance?.name,
          totalDuration: total.elapsed,
          appWatchdogFired: watchdog,
          backendVerdict: verdict,
          backendReason: reason,
          consecutiveTimeouts: _consecutiveTimeouts,
        );

    // iOS already refused the camera: no provider session is opened (it
    // could never capture) and this is not a failed face check.
    if (camera.blocksCapture) {
      _lastFacts = await deviceFacts;
      _finish(
        FaceFlowMessageKind.cameraPermission,
        cameraPermissionMessage,
        diagnostics: diagnostics(outcome: 'camera_blocked'),
      );
      return;
    }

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
        _lastFacts = await deviceFacts;
        _finish(
          FaceFlowMessageKind.error,
          mapped.message,
          diagnostics: diagnostics(outcome: 'session_not_started'),
        );
        await load(silent: true);
        return;
    }
    if (!session.isUsable) {
      _finish(FaceFlowMessageKind.error, resultUnknownMessage);
      return;
    }

    emit(state.copyWith(phase: FaceFlowPhase.capturing));
    final (run, watchdog) = await _capture(session);
    if (isClosed) return;
    _lastFacts = await deviceFacts;
    if (isClosed) return;
    final outcome = run.outcome;
    _consecutiveTimeouts =
        outcome == LivenessOutcome.timeout ? _consecutiveTimeouts + 1 : 0;
    FaceCaptureDiagnostics ended({String? verdict, String? reason}) =>
        diagnostics(
          outcome: outcome.name,
          session: session,
          run: run,
          watchdog: watchdog,
          verdict: verdict,
          reason: reason,
        );

    if (outcome != LivenessOutcome.completed) {
      // No result to verify: close the session now (its nonce can then never
      // be used). Best effort: the backend also closes abandoned sessions on
      // its own schedule. Only a liveness verdict from the provider is
      // recorded as `liveness_not_passed`; positioning, camera, permission
      // and timeout outcomes are not evidence about liveness and close the
      // session without that reason. Either way the attempt can only fail.
      await _repository.cancelFaceVerification(
        reference: session.reference,
        reason:
            outcome == LivenessOutcome.failed ? 'liveness_not_passed' : null,
      );
      if (isClosed) return;
    }

    void finishWith(FaceFlowMessageKind kind, String text) =>
        _finish(kind, text, diagnostics: ended());
    switch (outcome) {
      case LivenessOutcome.completed:
        // Whatever the SDK said, the backend decides (it verifies the signed
        // result with the provider).
        await _complete(session.reference, run.signedResult, ended);
      case LivenessOutcome.failed:
        finishWith(FaceFlowMessageKind.notPassed, notPassedMessage);
      case LivenessOutcome.captureIncomplete:
        finishWith(
          FaceFlowMessageKind.positioning,
          guidanceMessage(run.guidance),
        );
      case LivenessOutcome.cameraUnavailable:
        finishWith(
          FaceFlowMessageKind.cameraUnavailable,
          cameraUnavailableMessage,
        );
      case LivenessOutcome.providerUnavailable:
        finishWith(FaceFlowMessageKind.error, providerUnavailableMessage);
      case LivenessOutcome.canceled:
        finishWith(FaceFlowMessageKind.canceled, canceledMessage);
      case LivenessOutcome.cameraPermissionDenied:
        finishWith(
          FaceFlowMessageKind.cameraPermission,
          cameraPermissionMessage,
        );
      case LivenessOutcome.timeout:
        finishWith(
          FaceFlowMessageKind.timeout,
          _consecutiveTimeouts >= 2 && _lastFacts.platform == 'ios'
              ? '$timeoutMessage$iosKnownIssueNote'
              : timeoutMessage,
        );
      case LivenessOutcome.networkError:
        finishWith(FaceFlowMessageKind.error, networkMessage);
      case LivenessOutcome.setupNeedsConnection:
        finishWith(FaceFlowMessageKind.error, setupNeedsConnectionMessage);
      case LivenessOutcome.unsupportedDevice:
        finishWith(FaceFlowMessageKind.unsupported, unsupportedDeviceMessage);
      case LivenessOutcome.notSupported:
        finishWith(FaceFlowMessageKind.unsupported, notSupportedMessage);
      case LivenessOutcome.error:
        finishWith(FaceFlowMessageKind.error, resultUnknownMessage);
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

  /// The run, and whether the app's own watchdog had to stop it.
  Future<(LivenessRunResult, bool)> _capture(
    FaceVerificationSession session,
  ) async {
    try {
      return (await _launcher.run(session).timeout(captureTimeout), false);
    } on TimeoutException {
      unawaited(_launcher.cancel());
      return (const LivenessRunResult(LivenessOutcome.timeout), true);
    } catch (_) {
      return (const LivenessRunResult(LivenessOutcome.error), false);
    }
  }

  /// Device facts of the current attempt (read in parallel with the start).
  FaceDeviceFacts _lastFacts = const FaceDeviceFacts();

  /// Opens this app's page in the phone's Settings (camera permission).
  Future<bool> openSettings() => _probe.openSettings();

  Future<void> _complete(
    String reference,
    String? signedResult,
    FaceCaptureDiagnostics Function({String? verdict, String? reason}) ended,
  ) async {
    emit(state.copyWith(phase: FaceFlowPhase.checking));
    final result = await _repository.completeFaceVerification(
      reference: reference,
      signedResult: signedResult,
    );
    if (isClosed) return;
    switch (result) {
      case Success(:final data):
        if (data.verified) {
          _finish(
            FaceFlowMessageKind.verified,
            verifiedMessage,
            diagnostics: ended(verdict: 'verified'),
          );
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
            diagnostics: ended(verdict: 'not_verified', reason: data.reason),
          );
        }
      case Failure(:final error):
        _finish(
          FaceFlowMessageKind.error,
          DomainError.from(error, fallback: resultUnknownMessage).message,
          diagnostics: ended(verdict: 'error'),
        );
    }
  }

  void _finish(
    FaceFlowMessageKind kind,
    String text, {
    FaceCaptureDiagnostics? diagnostics,
  }) {
    if (isClosed) return;
    if (kDebugMode && diagnostics != null) {
      // Debug builds only; contains no nonce, token, key, result or image.
      debugPrint('[FACE] ${diagnostics.toJson()}');
    }
    emit(
      state.copyWith(
        phase: FaceFlowPhase.idle,
        message: FaceFlowMessage(kind, text),
        diagnostics: diagnostics,
      ),
    );
  }
}
