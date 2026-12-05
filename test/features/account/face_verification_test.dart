import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/models/server_error.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/face_verification/face_verification.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/widgets/face_verified_badge.dart';
import 'package:snip_fair/core/presentation/widgets/verified_badge.dart';
import 'package:snip_fair/features/account/face_verification/cubit/face_verification_cubit.dart';
import 'package:snip_fair/features/account/face_verification/liveness_launcher.dart';
import 'package:snip_fair/features/account/face_verification/veris_liveness_launcher.dart';
import 'package:snip_fair/features/account/face_verification/views/face_verification_required_dialog.dart';
import 'package:snip_fair/features/account/face_verification/views/face_verification_screen.dart';

class _MockProfileRepository extends Mock implements ProfileRepository {}

/// The provider SDK, played by the test. A completed capture hands back
/// [_signed], as the Veris SDK hands back its signedResult.
class _FakeLauncher implements LivenessLauncher {
  _FakeLauncher(this.outcome);

  LivenessOutcome outcome;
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
            signedResult:
                outcome == LivenessOutcome.completed ? _signed : null,
          ),
        );
  }

  @override
  Future<void> cancel() async => cancels++;
}

const _version = '2026-11-face-v2';

/// What the SDK would return: opaque to the app, verified by the backend.
const _signed = 'eyJhbGciOiJFUzI1NiJ9.eyJub25jZSI6Im4ifQ.c2lnbmF0dXJl';

FaceVerificationStatus _status(
  FaceStatus status, {
  bool available = true,
  String? reason,
  bool? canWithdraw,
}) =>
    FaceVerificationStatus(
      status: status,
      verified: status == FaceStatus.verified,
      providerAvailable: available,
      canStart: available && status != FaceStatus.verified,
      canWithdraw: canWithdraw ?? status != FaceStatus.unverified,
      consentVersion: _version,
      reason: reason,
    );

const _session = FaceVerificationSession(
  reference: 'fv_0123456789abcdef0123456789abcdef',
  token: '1b4e28ba-2fa1-4d2e-883f-0016d3cca427',
  provider: 'veris',
  initNonce: '7c9e6679-7425-40de-944b-e07fc1f90ae7',
  environment: 'sandbox',
);

const _staleKey = 'veris_sandbox_pro_TESTKEYtestkeyTESTKEYtestkey0001';

ApiResult<T> _fail<T>(int status, String? code, [String message = 'Refused']) =>
    ApiResult.failure(
      error: RemoteException.serverError(
        status,
        ServerError(message: message),
        code: code,
        responseBody: {'code': code},
      ),
    );

