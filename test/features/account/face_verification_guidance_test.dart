import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/face_verification/face_verification.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/widgets/face_verified_badge.dart';
import 'package:snip_fair/features/account/face_verification/cubit/face_verification_cubit.dart';
import 'package:snip_fair/features/account/face_verification/liveness_launcher.dart';
import 'package:snip_fair/features/account/face_verification/views/face_verification_screen.dart';

/// Guidance, progress, timeouts and retry around the provider's camera flow.
///
/// The camera screen itself (oval, live instructions) is the provider SDK's
/// native screen: these tests cover what Snipfair shows before it opens,
/// while it runs, and after it ends, from the outcomes the SDK reports.
class _MockProfileRepository extends Mock implements ProfileRepository {}

class _FakeLauncher implements LivenessLauncher {
  _FakeLauncher(this.outcome, {this.guidance});

  LivenessOutcome outcome;
  FaceGuidance? guidance;
  final runs = <FaceVerificationSession>[];
  Completer<LivenessRunResult>? hold;
  int cancels = 0;

  @override
  bool get isSupported => true;

  @override
  Future<LivenessRunResult> run(FaceVerificationSession session) {
    runs.add(session);
    return hold?.future ??
        Future.value(
          LivenessRunResult(
            outcome,
            guidance: guidance,
            signedResult: outcome == LivenessOutcome.completed ? _signed : null,
          ),
        );
  }

  @override
  Future<void> cancel() async => cancels++;
}

const _version = '2026-11-face-v2';
const _signed = 'eyJhbGciOiJFUzI1NiJ9.eyJub25jZSI6Im4ifQ.c2lnbmF0dXJl';
const _session = FaceVerificationSession(
  reference: 'fv_0123456789abcdef0123456789abcdef',
  token: '1b4e28ba-2fa1-4d2e-883f-0016d3cca427',
  provider: 'veris',
  initNonce: '7c9e6679-7425-40de-944b-e07fc1f90ae7',
  environment: 'sandbox',
);

FaceVerificationStatus _status(FaceStatus status) => FaceVerificationStatus(
      status: status,
      verified: status == FaceStatus.verified,
      providerAvailable: true,
      canStart: status != FaceStatus.verified,
      canWithdraw: status != FaceStatus.unverified,
      consentVersion: _version,
    );

