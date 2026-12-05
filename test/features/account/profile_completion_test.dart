import 'package:auto_route/auto_route.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconsax/iconsax.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/models/remote/simple_response.dart';
import 'package:snip_fair/core/data/models/server_error.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/stylist_account/stylist_account_status.dart';
import 'package:snip_fair/core/domain/entities/stylist_profile_details/profile_completeness.dart';
import 'package:snip_fair/core/domain/entities/stylist_profile_details/stylist_profile_details.dart';
import 'package:snip_fair/core/domain/entities/user/user.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/routing/routes.gr.dart';
import 'package:snip_fair/core/utils/app_helper.dart';
import 'package:snip_fair/features/account/seller/profile_management/cubit/seller_profile_mgt_cubit.dart';
import 'package:snip_fair/features/account/seller/shared/profile_completeness_compact_view.dart';
import 'package:snip_fair/features/dashboard/widgets/stylist_account_status_banner.dart';

class _MockProfileRepository extends Mock implements ProfileRepository {}

class _MockAppCubit extends MockCubit<AppState> implements AppCubit {}

class _MockRouter extends Mock implements StackRouter {}

class _MockRouteData extends Mock implements RouteData<dynamic> {}

/// The 12 backend requirements (`StylistActivation::REQUIREMENT_LABELS`).
const _labels = {
  'email_verified': 'Verify your email address',
  'basic_details': 'Add your country and years of experience',
  'identity_document': 'Upload your identification document',
  'user_bio': 'Update your biography',
  'address': 'Update your address',
  'location_service': 'Update your location service',
  'user_avatar': 'Upload a profile picture',
  'user_banner': 'Upload a profile banner picture',
  'social_links': 'Add your social media accounts',
  'works': 'Upload images of your past works',
  'portfolio': 'Create at least one work (portfolio)',
  'payment_method': 'Add an active payout method',
};

/// `stylist_account` exactly as `StylistActivation::status()` builds it.
Map<String, dynamic> _account({
  Set<String> missing = const {'user_avatar', 'user_banner', 'works'},
  String approval = 'approved',
  bool available = false,
}) {
  final complete = missing.isEmpty;
  final state = switch ((complete, approval, available)) {
    (false, _, _) => 'incomplete',
    (true, 'pending', _) => 'pending_approval',
    (true, 'approved', false) => 'unavailable',
    (true, 'approved', true) => 'active',
    _ => 'not_submitted',
  };
  final missingInOrder = [
    for (final key in _labels.keys)
      if (missing.contains(key)) key,
  ];
  return {
    'is_active': state == 'active',
    'state': state,
    'verification_complete': complete,
    'approval_status': approval,
    'is_available': available,
    'requirements': [
      for (final e in _labels.entries)
        {'key': e.key, 'label': e.value, 'completed': !missing.contains(e.key)},
    ],
    'missing_requirements': missingInOrder,
    'completion_percent': (12 - missing.length) * 100 ~/ 12,
    'message': state == 'incomplete'
        ? 'Your stylist account will remain inactive until you complete all '
            'required verification steps.'
        : 'Backend message for $state.',
  };
}

/// The legacy `profile_completeness` checklist matching [_account].
Map<String, dynamic> _checklist({
  Set<String> missing = const {'user_avatar', 'user_banner', 'works'},
  bool approved = true,
}) =>
    {
      for (final key in [
        'user_bio',
        'address',
        'location_service',
        'user_avatar',
        'user_banner',
        'social_links',
        'works',
        'portfolio',
        'payment_method',
      ])
        key: !missing.contains(key),
      'status_approved': approved,
      'subscription_status': false,
    };

StylistProfileDetails _profile({
  Set<String> missing = const {'user_avatar', 'user_banner', 'works'},
  String approval = 'approved',
  bool available = false,
}) =>
    StylistProfileDetails.fromJson({
      'profile_completeness':
          _checklist(missing: missing, approved: approval == 'approved'),
      'stylist_account':
          _account(missing: missing, approval: approval, available: available),
    });

ApiResult<StylistProfileDetails> _ok(StylistProfileDetails p) =>
    ApiResult.success(data: p);

