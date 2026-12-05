import 'package:flutter/foundation.dart';
import 'package:snip_fair/core/domain/entities/face_verification/face_verification.dart';
import 'package:snip_fair/features/account/face_verification/veris_liveness_launcher.dart';

/// What happened in the provider's camera flow, as the app saw it.
///
/// This is NEVER the verification result: after [completed] the app sends
/// the provider's signed result to the backend, which verifies it with the
/// provider server-side. Only the backend's answer can show "Face verified".
enum LivenessOutcome {
  /// The SDK finished the capture and reported success.
  completed,

  /// The SDK finished the capture and its on-device checks failed.
  failed,

  /// The user (or the app) cancelled.
  canceled,

  /// Camera permission was denied.
  cameraPermissionDenied,

  /// No network, or the provider could not be reached.
  networkError,

  /// The SDK could not confirm its license online yet (Veris
  /// `VerisInitGracePeriod`, e.g. first launch without internet). No capture
  /// was started.
  setupNeedsConnection,

  /// The device or OS version cannot run the provider's SDK.
  unsupportedDevice,

  /// Took too long.
  timeout,

  /// The provider refused to run (subscription inactive, license not
  /// confirmed online).
  providerUnavailable,

  /// Anything else the SDK reported as an error.
  error,

  /// This build of the app cannot run this session's provider.
  notSupported,
}

/// The outcome of one camera flow. [signedResult] (Veris) is passed to the
/// backend as-is: never decoded, trusted or logged here ([toString] hides it).
@immutable
class LivenessRunResult {
  const LivenessRunResult(this.outcome, {this.signedResult});

  final LivenessOutcome outcome;
  final String? signedResult;

  @override
  String toString() => 'LivenessRunResult(${outcome.name}, '
      'hasSignedResult: ${signedResult?.isNotEmpty ?? false})';
}

/// Runs the provider's camera flow for one session. The seam between the
/// face verification flow and the provider SDK, so the flow is tested with a
/// fake and the SDK can be swapped.
abstract class LivenessLauncher {
  /// Whether this build can run the provider's camera flow at all.
  bool get isSupported;

  /// Runs one check for [session]. Must not log the session's nonce, key or
  /// the signed result.
  Future<LivenessRunResult> run(FaceVerificationSession session);

  /// Stops a running check (timeout, screen closed), where the SDK allows.
  Future<void> cancel();
}

/// The launcher this build uses: Veris Capture ([VerisLivenessLauncher]).
const LivenessLauncher appLivenessLauncher = VerisLivenessLauncher();

/// A build without a provider SDK: reports [LivenessOutcome.notSupported]
/// without opening the camera, so no provider session is ever requested.
class SdkNotInstalledLivenessLauncher implements LivenessLauncher {
  const SdkNotInstalledLivenessLauncher();

  @override
  bool get isSupported => false;

  @override
  Future<LivenessRunResult> run(FaceVerificationSession session) async =>
      const LivenessRunResult(LivenessOutcome.notSupported);

  @override
  Future<void> cancel() async {}
}
