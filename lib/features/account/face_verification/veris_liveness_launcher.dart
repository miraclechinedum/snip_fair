import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show appFlavor;
import 'package:snip_fair/core/domain/entities/face_verification/face_verification.dart';
import 'package:snip_fair/features/account/face_verification/face_capture_diagnostics.dart';
import 'package:snip_fair/features/account/face_verification/liveness_launcher.dart';
import 'package:veris_capture/veris_sdk.dart';
import 'package:veris_capture/veris_types.dart';

/// Veris Capture (`veris_capture` 1.4.0, https://docs.verisinfra.com/capture)
/// for ONE liveness check. The plugin carries both native SDKs (iOS:
/// VerisCaptureSDK.xcframework inside the plugin, no Podfile line; Android:
/// veris-capture-android, which needs Google Play services). 1.4.0 fixes the
/// 1.3.x defect that reported `hardware_backed: false` for an existing
/// Secure Enclave / Keystore key, which the backend refuses. The app never
/// rotated, flipped or mirrored anything: the face image is not used (step 3).
/// If the capture screen cannot be shown, the SDK returns error 5002, mapped to
/// [LivenessOutcome.cameraUnavailable]. From 1.4.0 iOS reports SDK errors as
/// `VerisFailure` (as Android always did), so a not-initialised failure (5003)
/// also makes the next check initialise again.
///
/// 1. `VerisCapture.instance.initialise(VerisConfig(licenseKey, initNonce,
///    environment))`, once per app run (again after a failure or when the
///    key/environment changes). The license key is injected at BUILD time
///    (`--dart-define=VERIS_LICENSE_KEY=…`, Veris Support): never committed,
///    never sent by the backend, never logged. Its prefix decides the SDK
///    environment (`veris_sandbox_` → sandbox, `veris_live_` → production),
///    which must equal the environment of the backend's session. The init
///    nonce comes from the backend with the session. A build without a key
///    cannot run the check (`isSupported` is false).
///    `VerisInitGracePeriod` (key never confirmed online, e.g. first launch
///    without internet) → [LivenessOutcome.setupNeedsConnection]: no capture.
/// 2. `startVerification(VerisSessionConfig(nonce))` with the session's
///    single-use nonce.
/// 3. `VerisSuccess` → [LivenessOutcome.completed] with its `signedResult`,
///    which the backend verifies with Veris. Nothing else from the result is
///    used: the scores are not trusted here, and the face image the SDK
///    returns (`faceImageBase64`) is never read, kept, logged or sent.
///
/// Liveness only: no face matching (Veris Compare is never used), no
/// enrolment. Android 7 (API 24)+ and iOS 15+, real devices.
/// The Veris license key, injected at build time:
/// `flutter build … --dart-define=VERIS_LICENSE_KEY=<key>` (or
/// `--dart-define-from-file=<git-ignored file>`). Empty in a build without it.
const String _buildLicenseKey = String.fromEnvironment('VERIS_LICENSE_KEY');

class VerisLivenessLauncher implements LivenessLauncher {
  const VerisLivenessLauncher({
    this.supportedOverride,
    this.licenseKeyOverride,
    this.flavorOverride,
  });

  /// Tests only: replaces the platform check.
  final bool? supportedOverride;

  /// Tests only: replaces the build-time license key.
  final String? licenseKeyOverride;

  /// Tests only: replaces the native flavor (`--flavor`).
  final String? flavorOverride;

  static const providerKey = 'veris';

  String get _licenseKey => (licenseKeyOverride ?? _buildLicenseKey).trim();

  /// `sandbox` | `production` from a Veris license key's prefix, else null.
  static String? environmentOfKey(String key) =>
      key.startsWith('veris_sandbox_')
          ? 'sandbox'
          : key.startsWith('veris_live_')
              ? 'production'
              : null;

