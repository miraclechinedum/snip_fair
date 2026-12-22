import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/face_verification/face_verification.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/features/account/face_verification/cubit/face_verification_cubit.dart';
import 'package:snip_fair/features/account/face_verification/face_capture_diagnostics.dart';
import 'package:snip_fair/features/account/face_verification/liveness_launcher.dart';
import 'package:snip_fair/features/account/face_verification/veris_liveness_launcher.dart';
import 'package:snip_fair/features/account/face_verification/views/face_verification_screen.dart';

/// Diagnostics for the suspected iOS camera-orientation problem in
/// `veris_capture` 1.3.0, and the recovery around it: what is collected
/// (statuses, codes, timing, device model, OS), what never is (nonce, token,
/// key, signed result, scores, images), and the permission pre-check.
class _MockProfileRepository extends Mock implements ProfileRepository {}

class _FakeProbe implements FaceDeviceProbe {
  _FakeProbe({
    this.camera = CameraAuthorization.authorized,
    this.platform = 'ios',
  });

  CameraAuthorization camera;
  String platform;
  int settingsOpened = 0;

  @override
  Future<CameraAuthorization> cameraAuthorization() async => camera;

  @override
  Future<FaceDeviceFacts> facts() async => FaceDeviceFacts(
        platform: platform,
        osVersion: platform == 'ios' ? '18.1' : '14 (API 34)',
        deviceModel: platform == 'ios' ? 'iPhone15,2' : 'Google Pixel 8',
        appVersion: '1.0.32+35',
        interfaceOrientation: 'portrait',
      );

  @override
  Future<bool> openSettings() async {
    settingsOpened++;
    return true;
  }
}

class _FakeLauncher implements LivenessLauncher {
  _FakeLauncher(this.result);

  LivenessRunResult result;
  Completer<LivenessRunResult>? hold;
  int runs = 0;

  @override
  bool get isSupported => true;

  @override
  Future<LivenessRunResult> run(FaceVerificationSession session) {
    runs++;
    return hold?.future ?? Future.value(result);
  }

  @override
  Future<void> cancel() async {}
}

const _version = '2026-11-face-v2';
const _signed = 'eyJhbGciOiJFUzI1NiJ9.eyJub25jZSI6Im4ifQ.c2lnbmF0dXJl';
const _sandboxKey = 'veris_sandbox_pro_TESTKEYtestkeyTESTKEYtestkey0001';
const _session = FaceVerificationSession(
  reference: 'fv_0123456789abcdef0123456789abcdef',
  token: '1b4e28ba-2fa1-4d2e-883f-0016d3cca427',
  provider: 'veris',
  initNonce: '7c9e6679-7425-40de-944b-e07fc1f90ae7',
  environment: 'sandbox',
);

/// Values that must never appear in diagnostics.
const _secrets = [
  '1b4e28ba-2fa1-4d2e-883f-0016d3cca427', // session nonce / token
  '7c9e6679-7425-40de-944b-e07fc1f90ae7', // init nonce
  _sandboxKey,
  _signed,
  'SEVBRFNIT1Q=', // face image (base64)
  'fv_0123456789abcdef0123456789abcdef', // session reference
];

void _expectNoSecrets(String text) {
  for (final secret in _secrets) {
    expect(text, isNot(contains(secret)), reason: 'leaks $secret');
  }
  for (final word in ['score', 'image', 'nonce', 'token', 'license']) {
    expect(text.toLowerCase(), isNot(contains(word)), reason: word);
  }
}

