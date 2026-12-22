import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/core/domain/entities/face_verification/face_verification.dart';
import 'package:snip_fair/features/account/face_verification/liveness_launcher.dart';
import 'package:snip_fair/features/account/face_verification/veris_liveness_launcher.dart';

/// [VerisLivenessLauncher] against the real `veris_capture` Dart API, with
/// the native side played by the test (the plugin's method channel).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.veris.capture/flutter');
  const sandboxKey = 'veris_sandbox_pro_TESTKEYtestkeyTESTKEYtestkey0001';
  const liveKey = 'veris_live_scale_TESTKEYtestkeyTESTKEYtestkey00002';
  // The key is a BUILD-time value (--dart-define=VERIS_LICENSE_KEY), never
  // part of the backend's session.
  const launcher = VerisLivenessLauncher(
    supportedOverride: true,
    licenseKeyOverride: sandboxKey,
  );

  const session = FaceVerificationSession(
    reference: 'fv_0123456789abcdef0123456789abcdef',
    token: '1b4e28ba-2fa1-4d2e-883f-0016d3cca427',
    provider: 'veris',
    initNonce: '7c9e6679-7425-40de-944b-e07fc1f90ae7',
    environment: 'sandbox',
  );
  const signed = 'eyJhbGciOiJFUzI1NiJ9.eyJub25jZSI6Im4ifQ.c2lnbmF0dXJl';

  late List<MethodCall> calls;
  late Object? Function(MethodCall call) native;

  Map<String, Object?> ready() => {'status': 'ready', 'plan': 'sandbox'};

  setUp(() {
    VerisLivenessLauncher.resetForTesting();
    calls = [];
    native = (call) => switch (call.method) {
          'initialise' => ready(),
          'startVerification' => {
              'type': 'success',
              'signedResult': signed,
              'qualityScore': 0.9,
              'livenessScore': 0.8,
              'faceImageBase64': 'SEVBRFNIT1Q=',
            },
          _ => null,
        };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      final answer = native(call);
      if (answer is PlatformException) throw answer;
      return answer;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Map<Object?, Object?> argsOf(String method) =>
      calls.firstWhere((c) => c.method == method).arguments
          as Map<Object?, Object?>;

  test('a success hands back only the signed result, for the backend',
      () async {
    final result = await launcher.run(session);

    expect(result.outcome, LivenessOutcome.completed);
    expect(result.signedResult, signed);
    expect(result.toString(), isNot(contains(signed)));
    expect(calls.map((c) => c.method), ['initialise', 'startVerification']);
    // The build's key and the backend's launch values go to the SDK unchanged.
    expect(argsOf('initialise')['licenseKey'], sandboxKey);
    expect(argsOf('initialise')['initNonce'], session.initNonce);
    expect(argsOf('initialise')['environment'], 'sandbox');
    expect(argsOf('startVerification')['nonce'], session.token);
  });

  test('a production session initialises the SDK for production', () async {
    const production = FaceVerificationSession(
      reference: 'fv_x',
      token: '1b4e28ba-2fa1-4d2e-883f-0016d3cca427',
      provider: 'veris',
      initNonce: '7c9e6679-7425-40de-944b-e07fc1f90ae7',
      environment: 'production',
    );
    const liveBuild = VerisLivenessLauncher(
      supportedOverride: true,
      licenseKeyOverride: liveKey,
    );
    await liveBuild.run(production);
    expect(argsOf('initialise')['licenseKey'], liveKey);
    expect(argsOf('initialise')['environment'], 'production');
  });

  test('initialises once, and again when the key or environment changes',
      () async {
    await launcher.run(session);
    await launcher.run(session);
    expect(calls.where((c) => c.method == 'initialise'), hasLength(1));
    expect(calls.where((c) => c.method == 'startVerification'), hasLength(2));

    const otherKey = VerisLivenessLauncher(
      supportedOverride: true,
      licenseKeyOverride: 'veris_sandbox_pro_TESTKEYtestkeyTESTKEYtestkey0003',
    );
    await otherKey.run(session);
    expect(calls.where((c) => c.method == 'initialise'), hasLength(2));
  });

  final cases = <String, (Object?, LivenessOutcome)>{
    'liveness failed': (
      {'type': 'failure', 'errorCode': 3001, 'reason': 'x', 'retryable': true},
      LivenessOutcome.failed,
    ),
    'cancelled': ({'type': 'cancelled'}, LivenessOutcome.canceled),
    'subscription inactive': (
      {'type': 'subscriptionInactive', 'message': 'x'},
      LivenessOutcome.providerUnavailable,
    ),
    'SDK error': (
      {'type': 'error', 'errorCode': 9999, 'message': 'x'},
      LivenessOutcome.error,
    ),
    'SDK error: camera permission denied': (
      {'type': 'error', 'errorCode': 5001, 'message': 'x'},
      LivenessOutcome.cameraPermissionDenied,
    ),
    'SDK error with a liveness code is still only an error': (
      {'type': 'error', 'errorCode': 2001, 'message': 'x'},
      LivenessOutcome.error,
    ),
    'platform exception': (
      PlatformException(code: 'SESSION_ACTIVE'),
      LivenessOutcome.error,
    ),
    'success without a signed result': (
      {'type': 'success', 'qualityScore': 0.9},
      LivenessOutcome.error,
    ),
    'empty signed result': (
      {'type': 'success', 'signedResult': ''},
      LivenessOutcome.error,
    ),
  };
  for (final MapEntry(key: name, value: (answer, outcome)) in cases.entries) {
    test('$name → ${outcome.name}, never a signed result', () async {
      native = (call) => call.method == 'initialise' ? ready() : answer;

      final result = await launcher.run(session);

      expect(result.outcome, outcome);
      expect(result.signedResult, isNull);
    });
  }

  group('failure codes (identical on iOS and Android)', () {
    Map<String, Object?> failure(int code) => {
          'type': 'failure',
          'errorCode': code,
          'reason': 'x',
          'retryable': true,
        };

    // The provider detector's own reasons: the camera never got a usable
    // view of the face. Guidance, not a liveness verdict.
    const positioning = <int, FaceGuidance>{
      1001: FaceGuidance.noFace,
      1002: FaceGuidance.multipleFaces,
      1003: FaceGuidance.tooClose,
      1004: FaceGuidance.tooFar,
      1005: FaceGuidance.poorLighting,
      1006: FaceGuidance.motion,
      1007: FaceGuidance.occluded,
      1008: FaceGuidance.unclearImage,
      1009: FaceGuidance.unclearImage,
    };
    for (final MapEntry(key: code, value: guidance) in positioning.entries) {
      test('$code → capture incomplete (${guidance.name})', () async {
        native = (call) =>
            call.method == 'initialise' ? ready() : failure(code);

        final result = await launcher.run(session);

        expect(result.outcome, LivenessOutcome.captureIncomplete);
        expect(result.guidance, guidance);
        expect(result.signedResult, isNull);
      });
    }

    // Liveness, spoofing and too many attempts stay a FAILED check, and so
    // does anything unknown: never better than failed.
    for (final code in [2001, 2002, 2003, 2004, 3001, 3002, 4001, 0, 7777]) {
      test('$code → failed, no guidance, no signed result', () async {
        native = (call) =>
            call.method == 'initialise' ? ready() : failure(code);

        final result = await launcher.run(session);

        expect(result.outcome, LivenessOutcome.failed);
        expect(result.guidance, isNull);
        expect(result.signedResult, isNull);
      });
    }

    const system = <int, LivenessOutcome>{
      4002: LivenessOutcome.timeout,
      4003: LivenessOutcome.error,
      5001: LivenessOutcome.cameraPermissionDenied,
      5002: LivenessOutcome.cameraUnavailable,
      5003: LivenessOutcome.error,
      5004: LivenessOutcome.networkError,
      5005: LivenessOutcome.providerUnavailable,
    };
    for (final MapEntry(key: code, value: outcome) in system.entries) {
      test('$code → ${outcome.name}', () async {
        native = (call) =>
            call.method == 'initialise' ? ready() : failure(code);

        final result = await launcher.run(session);

        expect(result.outcome, outcome);
        expect(result.signedResult, isNull);
      });
    }

    test('the guidance is visible in toString, the signed result never',
        () {
      const r = LivenessRunResult(
        LivenessOutcome.captureIncomplete,
        guidance: FaceGuidance.tooFar,
      );
      expect(r.toString(), contains('tooFar'));
    });
  });

  for (final (init, outcome) in [
    (
      {'status': 'gracePeriod', 'plan': ''},
      LivenessOutcome.setupNeedsConnection
    ),
    ({'status': 'expired'}, LivenessOutcome.providerUnavailable),
    ({'status': 'error', 'message': 'x'}, LivenessOutcome.networkError),
  ]) {
    test('init ${init['status']}: no capture is started', () async {
      native = (call) => call.method == 'initialise' ? init : null;

      final result = await launcher.run(session);

      expect(result.outcome, outcome);
      expect(calls.map((c) => c.method), ['initialise']);
    });
  }

  test('after an SDK error the next check initialises again', () async {
    native = (call) => call.method == 'initialise'
        ? ready()
        : {'type': 'error', 'errorCode': 5003, 'message': 'x'};
    await launcher.run(session);
    await launcher.run(session);
    expect(calls.where((c) => c.method == 'initialise'), hasLength(2));
  });

  // veris_capture 1.4.0: iOS reports SDK errors in the Android "failure"
  // shape, with a machine-readable reasonCode.
  test('after a not-initialised failure (5003) the next check initialises '
      'again', () async {
    native = (call) => call.method == 'initialise'
        ? ready()
        : {
            'type': 'failure',
            'errorCode': 5003,
            'reasonCode': 'SDK_NOT_INITIALISED',
            'reason': 'x',
            'retryable': false,
          };
    final first = await launcher.run(session);
    await launcher.run(session);
    expect(first.outcome, LivenessOutcome.error);
    expect(calls.where((c) => c.method == 'initialise'), hasLength(2));
  });

  test('after any other failure the SDK stays initialised', () async {
    native = (call) => call.method == 'initialise'
        ? ready()
        : {
            'type': 'failure',
            'errorCode': 3001,
            'reasonCode': 'SPOOF_DETECTED',
            'reason': 'x',
            'retryable': true,
          };
    final first = await launcher.run(session);
    await launcher.run(session);
    expect(first.outcome, LivenessOutcome.failed);
    expect(first.signedResult, isNull);
    expect(calls.where((c) => c.method == 'initialise'), hasLength(1));
  });

  test('the capture is asked for at medium strictness, as with 1.3.x',
      () async {
    await launcher.run(session);
    expect(argsOf('startVerification')['strictness'], 'medium');
  });

  test('another provider, or missing launch values: nothing runs', () async {
    const iproov = FaceVerificationSession(
      reference: 'fv_x',
      token: 't',
      provider: 'iproov',
      sdkUrl: 'wss://x',
    );
    expect(
      (await launcher.run(iproov)).outcome,
      LivenessOutcome.notSupported,
    );
    for (final broken in [
      // No session nonce.
      const FaceVerificationSession(
        reference: 'fv_x',
        token: '',
        provider: 'veris',
        initNonce: '7c9e6679-7425-40de-944b-e07fc1f90ae7',
        environment: 'sandbox',
      ),
      const FaceVerificationSession(
        reference: 'fv_x',
        token: '1b4e28ba-2fa1-4d2e-883f-0016d3cca427',
        provider: 'veris',
        environment: 'sandbox',
      ),
      const FaceVerificationSession(
        reference: 'fv_x',
        token: '1b4e28ba-2fa1-4d2e-883f-0016d3cca427',
        provider: 'veris',
        initNonce: '7c9e6679-7425-40de-944b-e07fc1f90ae7',
        environment: 'staging',
      ),
    ]) {
      expect((await launcher.run(broken)).outcome, LivenessOutcome.error);
    }
    expect(calls, isEmpty);
  });

  test('a build without a Veris key cannot run the check', () async {
    for (final key in ['', '   ', 'sk_live_not_a_veris_key']) {
      final noKey = VerisLivenessLauncher(
        supportedOverride: true,
        licenseKeyOverride: key,
      );
      expect(noKey.isSupported, isFalse, reason: key);
      expect((await noKey.run(session)).outcome, LivenessOutcome.notSupported);
    }
    expect(calls, isEmpty);
  });

  test('a key from another environment than the session: no capture',
      () async {
    const liveBuild = VerisLivenessLauncher(
      supportedOverride: true,
      licenseKeyOverride: liveKey,
    );
    // Sandbox session (backend has a sandbox key) on a live-key build.
    expect(
      (await liveBuild.run(session)).outcome,
      LivenessOutcome.providerUnavailable,
    );
    expect(calls, isEmpty);
  });

  test('an unsupported platform never touches the SDK', () async {
    const unsupported = VerisLivenessLauncher(
      supportedOverride: false,
      licenseKeyOverride: sandboxKey,
    );
    expect(unsupported.isSupported, isFalse);
    expect(
      (await unsupported.run(session)).outcome,
      LivenessOutcome.notSupported,
    );
    expect(calls, isEmpty);
  });

  test('a production build runs only with a live key', () async {
    const launchKey = 'veris_live_launch_TESTKEYtestkeyTESTKEYtestkey0004';
    for (final (key, flavor, allowed) in [
      (launchKey, 'production', true),
      (liveKey, 'production', true),
      (sandboxKey, 'production', false),
      ('veris_sandbox_live_launch_TESTKEY', 'production', false),
      ('', 'production', false),
      (sandboxKey, 'development', true),
      (sandboxKey, 'staging', true),
      (launchKey, 'development', true),
      (sandboxKey, null, true),
    ]) {
      final build = VerisLivenessLauncher(
        supportedOverride: true,
        licenseKeyOverride: key,
        flavorOverride: flavor,
      );
      expect(build.isSupported, allowed, reason: '$flavor build, key $key');
    }

    // A production build holding a sandbox key never starts a capture.
    const misbuilt = VerisLivenessLauncher(
      supportedOverride: true,
      licenseKeyOverride: sandboxKey,
      flavorOverride: 'production',
    );
    expect((await misbuilt.run(session)).outcome, LivenessOutcome.notSupported);
    expect(calls, isEmpty);
  });

  test('a production Launch-plan build captures with passive liveness',
      () async {
    const production = VerisLivenessLauncher(
      supportedOverride: true,
      licenseKeyOverride: 'veris_live_launch_TESTKEYtestkeyTESTKEYtestkey0004',
      flavorOverride: 'production',
    );
    native = (call) => switch (call.method) {
          'initialise' => {'status': 'ready', 'plan': 'launch'},
          'startVerification' => {
              'type': 'success',
              'signedResult': signed,
              'qualityScore': 0.9,
              'livenessScore': 0.8,
            },
          _ => null,
        };
    final result = await production.run(
      const FaceVerificationSession(
        reference: 'fv_0123456789abcdef0123456789abcdef',
        token: '1b4e28ba-2fa1-4d2e-883f-0016d3cca427',
        provider: 'veris',
        initNonce: '7c9e6679-7425-40de-944b-e07fc1f90ae7',
        environment: 'production',
      ),
    );

    expect(result.outcome, LivenessOutcome.completed);
    expect(result.signedResult, signed);
    expect(argsOf('initialise')['environment'], 'production');
    expect(
      argsOf('startVerification')['nonce'],
      '1b4e28ba-2fa1-4d2e-883f-0016d3cca427',
    );
    // The SDK's defaults: no forced active challenge. The challenge settings
    // are Pro/Enterprise only and ignored on Launch (passive liveness).
    expect(argsOf('startVerification')['enforceChallenge'], isFalse);
  });
}