void main() {
  setUpAll(() {
    registerFallbackValue(const SellerProfileManagementRoute());
  });

  // ------------------------------------------------------------------ model

  group('completion from the backend', () {
    test('uses completion_percent and the backend order for the next step', () {
      final account = StylistAccountStatus.tryParse(_account())!;
      expect(account.percentComplete, 75);
      expect(account.isVerificationComplete, isFalse);
      expect(account.nextRequirement?.key, 'user_avatar');
      expect(account.nextRequirement?.label, 'Upload a profile picture');
    });

    test('without completion_percent, derives it from the requirements', () {
      final json = _account()..remove('completion_percent');
      expect(StylistAccountStatus.tryParse(json)!.percentComplete, 75);
    });

    test('approval never changes completion', () {
      final approved = StylistAccountStatus.tryParse(_account())!;
      final pending =
          StylistAccountStatus.tryParse(_account(approval: 'pending'))!;
      expect(approved.percentComplete, pending.percentComplete);
      expect(approved.approvalStatus, 'approved');
      expect(pending.approvalStatus, 'pending');
    });

    test('unknown verification is never treated as complete', () {
      final bare = StylistAccountStatus.tryParse({
        'is_active': false,
        'state': 'incomplete',
      })!;
      expect(bare.isVerificationComplete, isFalse);
      expect(bare.percentComplete, isNull);
    });

    test('legacy fallback ignores approval and reads location as a bool', () {
      // The reported bug: approved => 70 %, pending => 60 % for the same
      // profile, because approval counted as a step.
      final approved = ProfileCompleteness.fromJson(_checklist());
      final pending = ProfileCompleteness.fromJson(_checklist(approved: false));
      expect(AppHelper.profilePercentCompletion(approved), 66);
      expect(AppHelper.profilePercentCompletion(pending), 66);

      final noLocation = ProfileCompleteness.fromJson(
        _checklist(missing: {'location_service'}),
      );
      expect(AppHelper.profilePercentCompletion(noLocation), 88);
    });

    test('every screen gets the backend figure when it is available', () {
      final pc = ProfileCompleteness.fromJson(_checklist());
      final account = StylistAccountStatus.tryParse(_account())!;
      expect(AppHelper.stylistCompletionPercent(pc, account), 75);
      expect(AppHelper.stylistCompletionPercent(pc, null), 66);
      expect(AppHelper.isStylistVerificationComplete(pc, account), isFalse);

      final done = StylistAccountStatus.tryParse(
        _account(missing: const {}, approval: 'pending'),
      )!;
      expect(AppHelper.stylistCompletionPercent(pc, done), 100);
      expect(
        AppHelper.isStylistVerificationComplete(pc, done),
        isTrue,
        reason: 'complete even though approval is pending',
      );
    });
  });

  // ------------------------------------------------------------------ cubit

  group('uploads and availability', () {
    late _MockProfileRepository repo;
    late SellerProfileMgtCubit cubit;

    setUp(() {
      repo = _MockProfileRepository();
      cubit = SellerProfileMgtCubit(repo);
    });
    tearDown(() => cubit.close());

    test('upload success is reported only after the refreshed profile',
        () async {
      cubit.seedStylistAccount(StylistAccountStatus.tryParse(_account()));
      when(() => repo.updateAvatar(any()))
          .thenAnswer((_) async => ApiResult.success(data: SimpleResponse()));
      when(repo.getStylistProfile).thenAnswer(
        (_) async => _ok(_profile(missing: {'user_banner', 'works'})),
      );

      final seen = <(bool, int?)>[];
      final sub = cubit.stream.listen(
        (s) => seen.add(
          (s.updateAvatarState.hasSuccess, s.stylistAccount?.percentComplete),
        ),
      );
      await cubit.uploadAvatar('/tmp/avatar.jpg');
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      expect(cubit.state.updateAvatarState.hasSuccess, isTrue);
      expect(cubit.state.stylistAccount?.percentComplete, 83);
      expect(cubit.state.stylistAccount?.nextRequirement?.key, 'user_banner');
      // When success first appeared, the new figure was already there.
      final firstSuccess = seen.firstWhere((e) => e.$1);
      expect(firstSuccess.$2, 83);
    });

    test('a refused upload is an error and marks nothing complete', () async {
      cubit.seedStylistAccount(StylistAccountStatus.tryParse(_account()));
      when(() => repo.updateBanner(any())).thenAnswer(
        (_) async => const ApiResult.failure(
          error: RemoteException.serverError(
            422,
            ServerError(message: 'The avatar field must be an image.'),
          ),
        ),
      );

      await cubit.uploadBanner('/tmp/not-an-image.pdf');

      expect(cubit.state.updateBannerState.hasError, isTrue);
      expect(
        cubit.state.updateBannerState.error,
        'The avatar field must be an image.',
      );
      expect(cubit.state.stylistAccount?.percentComplete, 75);
      expect(
        cubit.state.stylistAccount?.missingRequirements,
        ['user_avatar', 'user_banner', 'works'],
      );
      verifyNever(repo.getStylistProfile);
    });

    test('availability refused by the backend re-reads the stored state',
        () async {
      when(() => repo.updateAvailability(isAvailable: true)).thenAnswer(
        (_) async => const ApiResult.failure(
          error: RemoteException.serverError(
            422,
            ServerError(
              message: 'Complete every required verification step before '
                  'turning availability on. Still missing: Upload a profile '
                  'picture.',
            ),
          ),
        ),
      );
      when(repo.getStylistProfile).thenAnswer((_) async => _ok(_profile()));

      await cubit.updateAvailability(isAvailable: true);

      expect(cubit.state.updateAvailabilityState.hasError, isTrue);
      verify(repo.getStylistProfile).called(1);
      expect(cubit.state.stylistAccount?.isAvailable, isFalse);
      expect(cubit.state.stylistAccount?.isActive, isFalse);
    });
  });

  // ------------------------------------------------------------------ widgets

  group('checklist and dashboard', () {
    late _MockProfileRepository repo;
    late SellerProfileMgtCubit cubit;
    late _MockAppCubit appCubit;
    late _MockRouter router;

    setUp(() {
      repo = _MockProfileRepository();
      cubit = SellerProfileMgtCubit(repo);
      appCubit = _MockAppCubit();
      router = _MockRouter();
      final current = _MockRouteData();
      when(() => current.name).thenReturn('SellerDashboardRoute');
      when(() => router.current).thenReturn(current);
      when(() => router.push<Object?>(any())).thenAnswer((_) async => null);
      when(() => appCubit.state).thenReturn(
        const AppState.authenticated(
          user: User(role: 'stylist', email: 'stylist@example.com'),
        ),
      );
    });
    tearDown(() => cubit.close());

    Future<void> pump(WidgetTester tester, Widget child) async {
      tester.view
        ..physicalSize = const Size(390 * 3, 1200 * 3)
        ..devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, __) => MultiBlocProvider(
            providers: [
              BlocProvider<AppCubit>.value(value: appCubit),
              BlocProvider.value(value: cubit),
            ],
            child: MaterialApp(
              home: StackRouterScope(
                controller: router,
                stateHash: 0,
                child: Scaffold(body: child),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    /// Opens the full checklist on a route of its own (as the sheet does).
    Future<void> openChecklist(WidgetTester tester) async {
      final pc = cubit.state.profileDetails.data!.profileCompleteness!;
      await pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => StackRouterScope(
                  controller: router,
                  stateHash: 0,
                  child: Scaffold(
                    body: SellerProfileCompletenessFullView(
                      profileCompleteness: pc,
                      account: cubit.state.stylistAccount,
                    ),
                  ),
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    bool isDone(WidgetTester tester, String key) {
      final tile = find.byKey(Key('profile_step_$key'));
      expect(tile, findsOneWidget, reason: key);
      final icons = find.descendant(of: tile, matching: find.byType(Icon));
      return tester
          .widgetList<Icon>(icons)
          .any((icon) => icon.icon == Iconsax.tick_circle);
    }

    String text(WidgetTester tester, Finder finder) {
      final widget = tester.widget(
        find.descendant(of: finder, matching: find.byType(Text)).first,
      );
      return (widget as Text).data ?? '';
    }

    testWidgets('renders every backend requirement and approval separately',
        (tester) async {
      when(repo.getStylistProfile).thenAnswer((_) async => _ok(_profile()));
      await cubit.getProfileDetails();
      await openChecklist(tester);

      expect(find.text('75%'), findsOneWidget);
      for (final key in _labels.keys) {
        final done = !{'user_avatar', 'user_banner', 'works'}.contains(key);
        expect(isDone(tester, key), done, reason: key);
        expect(find.text(_labels[key]!), findsOneWidget);
      }
      // Approval is shown on its own and is not a checklist step.
      expect(
          find.byKey(const Key('profile_step_status_approved')), findsNothing);
      expect(
        text(tester, find.byKey(const Key('profile_approval_status'))),
        'Approved',
      );
    });

    testWidgets('next step opens the first incomplete item and refreshes',
        (tester) async {
      when(repo.getStylistProfile).thenAnswer((_) async => _ok(_profile()));
      await cubit.getProfileDetails();
      await openChecklist(tester);

      final next = find.byKey(const Key('profile_next_step'));
      expect(find.text('Next step: Upload a profile picture'), findsOneWidget);

      await tester.tap(next);
      await tester.pumpAndSettle();

      final pushed =
          verify(() => router.push<Object?>(captureAny())).captured.single;
      expect(pushed, isA<SellerProfileManagementRoute>());
      // Back from the upload screen: the backend verdict is re-read.
      verify(repo.getStylistProfile).called(2);
    });

    testWidgets('an open checklist updates as soon as a refresh lands',
        (tester) async {
      when(repo.getStylistProfile).thenAnswer((_) async => _ok(_profile()));
      await cubit.getProfileDetails();
      await openChecklist(tester);
      expect(isDone(tester, 'user_avatar'), isFalse);

      when(repo.getStylistProfile).thenAnswer(
        (_) async => _ok(_profile(missing: {'user_banner', 'works'})),
      );
      await cubit.getProfileDetails(true);
      await tester.pumpAndSettle();

      expect(find.text('83%'), findsOneWidget);
      expect(isDone(tester, 'user_avatar'), isTrue);
      expect(find.text('Next step: Upload a profile banner picture'),
          findsOneWidget);
    });

    testWidgets('dashboard banner and completion card agree', (tester) async {
      when(repo.getStylistProfile).thenAnswer((_) async => _ok(_profile()));
      await cubit.getProfileDetails();
      await pump(
        tester,
        BlocBuilder<SellerProfileMgtCubit, SellerProfileMgtState>(
          builder: (context, state) => Column(
            children: [
              const StylistAccountStatusBanner(),
              SellerProfileCompletedCompactView(
                profileCompleteness:
                    state.profileDetails.data!.profileCompleteness!,
                account: state.stylistAccount,
              ),
            ],
          ),
        ),
      );

      expect(find.text('Your account is inactive'), findsOneWidget);
      expect(find.text('75%'), findsOneWidget);
      expect(
        find.text('Next step: Upload a profile picture'),
        findsOneWidget,
      );
      expect(find.text('3 steps left to complete:'), findsOneWidget);
    });

    testWidgets('complete and approved but unavailable: no inactive warning',
        (tester) async {
      when(repo.getStylistProfile).thenAnswer(
        (_) async => _ok(_profile(missing: const {})),
      );
      await cubit.getProfileDetails();
      await pump(tester, const StylistAccountStatusBanner());

      expect(find.text('Your account is inactive'), findsNothing);
      expect(find.text('You are currently unavailable'), findsOneWidget);

      when(repo.getStylistProfile).thenAnswer(
        (_) async => _ok(_profile(missing: const {}, available: true)),
      );
      await cubit.getProfileDetails(true);
      await tester.pump();

      expect(cubit.state.stylistAccount?.isActive, isTrue);
      expect(find.byKey(const Key('stylist_account_banner')), findsNothing);
    });

    testWidgets('pending with a complete profile shows awaiting approval',
        (tester) async {
      when(repo.getStylistProfile).thenAnswer(
        (_) async => _ok(_profile(missing: const {}, approval: 'pending')),
      );
      await cubit.getProfileDetails();
      await pump(tester, const StylistAccountStatusBanner());

      expect(find.text('Awaiting approval'), findsOneWidget);
      expect(find.text('Your account is inactive'), findsNothing);
      expect(cubit.state.stylistAccount?.percentComplete, 100);
    });

    test('next-step routes match the backend keys', () {
      expect(stylistRequirementRoute('user_avatar'),
          isA<SellerProfileManagementRoute>());
      expect(stylistRequirementRoute('user_banner'),
          isA<SellerProfileManagementRoute>());
      expect(stylistRequirementRoute('works'),
          isA<SellerProfileVerificationRoute>());
    });
  });
}