LivenessRunResult _sdkTimeout() => const LivenessRunResult(
      LivenessOutcome.timeout,
      diagnostics: LivenessRunDiagnostics(
        sdkInit: 'ready',
        sdkResult: 'failure',
        sdkErrorCode: 4002,
        captureDuration: Duration(seconds: 60),
        sessionSettings: {'strictness': 'medium', 'max_retries': 3},
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the recorded SDK version is the one in pubspec.lock', () {
    final lock = File('pubspec.lock').readAsStringSync();
    final entry =
        RegExp(r'\n  veris_capture:\n(?:    .*\n)*?    version: "([^"]+)"')
            .firstMatch(lock);
    expect(entry?.group(1), verisCaptureVersion);
  });

  test('the recorded iOS SDK version is the one in ios/Podfile.lock', () {
    final lock = File('ios/Podfile.lock').readAsStringSync();
    // From 1.4.0 the iOS SDK ships inside the veris_capture pod.
    expect(
      RegExp(r'\n  - veris_capture \(([^)]+)\):\n').firstMatch(lock)?.group(1),
      verisIosSdkVersion,
    );
    // No second copy from the 1.3.x standalone pod (the 1.4.0 podspec stops
    // `pod install` if ios/Podfile still asks for it).
    expect(lock, isNot(contains('  - VerisCapture (')));
    expect(
      File('ios/Podfile').readAsStringSync(),
      isNot(contains("pod 'VerisCapture'")),
    );
  });

  test('diagnostics name the native SDK that ran on each platform', () {
    expect(verisNativeSdkVersion('ios'), '1.4.0');
    expect(verisNativeSdkVersion('android'), verisAndroidSdkVersion);
    expect(verisNativeSdkVersion('web'), isNull);
  });

  group('camera authorization', () {
    test('only an iOS refusal or restriction blocks a check', () {
      expect(CameraAuthorization.denied.blocksCapture, isTrue);
      expect(CameraAuthorization.restricted.blocksCapture, isTrue);
      for (final open in [
        CameraAuthorization.authorized,
        CameraAuthorization.notDetermined,
        CameraAuthorization.notGranted, // Android: may still be asked
        CameraAuthorization.unknown,
      ]) {
        expect(open.blocksCapture, isFalse, reason: open.name);
      }
    });

    test('channel answers parse; anything else is unknown', () {
      expect(CameraAuthorization.parse('denied'), CameraAuthorization.denied);
      expect(
        CameraAuthorization.parse('notGranted'),
        CameraAuthorization.notGranted,
      );
      expect(CameraAuthorization.parse(null), CameraAuthorization.unknown);
      expect(CameraAuthorization.parse(42), CameraAuthorization.unknown);
    });

    test('off-device the platform probe reads unknown and never throws',
        () async {
      const probe = PlatformFaceDeviceProbe();
      expect(await probe.cameraAuthorization(), CameraAuthorization.unknown);
      expect((await probe.facts()).platform, 'other');
      expect(await probe.openSettings(), isFalse);
    });
  });

  group('launcher diagnostics (real veris_capture Dart API)', () {
    const channel = MethodChannel('com.veris.capture/flutter');
    const launcher = VerisLivenessLauncher(
      supportedOverride: true,
      licenseKeyOverride: _sandboxKey,
    );
    late Object? Function(MethodCall call) native;

    setUp(() {
      VerisLivenessLauncher.resetForTesting();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        final answer = native(call);
        if (answer is PlatformException) throw answer;
        return answer;
      });
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    Map<String, Object?> ready() => {'status': 'ready', 'plan': 'sandbox'};

    test('the iOS symptom: SDK session timeout 4002 after init ready',
        () async {
      native = (call) => call.method == 'initialise'
          ? ready()
          : {
              'type': 'failure',
              'errorCode': 4002,
              'reason': 'The session timed out. Please start again.',
              'retryable': false,
            };

      final result = await launcher.run(_session);
      final d = result.diagnostics!;

      expect(result.outcome, LivenessOutcome.timeout);
      expect(d.sdkInit, 'ready');
      expect(d.sdkResult, 'failure');
      expect(d.sdkErrorCode, 4002);
      expect(d.captureDuration, isNotNull);
      expect(d.sessionSettings, {
        'strictness': 'medium',
        'max_retries': 3,
        'challenge_count': 2,
        'enforce_challenge': false,
      });
    });

    test('a second run reports the SDK as already initialised', () async {
      native = (call) =>
          call.method == 'initialise' ? ready() : {'type': 'cancelled'};

      await launcher.run(_session);
      final second = await launcher.run(_session);

      expect(second.diagnostics?.sdkInit, 'already_ready');
      expect(second.diagnostics?.sdkResult, 'cancelled');
      expect(second.diagnostics?.sdkErrorCode, isNull);
    });

    test('init refused: no capture, and it says so', () async {
      native = (call) => call.method == 'initialise'
          ? {'status': 'expired'}
          : throw StateError('must not capture');

      final d = (await launcher.run(_session)).diagnostics!;

      expect(d.sdkInit, 'expired');
      expect(d.sdkResult, 'not_started');
      expect(d.captureDuration, isNull);
    });

    test('a platform crash during capture is recorded with its SDK code',
        () async {
      native = (call) => call.method == 'initialise'
          ? ready()
          : PlatformException(code: 'NO_VC');

      final result = await launcher.run(_session);

      // veris_capture turns a PlatformException into VerisError 5003.
      expect(result.outcome, LivenessOutcome.error);
      expect(result.diagnostics?.sdkResult, 'error');
      expect(result.diagnostics?.sdkErrorCode, 5003);
    });

    test('a success carries no signed result, score or image in diagnostics',
        () async {
      native = (call) => call.method == 'initialise'
          ? ready()
          : {
              'type': 'success',
              'signedResult': _signed,
              'qualityScore': 0.91,
              'livenessScore': 0.87,
              'faceImageBase64': 'SEVBRFNIT1Q=',
            };

      final result = await launcher.run(_session);
      final text = FaceCaptureDiagnostics(
        startedAt: DateTime.utc(2026, 12, 7),
        device: const FaceDeviceFacts(platform: 'ios'),
        cameraAuthorization: CameraAuthorization.authorized,
        environment: _session.environment,
        run: result.diagnostics,
        outcome: result.outcome.name,
      ).toSupportText();

      expect(result.signedResult, _signed, reason: 'still sent to backend');
      expect(text, contains('sdk_result: success'));
      _expectNoSecrets(text);
    });
  });

  group('the flow', () {
    late _MockProfileRepository repo;

    setUp(() {
      repo = _MockProfileRepository();
      when(repo.getFaceVerification).thenAnswer(
        (_) async => const ApiResult.success(
          data: FaceVerificationStatus(
            status: FaceStatus.unverified,
            providerAvailable: true,
            canStart: true,
            consentVersion: _version,
          ),
        ),
      );
      when(
        () => repo.startFaceVerification(
          consentVersion: any(named: 'consentVersion'),
        ),
      ).thenAnswer((_) async => const ApiResult.success(data: _session));
      when(
        () => repo.cancelFaceVerification(
          reference: any(named: 'reference'),
          reason: any(named: 'reason'),
        ),
      ).thenAnswer(
        (_) async => const ApiResult.success(
          data: FaceVerificationResult(status: FaceStatus.failed),
        ),
      );
    });

    Future<FaceVerificationCubit> cubitWith(
      LivenessLauncher launcher,
      FaceDeviceProbe probe,
    ) async {
      final cubit = FaceVerificationCubit(
        repo,
        launcher: launcher,
        probe: probe,
        captureTimeout: const Duration(milliseconds: 50),
      );
      addTearDown(cubit.close);
      await cubit.load();
      return cubit;
    }

    for (final blocked in [
      CameraAuthorization.denied,
      CameraAuthorization.restricted,
    ]) {
      test(
          'camera ${blocked.name}: no provider session, not a failed check, '
          'settings offered', () async {
        final launcher = _FakeLauncher(
          const LivenessRunResult(LivenessOutcome.completed),
        );
        final probe = _FakeProbe(camera: blocked);
        final cubit = await cubitWith(launcher, probe);

        await cubit.verify(consented: true);

        verifyNever(
          () => repo.startFaceVerification(
            consentVersion: any(named: 'consentVersion'),
          ),
        );
        verifyNever(
          () => repo.cancelFaceVerification(
            reference: any(named: 'reference'),
            reason: any(named: 'reason'),
          ),
        );
        expect(launcher.runs, 0);
        expect(cubit.state.message?.kind, FaceFlowMessageKind.cameraPermission);
        expect(cubit.state.message?.kind, isNot(FaceFlowMessageKind.notPassed));
        expect(cubit.state.diagnostics?.outcome, 'camera_blocked');
        expect(
          cubit.state.diagnostics?.cameraAuthorization,
          blocked,
        );
        expect(cubit.state.verified, isFalse);

        await cubit.openSettings();
        expect(probe.settingsOpened, 1);
      });
    }

    for (final open in [
      CameraAuthorization.notDetermined,
      CameraAuthorization.notGranted,
      CameraAuthorization.unknown,
    ]) {
      test('camera ${open.name}: the check goes ahead (the SDK asks)',
          () async {
        final launcher = _FakeLauncher(
          const LivenessRunResult(LivenessOutcome.canceled),
        );
        final cubit = await cubitWith(launcher, _FakeProbe(camera: open));

        await cubit.verify(consented: true);

        expect(launcher.runs, 1);
      });
    }

    test(
        'SDK session timeouts are never liveness failures; the second in a '
        'row on iPhone mentions the known issue', () async {
      final launcher = _FakeLauncher(_sdkTimeout());
      final cubit = await cubitWith(launcher, _FakeProbe());

      await cubit.verify(consented: true);
      expect(cubit.state.message?.kind, FaceFlowMessageKind.timeout);
      expect(
        cubit.state.message?.text,
        isNot(contains(FaceVerificationCubit.iosKnownIssueNote)),
      );
      final first = cubit.state.diagnostics!;
      expect(first.sdkSessionTimedOut, isTrue);
      expect(first.consecutiveTimeouts, 1);
      expect(first.toJson()['sdk_error_code'], 4002);
      expect(first.toJson()['device_model'], 'iPhone15,2');
      expect(first.toJson()['os_version'], '18.1');
      expect(first.toJson()['interface_orientation'], 'portrait');
      expect(first.toJson()['veris_capture_version'], verisCaptureVersion);
      expect(first.toJson()['veris_native_sdk_version'], verisIosSdkVersion);

      await cubit.verify(consented: true);
      expect(
        cubit.state.message?.text,
        endsWith(FaceVerificationCubit.iosKnownIssueNote),
      );
      expect(cubit.state.diagnostics?.consecutiveTimeouts, 2);

      // Never recorded on the server as a liveness failure.
      verifyNever(
        () => repo.cancelFaceVerification(
          reference: any(named: 'reference'),
          reason: 'liveness_not_passed',
        ),
      );
      verifyNever(
        () => repo.completeFaceVerification(
          reference: any(named: 'reference'),
          signedResult: any(named: 'signedResult'),
        ),
      );

      // Any other outcome resets the count.
      launcher.result = const LivenessRunResult(LivenessOutcome.canceled);
      await cubit.verify(consented: true);
      launcher.result = _sdkTimeout();
      await cubit.verify(consented: true);
      expect(cubit.state.diagnostics?.consecutiveTimeouts, 1);
    });

    test('repeated timeouts on Android get no iPhone note', () async {
      final cubit = await cubitWith(
        _FakeLauncher(_sdkTimeout()),
        _FakeProbe(platform: 'android'),
      );

      await cubit.verify(consented: true);
      await cubit.verify(consented: true);

      expect(cubit.state.diagnostics?.consecutiveTimeouts, 2);
      expect(
        cubit.state.message?.text,
        FaceVerificationCubit.timeoutMessage,
      );
    });

    test('the app watchdog is recorded when the SDK never answers', () async {
      final launcher = _FakeLauncher(_sdkTimeout())..hold = Completer();
      final cubit = await cubitWith(launcher, _FakeProbe());

      await cubit.verify(consented: true);

      expect(cubit.state.message?.kind, FaceFlowMessageKind.timeout);
      expect(cubit.state.diagnostics?.appWatchdogFired, isTrue);
      expect(cubit.state.diagnostics?.run, isNull);
    });

    test(
        'a completed capture records the backend verdict, never the signed '
        'result', () async {
      when(
        () => repo.completeFaceVerification(
          reference: any(named: 'reference'),
          signedResult: any(named: 'signedResult'),
        ),
      ).thenAnswer(
        (_) async => const ApiResult.success(
          data: FaceVerificationResult(
            status: FaceStatus.failed,
            reason: 'liveness_not_passed',
          ),
        ),
      );
      final cubit = await cubitWith(
        _FakeLauncher(
          const LivenessRunResult(
            LivenessOutcome.completed,
            signedResult: _signed,
            diagnostics: LivenessRunDiagnostics(
              sdkInit: 'ready',
              sdkResult: 'success',
              captureDuration: Duration(seconds: 9),
            ),
          ),
        ),
        _FakeProbe(),
      );

      await cubit.verify(consented: true);

      final d = cubit.state.diagnostics!;
      expect(cubit.state.verified, isFalse);
      expect(d.backendVerdict, 'not_verified');
      expect(d.backendReason, 'liveness_not_passed');
      expect(d.environment, 'sandbox');
      _expectNoSecrets(d.toSupportText());
    });
  });

  group('screens', () {
    late _MockProfileRepository repo;
    late List<String> clipboard;

    setUp(() {
      repo = _MockProfileRepository();
      clipboard = [];
      when(repo.getFaceVerification).thenAnswer(
        (_) async => const ApiResult.success(
          data: FaceVerificationStatus(
            status: FaceStatus.unverified,
            providerAvailable: true,
            canStart: true,
            consentVersion: _version,
          ),
        ),
      );
      when(
        () => repo.startFaceVerification(
          consentVersion: any(named: 'consentVersion'),
        ),
      ).thenAnswer((_) async => const ApiResult.success(data: _session));
      when(
        () => repo.cancelFaceVerification(
          reference: any(named: 'reference'),
          reason: any(named: 'reason'),
        ),
      ).thenAnswer(
        (_) async => const ApiResult.success(
          data: FaceVerificationResult(status: FaceStatus.failed),
        ),
      );
    });

    Future<FaceVerificationCubit> pumpStatus(
      WidgetTester tester,
      LivenessLauncher launcher,
      FaceDeviceProbe probe,
    ) async {
      tester.view
        ..physicalSize = const Size(390, 844) * 3
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final cubit = FaceVerificationCubit(
        repo,
        launcher: launcher,
        probe: probe,
        captureTimeout: const Duration(minutes: 1),
      );
      addTearDown(cubit.close);
      await cubit.load();
      await cubit.verify(consented: true);
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider.value(
            value: cubit,
            child: const FaceVerificationScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return cubit;
    }

    testWidgets('a timeout offers diagnostics to copy, without secrets',
        (tester) async {
      await pumpStatus(tester, _FakeLauncher(_sdkTimeout()), _FakeProbe());

      await tester.tap(find.byKey(const Key('face-copy-diagnostics')));
      await tester.pumpAndSettle();

      expect(clipboard, hasLength(1));
      expect(clipboard.single, contains('sdk_error_code: 4002'));
      expect(clipboard.single, contains('device_model: iPhone15,2'));
      _expectNoSecrets(clipboard.single);
      expect(find.textContaining('no photos or face data'), findsOneWidget);
      expect(find.byKey(const Key('face-open-settings')), findsNothing);
    });

    testWidgets('a blocked camera offers Open Settings', (tester) async {
      final probe = _FakeProbe(camera: CameraAuthorization.denied);
      await pumpStatus(
        tester,
        _FakeLauncher(const LivenessRunResult(LivenessOutcome.completed)),
        probe,
      );

      expect(find.textContaining('Allow camera access'), findsOneWidget);
      await tester.tap(find.byKey(const Key('face-open-settings')));
      await tester.pump();
      expect(probe.settingsOpened, 1);
    });

    testWidgets('consent stays open after a blocked camera, to try again',
        (tester) async {
      tester.view
        ..physicalSize = const Size(390, 844) * 3
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final probe = _FakeProbe(camera: CameraAuthorization.denied);
      final cubit = FaceVerificationCubit(
        repo,
        launcher:
            _FakeLauncher(const LivenessRunResult(LivenessOutcome.canceled)),
        probe: probe,
      );
      addTearDown(cubit.close);
      await cubit.load();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => BlocProvider.value(
                    value: cubit,
                    child: const FaceConsentScreen(),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      Future<void> tapKey(String key) async {
        final target = find.byKey(Key(key));
        await tester.scrollUntilVisible(
          target,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tapKey('face-consent-checkbox');
      await tapKey('face-consent-continue');

      expect(find.byType(FaceConsentScreen), findsOneWidget);
      expect(
        find.textContaining('Allow camera access', skipOffstage: false),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('face-open-settings'), skipOffstage: false),
        findsOneWidget,
      );

      // Fixed in Settings: Try again runs the check.
      probe.camera = CameraAuthorization.authorized;
      await tapKey('face-consent-continue');
      verify(
        () => repo.startFaceVerification(
          consentVersion: any(named: 'consentVersion'),
        ),
      ).called(1);
    });
  });
}