  /// Whether a build of [flavor] may use [key]. A `production` build
  /// (`com.snipfair.app`) only ever runs with a live key: a sandbox key
  /// built into it by mistake turns face verification off instead of running
  /// sandbox captures that can never verify. Other flavors, and builds made
  /// without `--flavor`, accept either environment (the backend decides).
  static bool keyAllowedForFlavor(String key, String? flavor) {
    final environment = environmentOfKey(key);
    if (environment == null) return false;
    return flavor != 'production' || environment == 'production';
  }

  /// The key and environment the SDK is initialised with, when ready.
  static ({String key, VerisEnvironment environment})? _ready;

  @visibleForTesting
  static void resetForTesting() => _ready = null;

  @override
  bool get isSupported =>
      (supportedOverride ??
          (!kIsWeb && (Platform.isAndroid || Platform.isIOS))) &&
      keyAllowedForFlavor(_licenseKey, flavorOverride ?? appFlavor);

  @override
  Future<LivenessRunResult> run(FaceVerificationSession session) async {
    if (!isSupported || session.provider != providerKey) {
      return const LivenessRunResult(LivenessOutcome.notSupported);
    }
    final key = _licenseKey;
    final initNonce = session.initNonce;
    final environment = switch (session.environment) {
      'sandbox' => VerisEnvironment.sandbox,
      'production' => VerisEnvironment.production,
      _ => null,
    };
    if (initNonce == null ||
        initNonce.isEmpty ||
        session.token.isEmpty ||
        environment == null) {
      return const LivenessRunResult(LivenessOutcome.error);
    }
    // The build's key must belong to the backend's environment (a sandbox
    // build against a live backend, or the reverse, can never verify).
    if (environmentOfKey(key) != session.environment) {
      return const LivenessRunResult(LivenessOutcome.providerUnavailable);
    }

    var init = 'already_ready';
    var sdkResult = 'not_started';
    int? sdkErrorCode;
    Duration? captureDuration;
    // Strictness stays `medium`, what every 1.3.x build sent (the 1.3.x
    // bridges defaulted to it). From 1.4.0 an unset strictness means "the
    // plan's recommended one"; changing it is a separate, reviewed decision.
    // Veris honours it only on plans with advanced configuration.
    final sessionConfig = VerisSessionConfig(
      nonce: session.token,
      strictness: VerisStrictness.medium,
    );
    LivenessRunResult done(LivenessRunResult result) => result.withDiagnostics(
          LivenessRunDiagnostics(
            sdkInit: init,
            sdkResult: sdkResult,
            sdkErrorCode: sdkErrorCode,
            captureDuration: captureDuration,
            sessionSettings: {
              'strictness': sessionConfig.strictness?.name ?? 'plan_default',
              'max_retries': sessionConfig.maxRetries,
              'challenge_count': sessionConfig.proRandomChallengeCount,
              'enforce_challenge': sessionConfig.enforceChallenge,
            },
          ),
        );

    try {
      final ready = _ready;
      if (ready == null ||
          ready.key != key ||
          ready.environment != environment) {
        init = 'exception'; // until the SDK answers
        final result = await VerisCapture.instance.initialise(
          config: VerisConfig(
            licenseKey: key,
            initNonce: initNonce,
            environment: environment,
          ),
        );
        switch (result) {
          case VerisInitReady():
            init = 'ready';
            _ready = (key: key, environment: environment);
          case VerisInitGracePeriod():
            // The key has not been confirmed online (e.g. first launch
            // without internet): treated as offline. Capture would not start
            // and its result would be refused, so ask for a connection.
            init = 'grace_period';
            _ready = null;
            return done(
              const LivenessRunResult(LivenessOutcome.setupNeedsConnection),
            );
          case VerisInitExpired():
            // The license has lapsed: the provider cannot run.
            init = 'expired';
            _ready = null;
            return done(
              const LivenessRunResult(LivenessOutcome.providerUnavailable),
            );
          case VerisInitError():
            init = 'error';
            _ready = null;
            return done(const LivenessRunResult(LivenessOutcome.networkError));
        }
      }

      sdkResult = 'exception'; // until the SDK answers
      final watch = Stopwatch()..start();
      final result = await VerisCapture.instance.startVerification(
        session: sessionConfig,
      );
      captureDuration = watch.elapsed;
      switch (result) {
        case VerisSuccess(:final signedResult):
          sdkResult = 'success';
          return done(
            signedResult.isEmpty
                ? const LivenessRunResult(LivenessOutcome.error)
                : LivenessRunResult(
                    LivenessOutcome.completed,
                    signedResult: signedResult,
                  ),
          );
        case VerisFailure(:final errorCode):
          sdkResult = 'failure';
          sdkErrorCode = errorCode;
          // SDK not initialised: initialise again on the next check.
          if (errorCode == 5003) _ready = null;
          return done(resultForCode(errorCode));
        case VerisCancelled():
          sdkResult = 'cancelled';
          return done(const LivenessRunResult(LivenessOutcome.canceled));
        case VerisSubscriptionInactive():
          sdkResult = 'subscription_inactive';
          _ready = null;
          return done(
            const LivenessRunResult(LivenessOutcome.providerUnavailable),
          );
        case VerisError(:final code):
          sdkResult = 'error';
          _ready = null;
          sdkErrorCode = code;
          final mapped = resultForCode(code);
          // An SDK *error* is never a liveness verdict: an unknown or
          // liveness code here stays a plain error.
          return done(
            mapped.outcome == LivenessOutcome.failed
                ? const LivenessRunResult(LivenessOutcome.error)
                : mapped,
          );
      }
    } on Object {
      // MissingPluginException, a malformed platform answer, etc.: never a
      // pass, and never a crash.
      if (init != 'exception') sdkResult = 'exception';
      _ready = null;
      return done(const LivenessRunResult(LivenessOutcome.error));
    }
  }