void main() {
  late _MockProfileRepository repo;
  late List<FaceVerificationStatus> statuses;

  Future<ApiResult<FaceVerificationResult>> anyComplete() =>
      repo.completeFaceVerification(
        reference: any(named: 'reference'),
        signedResult: any(named: 'signedResult'),
      );
  Future<ApiResult<FaceVerificationResult>> anyCancel() =>
      repo.cancelFaceVerification(
        reference: any(named: 'reference'),
        reason: any(named: 'reason'),
      );

  setUp(() {
    repo = _MockProfileRepository();
    statuses = [_status(FaceStatus.unverified)];
    when(repo.getFaceVerification).thenAnswer((_) async {
      final next = statuses.length > 1 ? statuses.removeAt(0) : statuses.first;
      return ApiResult.success(data: next);
    });
    when(
      () => repo.startFaceVerification(
        consentVersion: any(named: 'consentVersion'),
      ),
    ).thenAnswer((_) async => const ApiResult.success(data: _session));
    when(anyCancel).thenAnswer(
      (_) async => const ApiResult.success(
        data: FaceVerificationResult(status: FaceStatus.failed),
      ),
    );
  });

  void serverSays(FaceStatus status) {
    when(anyComplete).thenAnswer(
      (_) async => ApiResult.success(
        data: FaceVerificationResult(
          status: status,
          verified: status == FaceStatus.verified,
        ),
      ),
    );
  }

  Future<FaceVerificationCubit> loaded(
    LivenessLauncher launcher, {
    Duration captureTimeout = const Duration(milliseconds: 50),
  }) async {
    final cubit = FaceVerificationCubit(
      repo,
      launcher: launcher,
      captureTimeout: captureTimeout,
    );
    addTearDown(cubit.close);
    await cubit.load();
    return cubit;
  }

  group('positioning guidance from the provider detector', () {
    const expected = <FaceGuidance, String>{
      FaceGuidance.noFace: 'position your face inside the oval',
      FaceGuidance.multipleFaces: 'Only one person should be visible',
      FaceGuidance.tooClose: 'Move your phone slightly farther away',
      FaceGuidance.tooFar: 'Move your phone a little closer',
      FaceGuidance.poorLighting: 'Move to a brighter area',
      FaceGuidance.motion: 'Hold your phone steady',
      FaceGuidance.occluded: 'Remove sunglasses, masks or hats',
      FaceGuidance.unclearImage: 'Wipe the camera lens',
    };
    for (final MapEntry(key: guidance, value: text) in expected.entries) {
      test('${guidance.name}: says what to change; never a verdict request',
          () async {
        final cubit = await loaded(
          _FakeLauncher(LivenessOutcome.captureIncomplete, guidance: guidance),
        );

        await cubit.verify(consented: true);

        expect(cubit.state.message?.kind, FaceFlowMessageKind.positioning);
        expect(cubit.state.message?.text, contains(text));
        expect(cubit.state.message!.kind.retryable, isTrue);
        expect(cubit.state.verified, isFalse);
        expect(cubit.state.phase, FaceFlowPhase.idle);
        verifyNever(anyComplete);
        // Closed on the server, but NOT recorded as a liveness failure.
        verify(
          () => repo.cancelFaceVerification(reference: _session.reference),
        ).called(1);
        verifyNever(
          () => repo.cancelFaceVerification(
            reference: any(named: 'reference'),
            reason: 'liveness_not_passed',
          ),
        );
      });
    }

    test('only a liveness verdict is recorded as liveness_not_passed',
        () async {
      final cubit = await loaded(_FakeLauncher(LivenessOutcome.failed));

      await cubit.verify(consented: true);

      expect(cubit.state.message?.kind, FaceFlowMessageKind.notPassed);
      verify(
        () => repo.cancelFaceVerification(
          reference: _session.reference,
          reason: 'liveness_not_passed',
        ),
      ).called(1);
    });

    test('a camera that cannot be opened says so, and can be retried',
        () async {
      final cubit =
          await loaded(_FakeLauncher(LivenessOutcome.cameraUnavailable));

      await cubit.verify(consented: true);

      expect(
        cubit.state.message?.kind,
        FaceFlowMessageKind.cameraUnavailable,
      );
      expect(cubit.state.message?.text, contains("front camera couldn't"));
      expect(cubit.state.message!.kind.retryable, isTrue);
      verify(() => repo.cancelFaceVerification(reference: _session.reference))
          .called(1);
      verifyNever(anyComplete);
    });

    test('permission denied is not retryable in-app: settings are needed',
        () async {
      final cubit =
          await loaded(_FakeLauncher(LivenessOutcome.cameraPermissionDenied));

      await cubit.verify(consented: true);

      expect(cubit.state.message?.kind, FaceFlowMessageKind.cameraPermission);
      expect(cubit.state.message!.kind.retryable, isFalse);
      expect(cubit.state.message?.text, contains('phone settings'));
    });
  });

  group('timeouts and retry', () {
    test("the provider's own session timeout explains how to reposition",
        () async {
      final cubit = await loaded(_FakeLauncher(LivenessOutcome.timeout));

      await cubit.verify(consented: true);

      expect(cubit.state.message?.kind, FaceFlowMessageKind.timeout);
      expect(cubit.state.message?.text, contains('Hold your phone upright'));
      expect(cubit.state.message!.kind.showTips, isTrue);
      verify(() => repo.cancelFaceVerification(reference: _session.reference))
          .called(1);
      verifyNever(anyComplete);
    });

    test('a camera flow that never returns is stopped by the app watchdog',
        () async {
      final launcher = _FakeLauncher(LivenessOutcome.completed)
        ..hold = Completer();
      final cubit = await loaded(launcher);

      await cubit.verify(consented: true);

      expect(cubit.state.message?.kind, FaceFlowMessageKind.timeout);
      expect(cubit.state.phase, FaceFlowPhase.idle);
      expect(launcher.cancels, 1);
      verifyNever(anyComplete);
    });

    test('the default watchdog outlasts the provider session timeouts', () {
      final cubit = FaceVerificationCubit(repo);
      addTearDown(cubit.close);
      // Veris ends a session itself after 60 s (iOS) / 120 s (Android); the
      // app only steps in if the SDK never answers.
      expect(cubit.captureTimeout, greaterThan(const Duration(seconds: 120)));
    });

    test('retry after positioning guidance starts a fresh session', () async {
      final launcher = _FakeLauncher(
        LivenessOutcome.captureIncomplete,
        guidance: FaceGuidance.tooFar,
      );
      serverSays(FaceStatus.verified);
      final cubit = await loaded(launcher);

      await cubit.verify(consented: true);
      expect(cubit.state.message?.kind, FaceFlowMessageKind.positioning);

      launcher
        ..outcome = LivenessOutcome.completed
        ..guidance = null;
      statuses = [_status(FaceStatus.verified)];
      await cubit.verify(consented: true);

      expect(launcher.runs, hasLength(2));
      verify(
        () => repo.startFaceVerification(
          consentVersion: any(named: 'consentVersion'),
        ),
      ).called(2);
      expect(cubit.state.message?.kind, FaceFlowMessageKind.verified);
      expect(cubit.state.verified, isTrue);
    });
  });

  group('progress and no false success', () {
    test(
        'phases move prepare → capture → verify; the captured face is not '
        'verified until the backend says so', () async {
      final launcher = _FakeLauncher(LivenessOutcome.completed)
        ..hold = Completer();
      final verdict = Completer<ApiResult<FaceVerificationResult>>();
      when(anyComplete).thenAnswer((_) => verdict.future);
      statuses = [_status(FaceStatus.unverified), _status(FaceStatus.verified)];
      // A watchdog long enough not to fire during this test.
      final slow = FaceVerificationCubit(
        repo,
        launcher: launcher,
        captureTimeout: const Duration(minutes: 1),
      );
      addTearDown(slow.close);
      await slow.load();

      final done = slow.verify(consented: true);
      await pumpEventQueue();
      expect(slow.state.phase, FaceFlowPhase.capturing);
      expect(slow.state.progressText, contains('Follow the instructions'));
      expect(slow.state.verified, isFalse);

      launcher.hold!.complete(
        const LivenessRunResult(
          LivenessOutcome.completed,
          signedResult: _signed,
        ),
      );
      await pumpEventQueue();
      expect(slow.state.phase, FaceFlowPhase.checking);
      expect(slow.state.progressText, contains('Face captured'));
      expect(slow.state.progressText, contains('not verified until'));
      expect(slow.state.verified, isFalse, reason: 'capture ≠ verification');
      expect(slow.state.message, isNull);

      verdict.complete(
        const ApiResult.success(
          data: FaceVerificationResult(
            status: FaceStatus.verified,
            verified: true,
          ),
        ),
      );
      await done;
      expect(slow.state.phase, FaceFlowPhase.idle);
      expect(slow.state.progressText, isNull);
      expect(slow.state.verified, isTrue);
    });

    test('a second tap while a check runs never starts or submits again',
        () async {
      final launcher = _FakeLauncher(LivenessOutcome.completed)
        ..hold = Completer();
      serverSays(FaceStatus.verified);
      final cubit = FaceVerificationCubit(
        repo,
        launcher: launcher,
        captureTimeout: const Duration(minutes: 1),
      );
      addTearDown(cubit.close);
      await cubit.load();

      final first = cubit.verify(consented: true);
      await pumpEventQueue();
      await cubit.verify(consented: true);
      await cubit.verify(consented: true);
      launcher.hold!.complete(
        const LivenessRunResult(
          LivenessOutcome.completed,
          signedResult: _signed,
        ),
      );
      await first;

      expect(launcher.runs, hasLength(1));
      verify(
        () => repo.startFaceVerification(
          consentVersion: any(named: 'consentVersion'),
        ),
      ).called(1);
      verify(anyComplete).called(1);
    });

    test('a completed capture the backend rejects is never shown as success',
        () async {
      serverSays(FaceStatus.failed);
      final cubit = await loaded(_FakeLauncher(LivenessOutcome.completed));

      await cubit.verify(consented: true);

      expect(cubit.state.verified, isFalse);
      expect(cubit.state.message?.kind, FaceFlowMessageKind.notPassed);
    });
  });

  group('screens', () {
    Future<FaceVerificationCubit> pumpConsent(
      WidgetTester tester,
      _FakeLauncher launcher, {
      Size size = const Size(390, 844),
    }) async {
      tester.view
        ..physicalSize = size * 3
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final cubit = FaceVerificationCubit(
        repo,
        launcher: launcher,
        captureTimeout: const Duration(minutes: 1),
      );
      addTearDown(cubit.close);
      await cubit.load();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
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
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return cubit;
    }

    Future<void> tapKey(WidgetTester tester, String key) async {
      final target = find.byKey(Key(key));
      await tester.scrollUntilVisible(
        target,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
    }

    Future<void> agreeAndContinue(WidgetTester tester) async {
      await tapKey(tester, 'face-consent-checkbox');
      await tester.pump();
      await tapKey(tester, 'face-consent-continue');
    }

    testWidgets('tips are shown before the camera opens', (tester) async {
      await pumpConsent(tester, _FakeLauncher(LivenessOutcome.completed));

      expect(find.byKey(const Key('face-capture-tips'), skipOffstage: false),
          findsOneWidget,);
      for (final (_, tip) in FaceCaptureTips.tips) {
        expect(find.text(tip), findsOneWidget, reason: tip);
      }
    });

    testWidgets(
        'positioning guidance keeps the screen open with what to change, '
        'tips and Try again', (tester) async {
      final launcher = _FakeLauncher(
        LivenessOutcome.captureIncomplete,
        guidance: FaceGuidance.tooClose,
      );
      serverSays(FaceStatus.verified);
      await pumpConsent(tester, launcher);

      await agreeAndContinue(tester);
      await tester.pumpAndSettle();

      expect(find.byType(FaceConsentScreen), findsOneWidget, reason: 'stays');
      expect(
        find.textContaining('Move your phone slightly farther away',
            skipOffstage: false,),
        findsOneWidget,
      );
      expect(find.byKey(const Key('face-capture-tips'), skipOffstage: false),
          findsOneWidget,);
      expect(
        find.descendant(
          of: find.byKey(const Key('face-consent-continue'),
              skipOffstage: false,),
          matching: find.text('Try again', skipOffstage: false),
        ),
        findsOneWidget,
      );
      expect(find.byType(FaceVerifiedBadge), findsNothing);

      // Try again: a new check, and success closes the screen.
      launcher
        ..outcome = LivenessOutcome.completed
        ..guidance = null;
      statuses = [_status(FaceStatus.verified)];
      await tapKey(tester, 'face-consent-continue');
      await tester.pumpAndSettle();

      expect(launcher.runs, hasLength(2));
      expect(find.byType(FaceConsentScreen), findsNothing);
    });

    testWidgets('a cancelled check returns to where the user was',
        (tester) async {
      await pumpConsent(tester, _FakeLauncher(LivenessOutcome.canceled));

      await agreeAndContinue(tester);
      await tester.pumpAndSettle();

      expect(find.byType(FaceConsentScreen), findsNothing);
    });

    testWidgets('progress shows the step and never a verified state early',
        (tester) async {
      final launcher = _FakeLauncher(LivenessOutcome.completed)
        ..hold = Completer();
      final verdict = Completer<ApiResult<FaceVerificationResult>>();
      when(anyComplete).thenAnswer((_) => verdict.future);
      await pumpConsent(tester, launcher);

      await agreeAndContinue(tester);
      await tester.pump();
      await tester.pump();
      expect(
          find.byKey(const Key('face-consent-progress'), skipOffstage: false),
          findsOneWidget,);
      expect(
        tester
            .widget<Text>(
              find.byKey(
                const Key('face-flow-progress-text'),
                skipOffstage: false,
              ),
            )
            .data,
        contains('Follow the instructions on the camera screen'),
      );
      final semantics = tester.getSemantics(
          find.byKey(const Key('face-consent-progress'), skipOffstage: false),);
      expect(semantics.label, startsWith('Step 2 of 3: Capture.'));
      expect(semantics.flagsCollection.isLiveRegion, isTrue);

      launcher.hold!.complete(
        const LivenessRunResult(
          LivenessOutcome.completed,
          signedResult: _signed,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Face captured', skipOffstage: false),
          findsOneWidget,);
      expect(find.byType(FaceVerifiedBadge), findsNothing);
      expect(find.textContaining('Face verified.', skipOffstage: false),
          findsNothing,);

      verdict.complete(
        const ApiResult.success(
          data: FaceVerificationResult(
            status: FaceStatus.failed,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(FaceVerifiedBadge), findsNothing);
      expect(find.textContaining("The check didn't pass", skipOffstage: false),
          findsOneWidget,);
    });

    testWidgets('camera permission denied: explained on the status screen',
        (tester) async {
      tester.view
        ..physicalSize = const Size(390, 844) * 3
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final cubit = await loaded(
        _FakeLauncher(LivenessOutcome.cameraPermissionDenied),
      );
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

      expect(find.textContaining('Allow camera access', skipOffstage: false),
          findsOneWidget,);
      expect(find.byKey(const Key('face-capture-tips'), skipOffstage: false),
          findsNothing,);
      expect(find.byType(FaceVerifiedBadge), findsNothing);
    });

    for (final (name, size) in [
      ('small phone', const Size(320, 568)),
      ('large phone', const Size(430, 932)),
      ('phone landscape', const Size(844, 390)),
      ('tablet', const Size(1024, 1366)),
    ]) {
      testWidgets('$name: tips, guidance and progress lay out cleanly',
          (tester) async {
        final launcher = _FakeLauncher(
          LivenessOutcome.captureIncomplete,
          guidance: FaceGuidance.poorLighting,
        );
        final cubit = await pumpConsent(tester, launcher, size: size);

        await agreeAndContinue(tester);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final guidance =
            find.textContaining('Move to a brighter area', skipOffstage: false);
        await tester.scrollUntilVisible(
          guidance,
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(guidance, findsOneWidget);
        expect(tester.takeException(), isNull);

        // And while capturing.
        launcher.hold = Completer();
        await tapKey(tester, 'face-consent-continue');
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(cubit.state.phase, FaceFlowPhase.capturing);
        launcher.hold!.complete(
          const LivenessRunResult(LivenessOutcome.canceled),
        );
        await tester.pumpAndSettle();
      });
    }
  });
}