void main() {
  late _MockProfileRepository repo;
  late List<FaceVerificationStatus> statuses;

  // Any complete / cancel call, whatever its body.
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
    // Each GET returns the next queued status (the last one repeats).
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

  void serverSays(FaceStatus status, {String? reason}) {
    when(anyComplete).thenAnswer(
      (_) async => ApiResult.success(
        data: FaceVerificationResult(
          status: status,
          verified: status == FaceStatus.verified,
          reason: reason,
        ),
      ),
    );
  }

  Future<FaceVerificationCubit> loaded(LivenessLauncher launcher) async {
    final cubit = FaceVerificationCubit(
      repo,
      launcher: launcher,
      captureTimeout: const Duration(milliseconds: 50),
    );
    addTearDown(cubit.close);
    await cubit.load();
    return cubit;
  }

  group('entity parsing', () {
    test('verified needs both the status and the flag from the backend', () {
      expect(
        FaceVerificationStatus.fromJson(const {
          'data': {'status': 'verified', 'verified': true},
        }).verified,
        isTrue,
      );
      expect(
        FaceVerificationStatus.fromJson(const {
          'data': {'status': 'pending', 'verified': true},
        }).verified,
        isFalse,
      );
      expect(
        FaceVerificationStatus.fromJson(const {
          'data': {'status': 'verified'},
        }).verified,
        isFalse,
      );
    });

    test('the session never prints its nonce, init nonce or key', () {
      final session = FaceVerificationSession.fromJson({
        'data': {
          'reference': _session.reference,
          'provider': 'veris',
          'token': _session.token,
          'init_nonce': _session.initNonce,
          // An old backend may still send a key: it is ignored, never kept.
          'sdk_key': _staleKey,
          'environment': 'sandbox',
          'sdk_url': null,
        },
      });
      expect(session.token, _session.token);
      expect(session.initNonce, _session.initNonce);
      expect(session.environment, 'sandbox');
      final printed = session.toString();
      expect(printed, isNot(contains(_session.token)));
      expect(printed, isNot(contains(_session.initNonce)));
      expect(printed, isNot(contains(_staleKey)));
    });

    test('a run result never prints the signed result', () {
      const run = LivenessRunResult(
        LivenessOutcome.completed,
        signedResult: _signed,
      );
      expect(run.toString(), isNot(contains(_signed)));
    });
  });

  group('the verify flow', () {
    test('needs consent: nothing starts without it', () async {
      final launcher = _FakeLauncher(LivenessOutcome.completed);
      final cubit = await loaded(launcher);

      await cubit.verify(consented: false);

      verifyNever(
        () => repo.startFaceVerification(
          consentVersion: any(named: 'consentVersion'),
        ),
      );
      expect(launcher.runs, isEmpty);
    });

    test('without the SDK in this build no provider session is requested',
        () async {
      final cubit = await loaded(const SdkNotInstalledLivenessLauncher());

      await cubit.verify(consented: true);

      verifyNever(
        () => repo.startFaceVerification(
          consentVersion: any(named: 'consentVersion'),
        ),
      );
      expect(cubit.state.message?.kind, FaceFlowMessageKind.unsupported);
      expect(cubit.state.verified, isFalse);
    });

    test(
        'success: loading phases, the backend validates, the status is '
        're-read and only then verified', () async {
      final launcher = _FakeLauncher(LivenessOutcome.completed);
      serverSays(FaceStatus.verified);
      statuses = [
        _status(FaceStatus.unverified),
        _status(FaceStatus.verified),
      ];
      final cubit = await loaded(launcher);
      final phases = <FaceFlowPhase>[];
      final sub = cubit.stream.listen((s) => phases.add(s.phase));

      await cubit.verify(consented: true);
      await sub.cancel();

      verify(() => repo.startFaceVerification(consentVersion: _version))
          .called(1);
      expect(launcher.runs.single, same(_session));
      // The SDK's signed result goes to the backend as-is.
      verify(
        () => repo.completeFaceVerification(
          reference: _session.reference,
          signedResult: _signed,
        ),
      ).called(1);
      verifyNever(
        anyCancel,
      );
      expect(
        phases,
        containsAllInOrder([
          FaceFlowPhase.starting,
          FaceFlowPhase.capturing,
          FaceFlowPhase.checking,
          FaceFlowPhase.idle,
        ]),
      );
      expect(cubit.state.message?.kind, FaceFlowMessageKind.verified);
      expect(cubit.state.verified, isTrue);
    });

    test("the SDK's success is not enough: the backend's failure wins",
        () async {
      final launcher = _FakeLauncher(LivenessOutcome.completed);
      serverSays(FaceStatus.failed, reason: 'liveness_not_passed');
      statuses = [
        _status(FaceStatus.unverified),
        _status(FaceStatus.failed, reason: 'liveness_not_passed'),
      ];
      final cubit = await loaded(launcher);

      await cubit.verify(consented: true);

      expect(cubit.state.message?.kind, FaceFlowMessageKind.notPassed);
      expect(cubit.state.verified, isFalse);
    });

    test(
        'a result the backend rejects stays unverified; the reason code is '
        'shown only in test (debug) builds', () async {
      serverSays(FaceStatus.failed, reason: 'provider_misconfigured');
      for (final show in [true, false]) {
        final cubit = FaceVerificationCubit(
          repo,
          launcher: _FakeLauncher(LivenessOutcome.completed),
          showReasonCodes: show,
        );
        addTearDown(cubit.close);
        await cubit.load();

        await cubit.verify(consented: true);

        expect(cubit.state.verified, isFalse);
        expect(cubit.state.message?.kind, FaceFlowMessageKind.notPassed);
        expect(
          cubit.state.message?.text,
          show
              ? endsWith('(test detail: provider_misconfigured)')
              : isNot(contains('provider_misconfigured')),
        );
      }
    });

    test(
        'an SDK failure is never sent for verification: the session is '
        'closed as not passed', () async {
      final launcher = _FakeLauncher(LivenessOutcome.failed);
      serverSays(FaceStatus.verified); // must never be asked
      final cubit = await loaded(launcher);

      await cubit.verify(consented: true);

      verifyNever(anyComplete);
      verify(
        () => repo.cancelFaceVerification(
          reference: _session.reference,
          reason: 'liveness_not_passed',
        ),
      ).called(1);
      expect(cubit.state.message?.kind, FaceFlowMessageKind.notPassed);
      expect(cubit.state.verified, isFalse);
    });

    test(
        'Veris sandbox: the backend refuses every sandbox result; the account '
        'stays unverified with a clear test-build message', () async {
      serverSays(FaceStatus.failed, reason: 'sandbox_result');
      final cubit = await loaded(_FakeLauncher(LivenessOutcome.completed));

      await cubit.verify(consented: true);

      expect(cubit.state.verified, isFalse);
      expect(cubit.state.message?.kind, FaceFlowMessageKind.notPassed);
      expect(cubit.state.message?.text, contains('test build'));
      expect(
        cubit.state.message?.text,
        isNot(contains(FaceVerificationCubit.notPassedMessage)),
      );
    });

    test(
        'license not confirmed online (grace period): no capture result, no '
        'backend verdict, a connection message', () async {
      serverSays(FaceStatus.verified); // must never be asked
      final cubit =
          await loaded(_FakeLauncher(LivenessOutcome.setupNeedsConnection));

      await cubit.verify(consented: true);

      verifyNever(anyComplete);
      verify(() => repo.cancelFaceVerification(reference: _session.reference))
          .called(1);
      expect(
        cubit.state.message?.text,
        FaceVerificationCubit.setupNeedsConnectionMessage,
      );
      expect(cubit.state.verified, isFalse);
    });

    test('provider unavailable closes the session and says so', () async {
      serverSays(FaceStatus.verified); // must never be asked
      final cubit =
          await loaded(_FakeLauncher(LivenessOutcome.providerUnavailable));

      await cubit.verify(consented: true);

      verifyNever(anyComplete);
      verify(() => repo.cancelFaceVerification(reference: _session.reference))
          .called(1);
      expect(
        cubit.state.message?.text,
        FaceVerificationCubit.providerUnavailableMessage,
      );
      expect(cubit.state.verified, isFalse);
    });

    test('a completed capture without a signed result is not verified',
        () async {
      final launcher = _FakeLauncher(LivenessOutcome.completed)
        ..hold = (Completer()
          ..complete(const LivenessRunResult(LivenessOutcome.completed)));
      when(anyComplete).thenAnswer(
        (_) async => _fail(422, 'FACE_RESULT_INVALID'),
      );
      final cubit = await loaded(launcher);

      await cubit.verify(consented: true);

      verify(
        () => repo.completeFaceVerification(reference: _session.reference),
      ).called(1);
      expect(cubit.state.message?.kind, FaceFlowMessageKind.error);
      expect(cubit.state.verified, isFalse);
    });

    test('cancellation does not ask for a verdict', () async {
      final cubit = await loaded(_FakeLauncher(LivenessOutcome.canceled));

      await cubit.verify(consented: true);

      verifyNever(
        anyComplete,
      );
      // The session is closed on the server right away.
      verify(() => repo.cancelFaceVerification(reference: _session.reference))
          .called(1);
      expect(cubit.state.message?.kind, FaceFlowMessageKind.canceled);
      expect(cubit.state.phase, FaceFlowPhase.idle);
    });

    test('camera permission denied explains how to allow it', () async {
      final cubit =
          await loaded(_FakeLauncher(LivenessOutcome.cameraPermissionDenied));

      await cubit.verify(consented: true);

      expect(cubit.state.message?.kind, FaceFlowMessageKind.cameraPermission);
      expect(cubit.state.message?.text, contains('camera access'));
      verify(() => repo.cancelFaceVerification(reference: _session.reference))
          .called(1);
      verifyNever(
        anyComplete,
      );
    });

    test('a capture that never ends times out and is cancelled', () async {
      final launcher = _FakeLauncher(LivenessOutcome.completed)
        ..hold = Completer();
      final cubit = await loaded(launcher);

      await cubit.verify(consented: true);

      expect(cubit.state.message?.kind, FaceFlowMessageKind.timeout);
      expect(launcher.cancels, 1);
      verify(() => repo.cancelFaceVerification(reference: _session.reference))
          .called(1);
      verifyNever(
        anyComplete,
      );
    });

    test('feature off: the server refusal is shown', () async {
      when(
        () => repo.startFaceVerification(
          consentVersion: any(named: 'consentVersion'),
        ),
      ).thenAnswer((_) async => _fail(503, 'FACE_VERIFICATION_UNAVAILABLE'));
      final launcher = _FakeLauncher(LivenessOutcome.completed);
      final cubit = await loaded(launcher);

      await cubit.verify(consented: true);

      expect(
        cubit.state.message?.text,
        DomainError.faceVerificationUnavailableMessage,
      );
      expect(launcher.runs, isEmpty);
    });

    test('a failed verdict request is an error, never a verification',
        () async {
      when(
        anyComplete,
      ).thenAnswer(
        (_) async => _fail(
          503,
          'FACE_VERIFICATION_PROVIDER_ERROR',
          "We couldn't reach the verification service. Please try again.",
        ),
      );
      final cubit = await loaded(_FakeLauncher(LivenessOutcome.completed));

      await cubit.verify(consented: true);

      expect(cubit.state.message?.kind, FaceFlowMessageKind.error);
      expect(cubit.state.verified, isFalse);
    });

    test('retry after a failure starts a new check', () async {
      final launcher = _FakeLauncher(LivenessOutcome.canceled);
      serverSays(FaceStatus.verified);
      final cubit = await loaded(launcher);

      await cubit.verify(consented: true);
      launcher.outcome = LivenessOutcome.completed;
      await cubit.verify(consented: true);

      expect(launcher.runs, hasLength(2));
      verify(
        () => repo.startFaceVerification(
          consentVersion: any(named: 'consentVersion'),
        ),
      ).called(2);
      expect(cubit.state.message?.kind, FaceFlowMessageKind.verified);
    });
  });

  group('every unfinished check is closed on the server', () {
    for (final outcome in [
      LivenessOutcome.canceled,
      LivenessOutcome.cameraPermissionDenied,
      LivenessOutcome.networkError,
      LivenessOutcome.unsupportedDevice,
      LivenessOutcome.error,
      LivenessOutcome.notSupported,
      LivenessOutcome.providerUnavailable,
    ]) {
      test('${outcome.name}: cancel is called, no verdict is asked', () async {
        final cubit = await loaded(_FakeLauncher(outcome));

        await cubit.verify(consented: true);

        verify(
          () => repo.cancelFaceVerification(reference: _session.reference),
        ).called(1);
        verifyNever(anyComplete);
        expect(cubit.state.verified, isFalse);
        expect(cubit.state.phase, FaceFlowPhase.idle);
      });
    }

    test('a failing cancel call never verifies or blocks a retry', () async {
      when(
        anyCancel,
      ).thenAnswer((_) async => _fail(503, null));
      final launcher = _FakeLauncher(LivenessOutcome.canceled);
      serverSays(FaceStatus.verified);
      final cubit = await loaded(launcher);

      await cubit.verify(consented: true);
      expect(cubit.state.verified, isFalse);
      expect(cubit.state.message?.kind, FaceFlowMessageKind.canceled);

      launcher.outcome = LivenessOutcome.completed;
      statuses = [_status(FaceStatus.verified)];
      await cubit.verify(consented: true);
      expect(cubit.state.verified, isTrue);
    });
  });

  group('screens', () {
    testWidgets('Face verified is never shown as ID verified', (tester) async {
      statuses = [_status(FaceStatus.verified)];
      final cubit = FaceVerificationCubit(
        repo,
        launcher: _FakeLauncher(LivenessOutcome.completed),
      );
      addTearDown(cubit.close);
      unawaited(cubit.load());
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider.value(
            value: cubit,
            child: const FaceVerificationScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('face-verified-badge')), findsOneWidget);
      expect(find.byType(VerifiedBadge), findsNothing);
      expect(find.textContaining('ID verified'), findsNothing);
      expect(find.textContaining('Identity verified'), findsNothing);
      expect(find.textContaining('does not verify your ID'), findsOneWidget);
    });

    Future<FaceVerificationCubit> pump(
      WidgetTester tester,
      LivenessLauncher launcher,
    ) async {
      final cubit = FaceVerificationCubit(repo, launcher: launcher);
      addTearDown(cubit.close);
      unawaited(cubit.load());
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

    testWidgets('the badge only shows when the backend says verified',
        (tester) async {
      await pump(tester, _FakeLauncher(LivenessOutcome.completed));
      expect(find.byKey(const Key('face-verified-badge')), findsNothing);
      expect(find.byKey(const Key('face-verify-button')), findsOneWidget);

      statuses = [_status(FaceStatus.verified)];
      await tester.pumpWidget(const SizedBox());
      await pump(tester, _FakeLauncher(LivenessOutcome.completed));
      expect(find.byKey(const Key('face-verified-badge')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('face-verified-badge')),
          matching: find.text(FaceVerifiedBadge.label),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('face-verify-button')), findsNothing);
    });

    testWidgets('feature off: a notice instead of the button', (tester) async {
      statuses = [_status(FaceStatus.unverified, available: false)];
      await pump(tester, _FakeLauncher(LivenessOutcome.completed));

      expect(
        find.byKey(const Key('face-provider-unavailable')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('face-verify-button')), findsNothing);
    });

    testWidgets(
        'consent screen explains the check, needs the checkbox, then the '
        'result comes from the backend', (tester) async {
      serverSays(FaceStatus.verified);
      statuses = [
        _status(FaceStatus.unverified),
        _status(FaceStatus.verified),
      ];
      tester.view
        ..physicalSize = const Size(900, 2400)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final launcher = _FakeLauncher(LivenessOutcome.completed);
      await pump(tester, launcher);

      await tester.tap(find.byKey(const Key('face-verify-button')));
      await tester.pumpAndSettle();
      expect(find.textContaining('real, live person'), findsOneWidget);

      final continueButton = find.byKey(const Key('face-consent-continue'));
      expect(tester.widget<FilledButton>(continueButton).onPressed, isNull);
      await tester.tap(continueButton);
      expect(launcher.runs, isEmpty);

      await tester.tap(find.byKey(const Key('face-consent-checkbox')));
      await tester.pump();
      await tester.tap(continueButton);
      await tester.pumpAndSettle();

      expect(launcher.runs, hasLength(1));
      expect(find.byKey(const Key('face-flow-message')), findsOneWidget);
      expect(find.byKey(const Key('face-verified-badge')), findsOneWidget);
    });

    testWidgets('without the SDK there is no way to start a check',
        (tester) async {
      await pump(tester, const SdkNotInstalledLivenessLauncher());

      expect(find.byKey(const Key('face-sdk-unavailable')), findsOneWidget);
      expect(find.byKey(const Key('face-verify-button')), findsNothing);
    });

    testWidgets('a pending or failed check can be withdrawn too',
        (tester) async {
      statuses = [_status(FaceStatus.pending)];
      when(repo.withdrawFaceVerification).thenAnswer(
        (_) async => ApiResult.success(
          data: _status(FaceStatus.unverified, canWithdraw: false),
        ),
      );
      await pump(tester, _FakeLauncher(LivenessOutcome.completed));
      expect(find.byKey(const Key('face-withdraw-button')), findsOneWidget);

      await tester.tap(find.byKey(const Key('face-withdraw-button')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('keeps no selfie or face record'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('face-withdraw-confirm')));
      await tester.pumpAndSettle();

      verify(repo.withdrawFaceVerification).called(1);
      expect(find.byKey(const Key('face-withdraw-button')), findsNothing);
    });

    testWidgets('withdrawing consent removes the badge', (tester) async {
      statuses = [_status(FaceStatus.verified)];
      when(repo.withdrawFaceVerification).thenAnswer(
        (_) async => ApiResult.success(data: _status(FaceStatus.unverified)),
      );
      await pump(tester, _FakeLauncher(LivenessOutcome.completed));
      expect(find.byKey(const Key('face-verified-badge')), findsOneWidget);

      await tester.tap(find.byKey(const Key('face-withdraw-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('face-withdraw-confirm')));
      await tester.pumpAndSettle();

      verify(repo.withdrawFaceVerification).called(1);
      expect(find.byKey(const Key('face-verified-badge')), findsNothing);
      expect(find.byKey(const Key('face-verify-button')), findsOneWidget);
    });
  });

  group('enforcement: block and guide', () {
    test('FACE_VERIFICATION_REQUIRED keeps the server guidance', () {
      final error = DomainError.from(
        const RemoteException.serverError(
          403,
          ServerError(
            message: 'Please complete face verification before booking. '
                'Open the Snipfair mobile app...',
          ),
          code: 'FACE_VERIFICATION_REQUIRED',
          responseBody: {'code': 'FACE_VERIFICATION_REQUIRED'},
        ),
      );
      expect(error.kind, DomainErrorKind.faceVerificationRequired);
      expect(error.message, startsWith('Please complete face verification'));
      // Not an identity-verification refusal.
      expect(error.kind, isNot(DomainErrorKind.identityVerificationRequired));
    });

    test('the status says whether it is required', () {
      final status = FaceVerificationStatus.fromJson(const {
        'data': {'status': 'unverified', 'required': true},
      });
      expect(status.required, isTrue);
      expect(
        FaceVerificationStatus.fromJson(const {'data': <String, Object?>{}})
            .required,
        isFalse,
      );
    });

    Future<List<BuildContext>> pumpDialog(
      WidgetTester tester,
      LivenessLauncher launcher, {
      FaceRequiredAction action = FaceRequiredAction.book,
      StartFaceVerification? start,
    }) async {
      final contexts = <BuildContext>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) {
                contexts.add(context);
                return TextButton(
                  onPressed: () => showFaceVerificationRequiredDialog(
                    context,
                    action: action,
                    launcher: launcher,
                    startVerification: start,
                  ),
                  child: const Text('book'),
                );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('book'));
      await tester.pumpAndSettle();
      return contexts;
    }

    testWidgets(
        'booking: only the requested message and a primary '
        '"Verify my face"', (tester) async {
      await pumpDialog(tester, _FakeLauncher(LivenessOutcome.completed));

      final message = tester.widget<Text>(
        find.byKey(const Key('face-verification-required-message')),
      );
      expect(
        message.data,
        'Please complete face verification before booking. Open the '
        'Snipfair mobile app, go to Account > Face verification, then come '
        'back to book.',
      );
      expect(find.textContaining('iOS 16'), findsNothing);
      expect(find.textContaining('App Store'), findsNothing);
      expect(find.text('OK'), findsNothing);
      final verify = find.byKey(const Key('face-verification-required-verify'));
      expect(verify, findsOneWidget);
      expect(tester.widget(verify), isA<FilledButton>());
      expect(find.text('Verify my face'), findsOneWidget);
    });

    testWidgets('accepting and new-time messages', (tester) async {
      expect(
        FaceRequiredAction.accept.message,
        startsWith('Please complete face verification before accepting '
            'bookings.'),
      );
      expect(
        FaceRequiredAction.acceptReschedule.message,
        startsWith('Please complete face verification before accepting a '
            'new time.'),
      );
      for (final action in FaceRequiredAction.values) {
        expect(action.message, isNot(contains('iOS 16')));
      }
    });

    testWidgets('without the SDK: says so, stays open, never fakes it',
        (tester) async {
      var started = 0;
      await pumpDialog(
        tester,
        const SdkNotInstalledLivenessLauncher(),
        start: (_) async {
          started++;
          return const FaceVerificationFlowResult(verified: true);
        },
      );

      await tester
          .tap(find.byKey(const Key('face-verification-required-verify')));
      await tester.pumpAndSettle();

      expect(started, 0);
      expect(
        find.byKey(const Key('face-verification-required-dialog')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('face-verification-unavailable-in-build')),
        findsOneWidget,
      );
      expect(
        find.text(
          "Face verification is not available yet. We're preparing this "
          "feature and will notify you when it's ready.",
        ),
        findsOneWidget,
      );
      expect(find.textContaining('update Snipfair'), findsNothing);
      expect(find.text(faceVerifiedContinueMessage), findsNothing);
    });

    testWidgets(
        'with the SDK: starts the check at once and the user is '
        'back on the same screen after a backend-confirmed pass',
        (tester) async {
      var started = 0;
      await pumpDialog(
        tester,
        _FakeLauncher(LivenessOutcome.completed),
        start: (_) async {
          started++;
          return const FaceVerificationFlowResult(verified: true);
        },
      );

      await tester
          .tap(find.byKey(const Key('face-verification-required-verify')));
      await tester.pumpAndSettle();

      expect(started, 1);
      expect(
        find.byKey(const Key('face-verification-required-dialog')),
        findsNothing,
      );
      expect(find.text('book'), findsOneWidget); // still on the booking screen
      expect(find.text(faceVerifiedContinueMessage), findsOneWidget);
    });

    testWidgets(
        'a check that did not pass is reported, not treated as '
        'verified', (tester) async {
      await pumpDialog(
        tester,
        _FakeLauncher(LivenessOutcome.canceled),
        start: (_) async => const FaceVerificationFlowResult(
          verified: false,
          message: FaceVerificationCubit.canceledMessage,
        ),
      );

      await tester
          .tap(find.byKey(const Key('face-verification-required-verify')));
      await tester.pumpAndSettle();

      expect(find.text(FaceVerificationCubit.canceledMessage), findsOneWidget);
      expect(find.text(faceVerifiedContinueMessage), findsNothing);
    });

    testWidgets(
        '"Verify my face" opens the consent step directly and '
        'returns the backend verdict', (tester) async {
      tester.view
        ..physicalSize = const Size(900, 2400)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      serverSays(FaceStatus.verified);
      statuses = [
        _status(FaceStatus.unverified),
        _status(FaceStatus.verified),
      ];
      final launcher = _FakeLauncher(LivenessOutcome.completed);
      FaceVerificationFlowResult? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await startFaceVerificationFlow(
                context,
                launcher: launcher,
                repository: repo,
              ),
              child: const Text('start'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('start'));
      await tester.pumpAndSettle();

      // Straight to consent: not the Account status screen.
      expect(find.byType(FaceConsentScreen), findsOneWidget);
      expect(find.byType(FaceVerificationScreen), findsNothing);
      await tester.tap(find.byKey(const Key('face-consent-checkbox')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('face-consent-continue')));
      await tester.pumpAndSettle();

      expect(launcher.runs, hasLength(1));
      expect(find.byType(FaceConsentScreen), findsNothing);
      expect(find.text('start'), findsOneWidget); // back where it started
      expect(result?.verified, isTrue);
    });

    testWidgets(
        'consent shows only "What it is" and keeps every consent control',
        (tester) async {
      tester.view
        ..physicalSize = const Size(900, 2400)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final cubit = FaceVerificationCubit(
        repo,
        launcher: _FakeLauncher(LivenessOutcome.completed),
      );
      addTearDown(cubit.close);
      await cubit.load();
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider.value(
            value: cubit,
            child: const FaceConsentScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Before you start'), findsOneWidget);
      expect(find.text('Verify my face'), findsOneWidget);
      expect(
        find.text(
          'What it is: a short selfie check with your front camera. It '
          'confirms that a real, live person is present. If it passes, your '
          'account shows "Face verified".',
        ),
        findsOneWidget,
      );
      for (final removed in [
        'What it is not',
        'Who runs it',
        'What Snipfair keeps',
        'You need a passed face check',
        'camera access',
      ]) {
        expect(find.textContaining(removed), findsNothing, reason: removed);
      }

      // Privacy policy, consent version, checkbox and Continue remain.
      final privacy =
          find.widgetWithText(TextButton, 'Read our privacy policy');
      expect(privacy, findsOneWidget);
      expect(tester.widget<TextButton>(privacy).onPressed, isNotNull);
      expect(find.text('Consent version $_version'), findsOneWidget);
      expect(
        find.text(
          'I agree to a live selfie check by the verification provider for '
          'Snipfair, as described above.',
        ),
        findsOneWidget,
      );
      FilledButton continueButton() => tester.widget<FilledButton>(
            find.byKey(const Key('face-consent-continue')),
          );
      expect(continueButton().onPressed, isNull, reason: 'needs consent');
      await tester.tap(find.byKey(const Key('face-consent-checkbox')));
      await tester.pump();
      expect(continueButton().onPressed, isNotNull);
    });

    testWidgets('consent explains when the service is unavailable',
        (tester) async {
      tester.view
        ..physicalSize = const Size(900, 2400)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      statuses = [_status(FaceStatus.unverified, available: false)];
      final cubit = FaceVerificationCubit(
        repo,
        launcher: _FakeLauncher(LivenessOutcome.completed),
      );
      addTearDown(cubit.close);
      await cubit.load();
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider.value(
            value: cubit,
            child: const FaceConsentScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('face-consent-unavailable')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('face-consent-checkbox')));
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('face-consent-continue')),
            )
            .onPressed,
        isNull,
      );
    });

    testWidgets('the status screen states the requirement', (tester) async {
      statuses = [
        const FaceVerificationStatus(
          status: FaceStatus.unverified,
          providerAvailable: true,
          canStart: true,
          required: true,
          consentVersion: _version,
        ),
      ];
      final cubit = FaceVerificationCubit(
        repo,
        launcher: _FakeLauncher(LivenessOutcome.completed),
      );
      addTearDown(cubit.close);
      unawaited(cubit.load());
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider.value(
            value: cubit,
            child: const FaceVerificationScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Required before you book or accept appointments.'),
        findsOneWidget,
      );
      expect(find.textContaining('optional'), findsNothing);
    });
  });

  group('Account entry point', () {
    Future<void> pumpTile(WidgetTester tester, LivenessLauncher launcher) =>
        tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: FaceVerificationAccountTile(
                title: const Text('Face verification'),
                launcher: launcher,
              ),
            ),
          ),
        );

    test('the app uses the Veris launcher', () {
      expect(appLivenessLauncher, isA<VerisLivenessLauncher>());
    });

    testWidgets('hidden when the launcher cannot run here', (tester) async {
      await pumpTile(tester, const SdkNotInstalledLivenessLauncher());
      expect(find.byKey(const Key('account-face-verification')), findsNothing);
      await pumpTile(
        tester,
        const VerisLivenessLauncher(supportedOverride: false),
      );
      expect(find.byKey(const Key('account-face-verification')), findsNothing);
      expect(find.text('Face verification'), findsNothing);
    });

    testWidgets('shown once a real launcher is supported', (tester) async {
      await pumpTile(tester, _FakeLauncher(LivenessOutcome.completed));
      expect(
        find.byKey(const Key('account-face-verification')),
        findsOneWidget,
      );
    });
  });
}
