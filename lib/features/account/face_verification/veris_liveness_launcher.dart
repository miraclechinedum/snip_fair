import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show appFlavor;
import 'package:snip_fair/core/domain/entities/face_verification/face_verification.dart';
import 'package:snip_fair/features/account/face_verification/liveness_launcher.dart';
import 'package:veris_capture/veris_sdk.dart';
import 'package:veris_capture/veris_types.dart';

/// Veris Capture (`veris_capture` 1.3.0, https://docs.verisinfra.com/capture)
/// for ONE liveness check:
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

    try {
      final ready = _ready;
      if (ready == null ||
          ready.key != key ||
          ready.environment != environment) {
        final init = await VerisCapture.instance.initialise(
          config: VerisConfig(
            licenseKey: key,
            initNonce: initNonce,
            environment: environment,
          ),
        );
        switch (init) {
          case VerisInitReady():
            _ready = (key: key, environment: environment);
          case VerisInitGracePeriod():
            // The key has not been confirmed online (e.g. first launch
            // without internet): treated as offline. Capture would not start
            // and its result would be refused, so ask for a connection.
            _ready = null;
            return const LivenessRunResult(
              LivenessOutcome.setupNeedsConnection,
            );
          case VerisInitExpired():
            // The license has lapsed: the provider cannot run.
            _ready = null;
            return const LivenessRunResult(LivenessOutcome.providerUnavailable);
          case VerisInitError():
            _ready = null;
            return const LivenessRunResult(LivenessOutcome.networkError);
        }
      }

      final result = await VerisCapture.instance.startVerification(
        session: VerisSessionConfig(nonce: session.token),
      );
      switch (result) {
        case VerisSuccess(:final signedResult):
          return signedResult.isEmpty
              ? const LivenessRunResult(LivenessOutcome.error)
              : LivenessRunResult(
                  LivenessOutcome.completed,
                  signedResult: signedResult,
                );
        case VerisFailure():
          return const LivenessRunResult(LivenessOutcome.failed);
        case VerisCancelled():
          return const LivenessRunResult(LivenessOutcome.canceled);
        case VerisSubscriptionInactive():
          _ready = null;
          return const LivenessRunResult(LivenessOutcome.providerUnavailable);
        case VerisError():
          _ready = null;
          return const LivenessRunResult(LivenessOutcome.error);
      }
    } on Object {
      // MissingPluginException, a malformed platform answer, etc.: never a
      // pass, and never a crash.
      _ready = null;
      return const LivenessRunResult(LivenessOutcome.error);
    }
  }

  /// Veris has no API to stop a running capture; the backend closes the
  /// session, and the SDK releases the camera when its screen closes.
  @override
  Future<void> cancel() async {}
}
