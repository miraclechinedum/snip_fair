import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/domain/entities/face_verification/face_verification.dart';
import 'package:snip_fair/core/domain/entities/user/user.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/presentation/widgets/app_text.dart';
import 'package:snip_fair/features/account/customer/profile_management/cubit/customer_profile_mgt_cubit.dart';
import 'package:snip_fair/features/account/face_verification/liveness_launcher.dart';
import 'package:snip_fair/features/account/face_verification/views/face_verification_screen.dart';
import 'package:snip_fair/features/account/identity_verification/views/identity_verification_screen.dart';
import 'package:snip_fair/features/account/seller/profile_management/cubit/seller_profile_mgt_cubit.dart';
import 'package:snip_fair/features/account/views/account_main_screen.dart';

class _MockProfileRepository extends Mock implements ProfileRepository {}

class _MockAppCubit extends MockCubit<AppState> implements AppCubit {}

/// A device that can run the camera flow (the host running the tests is not
/// iOS/Android, so the app's Veris launcher reports unsupported here).
class _SupportedLauncher implements LivenessLauncher {
  @override
  bool get isSupported => true;

  @override
  Future<LivenessRunResult> run(FaceVerificationSession session) async =>
      const LivenessRunResult(LivenessOutcome.canceled);

  @override
  Future<void> cancel() async {}
}

/// Menu entries, in order, as shipped before the identity cleanup minus
/// "Identity verification". Face verification is the
/// [FaceVerificationAccountTile] checked separately (it renders only where
/// the Veris SDK can run).
const _customerMenu = [
  'Account',
  'Change password',
  'Wallet',
  'My Favorites',
  'Billing Info',
  'Preferences',
  'Notification Settings',
  'Payment History',
  'My reviews',
  'Chats',
  'Disputes',
  'My safety reports',
  'Blocked users',
  'Support',
  'Privacy Policy',
  'Terms of Service',
  'Logout',
];

const _stylistMenu = [
  'Account',
  'Reviews about me',
  'Work',
  'Portfolio',
  'Social Links',
  'Earnings',
  'Payment Methods',
  'Availability',
  'Change password',
  'Chats',
  'Disputes',
  'My safety reports',
  'Blocked users',
  'Support',
  'Privacy Policy',
  'Terms of Service',
  'Logout',
];

void main() {
  late _MockProfileRepository repo;
  late _MockAppCubit appCubit;
  late CustomerProfileMgtCubit customerCubit;
  late SellerProfileMgtCubit sellerCubit;

  setUp(() {
    repo = _MockProfileRepository();
    appCubit = _MockAppCubit();
    customerCubit = CustomerProfileMgtCubit(repo);
    sellerCubit = SellerProfileMgtCubit(repo);
  });

  tearDown(() async {
    await customerCubit.close();
    await sellerCubit.close();
    await getIt.reset();
  });

  Future<void> pumpMenu(WidgetTester tester, {required String role}) async {
    when(() => appCubit.state).thenReturn(
      AppState.authenticated(
        user: User(role: role, email: '$role@example.com', name: 'Test User'),
      ),
    );
    tester.view
      ..physicalSize = const Size(390 * 3, 844 * 3)
      ..devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (_, __) => MultiBlocProvider(
          providers: [
            BlocProvider<AppCubit>.value(value: appCubit),
            BlocProvider.value(value: customerCubit),
            BlocProvider.value(value: sellerCubit),
          ],
          child: const MaterialApp(home: AccountMainScreen()),
        ),
      ),
    );
    await tester.pump();
  }

  List<String> menuTitles(WidgetTester tester) => tester
      .widgetList<ListTile>(find.byType(ListTile))
      .map((tile) => tile.title)
      .whereType<AppText>()
      .map((title) => title.text)
      .toList();

  for (final (role, expected) in [
    ('customer', _customerMenu),
    ('stylist', _stylistMenu),
  ]) {
    group('$role account menu', () {
      testWidgets('has no Identity verification entry', (tester) async {
        await pumpMenu(tester, role: role);

        expect(
          find.byKey(const Key('account-identity-verification')),
          findsNothing,
        );
        expect(find.text('Identity verification'), findsNothing);
        expect(find.byType(IdentityVerificationScreen), findsNothing);
      });

      testWidgets('keeps every other entry, in order', (tester) async {
        await pumpMenu(tester, role: role);

        expect(menuTitles(tester), expected);
      });

      testWidgets('keeps the Face verification entry, on the Veris launcher',
          (tester) async {
        await pumpMenu(tester, role: role);

        final faceTile = find.byType(FaceVerificationAccountTile);
        expect(faceTile, findsOneWidget);
        final tile = tester.widget<FaceVerificationAccountTile>(faceTile);
        expect(identical(tile.launcher, appLivenessLauncher), isTrue);
        expect((tile.title as AppText).text, 'Face verification');
        // Sits between the reviews entries and Chats, as before.
        final chatsTop = tester.getTopLeft(find.text('Chats')).dy;
        expect(tester.getTopLeft(faceTile).dy, lessThanOrEqualTo(chatsTop));
      });
    });
  }

  testWidgets(
      'Face verification (on a supported device) is visible and opens the '
      'face verification screen', (tester) async {
    await pumpMenu(tester, role: 'customer');
    final menuTile = tester.widget<FaceVerificationAccountTile>(
      find.byType(FaceVerificationAccountTile),
    );

    when(repo.getFaceVerification).thenAnswer(
      (_) async => const ApiResult.success(
        data: FaceVerificationStatus(
          status: FaceStatus.unverified,
          providerAvailable: true,
          canStart: true,
          consentVersion: '2026-11-face-v2',
        ),
      ),
    );
    getIt
      ..allowReassignment = true
      ..registerSingleton<ProfileRepository>(repo);

    // The same entry as the menu's, on a device where Veris can run.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FaceVerificationAccountTile(
            title: menuTile.title,
            launcher: _SupportedLauncher(),
          ),
        ),
      ),
    );
    final entry = find.byKey(const Key('account-face-verification'));
    expect(entry, findsOneWidget);
    expect(find.text('Face verification'), findsOneWidget);

    await tester.tap(entry);
    await tester.pumpAndSettle();

    expect(find.byType(FaceVerificationScreen), findsOneWidget);
    expect(find.byType(IdentityVerificationScreen), findsNothing);
    verify(repo.getFaceVerification).called(1);
  });
}
