import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/models/server_error.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/identity_verification/identity_verification.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/widgets/verified_badge.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/features/account/identity_verification/cubit/identity_verification_cubit.dart';
import 'package:snip_fair/features/account/identity_verification/views/identity_verification_screen.dart';
import 'package:snip_fair/features/account/identity_verification/views/identity_verification_webview.dart';

class _MockProfileRepository extends Mock implements ProfileRepository {}

IdentityVerificationStatus _status(
  IdentityStatus status, {
  bool providerAvailable = true,
  bool canStart = true,
}) =>
    IdentityVerificationStatus(
      status: status,
      providerAvailable: providerAvailable,
      canStart: canStart,
      consentVersion: '2026-11-v1',
    );

ApiResult<T> _fail<T>(int status, String? code) => ApiResult.failure(
      error: RemoteException.serverError(
        status,
        const ServerError(message: 'Refused'),
        code: code,
        responseBody: {'code': code},
      ),
    );

void main() {
  late _MockProfileRepository repo;
  late AppRefreshBus bus;
  late List<Uri> opened;

  setUp(() {
    repo = _MockProfileRepository();
    bus = AppRefreshBus();
    opened = [];
  });

  tearDown(() => bus.dispose());

  Future<IdentityVerificationCubit> pump(WidgetTester tester) async {
    final cubit = IdentityVerificationCubit(repo, refreshBus: bus);
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider.value(
          value: cubit,
          child: IdentityVerificationScreen(
            openPage: (context, url) async => opened.add(url),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return cubit;
  }

  for (final s in IdentityStatus.values) {
    testWidgets('status ${s.name} shows its text', (tester) async {
      when(() => repo.getIdentityVerification()).thenAnswer(
        (_) async => ApiResult.success(data: _status(s, canStart: false)),
      );
      await pump(tester);
      expect(find.text(s.title), findsOneWidget);
      expect(find.text(s.description), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(VerifiedBadge),
          matching: find.byType(Icon),
        ),
        s == IdentityStatus.verified ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets('no provider: says so, no button', (tester) async {
    when(() => repo.getIdentityVerification()).thenAnswer(
      (_) async => ApiResult.success(
        data: _status(IdentityStatus.unverified, providerAvailable: false),
      ),
    );
    await pump(tester);
    expect(
      find.text(
        "Identity verification isn't available yet. We'll let you know when "
        'it is.',
      ),
      findsOneWidget,
    );
    expect(find.text('Verify my identity'), findsNothing);
  });

  testWidgets('consent: the checkbox is required', (tester) async {
    when(() => repo.getIdentityVerification()).thenAnswer(
      (_) async => ApiResult.success(data: _status(IdentityStatus.unverified)),
    );
    await pump(tester);
    await tester.tap(find.text('Verify my identity'));
    await tester.pumpAndSettle();

    expect(find.textContaining('specialist identity provider'), findsOneWidget);
    expect(find.textContaining('do not store your ID'), findsOneWidget);
    expect(find.text('Read our privacy policy'), findsOneWidget);
    expect(find.text('Consent version 2026-11-v1'), findsOneWidget);
    final cont = find.byKey(const Key('identity-consent-continue'));
    expect(tester.widget<FilledButton>(cont).onPressed, isNull);

    await tester.tap(find.byKey(const Key('identity-consent-checkbox')));
    await tester.pump();
    expect(tester.widget<FilledButton>(cont).onPressed, isNotNull);
    verifyNever(
      () => repo.startIdentityVerification(
        consentVersion: any(named: 'consentVersion'),
      ),
    );
  });

  testWidgets('503: honest "not available yet", nothing opened',
      (tester) async {
    when(() => repo.getIdentityVerification()).thenAnswer(
      (_) async => ApiResult.success(data: _status(IdentityStatus.unverified)),
    );
    when(
      () => repo.startIdentityVerification(consentVersion: '2026-11-v1'),
    ).thenAnswer((_) async => _fail(503, 'IDENTITY_PROVIDER_UNAVAILABLE'));
    await pump(tester);
    await tester.tap(find.text('Verify my identity'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('identity-consent-checkbox')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('identity-consent-continue')));
    await tester.pumpAndSettle();

    expect(
      find.text(
        "Identity verification isn't available yet. We'll let you know when "
        'it is.',
      ),
      findsOneWidget,
    );
    expect(opened, isEmpty);
    verify(
      () => repo.startIdentityVerification(consentVersion: '2026-11-v1'),
    ).called(1);
  });

  testWidgets('success with redirect_url opens the provider page',
      (tester) async {
    when(() => repo.getIdentityVerification()).thenAnswer(
      (_) async => ApiResult.success(data: _status(IdentityStatus.unverified)),
    );
    when(
      () => repo.startIdentityVerification(consentVersion: '2026-11-v1'),
    ).thenAnswer(
      (_) async => const ApiResult.success(
        data: IdentityVerificationSession(
          reference: 'IDV-1',
          redirectUrl: 'https://verify.example.com/s/abc',
        ),
      ),
    );
    await pump(tester);
    await tester.tap(find.text('Verify my identity'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('identity-consent-checkbox')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('identity-consent-continue')));
    await tester.pumpAndSettle();
    expect(opened.single.host, 'verify.example.com');
    expect(find.text('Before you start'), findsNothing, reason: 'back');
  });

  testWidgets('sdk_token only: "not supported in this version"',
      (tester) async {
    when(() => repo.getIdentityVerification()).thenAnswer(
      (_) async => ApiResult.success(data: _status(IdentityStatus.unverified)),
    );
    when(
      () => repo.startIdentityVerification(consentVersion: '2026-11-v1'),
    ).thenAnswer(
      (_) async => const ApiResult.success(
        data: IdentityVerificationSession(sdkToken: 'tok'),
      ),
    );
    await pump(tester);
    await tester.tap(find.text('Verify my identity'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('identity-consent-checkbox')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('identity-consent-continue')));
    await tester.pumpAndSettle();
    expect(
      find.text(IdentityConsentScreen.unsupportedFlowMessage),
      findsOneWidget,
    );
    expect(opened, isEmpty);
  });

  test('409 in progress / already verified show the status, no error',
      () async {
    var calls = 0;
    when(() => repo.getIdentityVerification()).thenAnswer((_) async {
      calls++;
      return ApiResult.success(
        data: _status(
          calls == 1 ? IdentityStatus.unverified : IdentityStatus.processing,
        ),
      );
    });
    when(
      () => repo.startIdentityVerification(consentVersion: '2026-11-v1'),
    ).thenAnswer(
      (_) async => _fail(409, 'IDENTITY_VERIFICATION_IN_PROGRESS'),
    );
    final cubit = IdentityVerificationCubit(repo, refreshBus: bus);
    await cubit.load();
    expect(await cubit.startSession(consented: true), isNull);
    expect(cubit.state.startError, isNull);
    expect(cubit.state.status.data?.status, IdentityStatus.processing);
    await cubit.close();
  });

  test('never starts without consent', () async {
    when(() => repo.getIdentityVerification()).thenAnswer(
      (_) async => ApiResult.success(data: _status(IdentityStatus.unverified)),
    );
    final cubit = IdentityVerificationCubit(repo, refreshBus: bus);
    await cubit.load();
    expect(await cubit.startSession(consented: false), isNull);
    verifyNever(
      () => repo.startIdentityVerification(
        consentVersion: any(named: 'consentVersion'),
      ),
    );
    await cubit.close();
  });

  test('an identity push (profile topic) refreshes the status', () async {
    when(() => repo.getIdentityVerification()).thenAnswer(
      (_) async => ApiResult.success(data: _status(IdentityStatus.processing)),
    );
    final cubit = IdentityVerificationCubit(repo, refreshBus: bus);
    await cubit.load();
    clearInteractions(repo);
    bus.publish(const RefreshTopic.profile());
    await Future<void>.delayed(const Duration(milliseconds: 10));
    verify(() => repo.getIdentityVerification()).called(1);
    await cubit.close();
  });

  test('the web view only allows the provider host over https', () {
    final allowed = Uri.parse('https://verify.example.com/s/abc');
    expect(
      isAllowedVerificationUrl(
        allowed,
        Uri.parse('https://verify.example.com/step/2'),
      ),
      isTrue,
    );
    expect(
      isAllowedVerificationUrl(allowed, Uri.parse('http://verify.example.com')),
      isFalse,
    );
    expect(
      isAllowedVerificationUrl(allowed, Uri.parse('https://evil.example.com')),
      isFalse,
    );
  });
}