  /// Maps a Veris error code (the same numbers on iOS and Android, Veris
  /// Capture 1.4.0) to what the app tells the user.
  ///
  /// Only a liveness or spoofing verdict (2xxx, 3xxx) or too many attempts
  /// (4001) is a failed check. Capture-condition codes (1xxx) mean the
  /// camera never got a usable view of the face: the user is told what to
  /// change. System codes (camera, permission, timeout, network) say so.
  /// Anything unknown is treated as a failed check: never better than that.
  @visibleForTesting
  static LivenessRunResult resultForCode(int code) {
    LivenessRunResult capture(FaceGuidance g) =>
        LivenessRunResult(LivenessOutcome.captureIncomplete, guidance: g);
    return switch (code) {
      1001 => capture(FaceGuidance.noFace),
      1002 => capture(FaceGuidance.multipleFaces),
      1003 => capture(FaceGuidance.tooClose),
      1004 => capture(FaceGuidance.tooFar),
      1005 => capture(FaceGuidance.poorLighting),
      1006 => capture(FaceGuidance.motion),
      1007 => capture(FaceGuidance.occluded),
      1008 || 1009 => capture(FaceGuidance.unclearImage),
      4002 => const LivenessRunResult(LivenessOutcome.timeout),
      4003 || 5003 => const LivenessRunResult(LivenessOutcome.error),
      5001 => const LivenessRunResult(LivenessOutcome.cameraPermissionDenied),
      5002 => const LivenessRunResult(LivenessOutcome.cameraUnavailable),
      5004 => const LivenessRunResult(LivenessOutcome.networkError),
      5005 => const LivenessRunResult(LivenessOutcome.providerUnavailable),
      // 2001-2004 liveness, 3001-3002 spoofing, 4001 too many attempts, and
      // anything not listed.
      _ => const LivenessRunResult(LivenessOutcome.failed),
    };
  }

  /// Veris has no API to stop a running capture; the backend closes the
  /// session, and the SDK releases the camera when its screen closes.
  @override
  Future<void> cancel() async {}
}
