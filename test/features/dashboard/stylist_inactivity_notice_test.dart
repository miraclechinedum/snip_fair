import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snip_fair/core/data/models/remote/simple_response.dart';
import 'package:snip_fair/core/data/models/server_error.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/stylist_account/stylist_account_status.dart';
import 'package:snip_fair/core/domain/entities/stylist_profile_details/stylist_profile_details.dart';
import 'package:snip_fair/core/domain/entities/user/user.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/utils/preferences/inactivity_notice_store.dart';
import 'package:snip_fair/features/account/seller/profile_management/cubit/seller_profile_mgt_cubit.dart';
import 'package:snip_fair/features/dashboard/widgets/stylist_account_status_banner.dart';

class _MockProfileRepository extends Mock implements ProfileRepository {}

class _MockAppCubit extends MockCubit<AppState> implements AppCubit {}

const _offAt = '2027-01-10T10:00:00+02:00';

/// `stylist_account` as `StylistActivation::status()` sends it.
Map<String, dynamic> _account({
  String state = 'unavailable',
  bool isActive = false,
  bool isAvailable = false,
  String? offReason = 'inactivity',
  String? offAt = _offAt,
}) =>
    {
      'is_active': isActive,
      'state': state,
      'verification_complete': true,
      'approval_status': 'approved',
      'is_available': isAvailable,
      'requirements': const <dynamic>[],
      'missing_requirements': const <dynamic>[],
      'message': 'Backend message for $state.',
      'availability_off_reason': offReason,
      'availability_off_at': offAt,
    };

StylistAccountStatus _status(Map<String, dynamic> json) =>
    StylistAccountStatus.tryParse(json)!;

ApiResult<StylistProfileDetails> _profile(Map<String, dynamic> account) =>
    ApiResult.success(
      data: StylistProfileDetails.fromJson({'stylist_account': account}),
    );

void main() {
  group('StylistAccountStatus off reason', () {
    test('parses the reason and moment availability was switched off', () {
      final status = _status(_account());
      expect(status.availabilityOffReason, 'inactivity');
      expect(status.availabilityOffAt, _offAt);
      expect(status.isOffForInactivity, isTrue);
    });

    test('only an unavailable account switched off by inactivity counts', () {
      expect(_status(_account(offReason: null)).isOffForInactivity, isFalse);
      expect(
        _status(_account(offReason: 'account_deactivated')).isOffForInactivity,
        isFalse,
      );
      expect(
        _status(_account(state: 'incomplete')).isOffForInactivity,
        isFalse,
      );
      final older = StylistAccountStatus.tryParse({
        'is_active': false,
        'state': 'unavailable',
      })!;
      expect(older.availabilityOffReason, isNull);
      expect(older.isOffForInactivity, isFalse);
    });
  });

  group('inactivity notice', () {
    late _MockProfileRepository repo;
    late SellerProfileMgtCubit cubit;
    late _MockAppCubit appCubit;
    late InactivityNoticeStore store;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      store = InactivityNoticeStore(await SharedPreferences.getInstance());
      repo = _MockProfileRepository();
      cubit = SellerProfileMgtCubit(repo);
      appCubit = _MockAppCubit();
      when(() => appCubit.state).thenReturn(
        const AppState.authenticated(
          user: User(id: 7, role: 'stylist', email: 'stylist@example.com'),
        ),
      );
    });
    tearDown(() => cubit.close());

    Future<void> pump(WidgetTester tester) async {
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
              BlocProvider.value(value: cubit),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: StylistAccountStatusBanner(noticeStore: store),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    void stubUpdate(Future<ApiResult<SimpleResponse>> Function() answer) {
      when(
        () => repo.updateAvailability(isAvailable: any(named: 'isAvailable')),
      ).thenAnswer((_) => answer());
    }

    String? resultText(WidgetTester tester) {
      final finder = find.byKey(const Key('stylist_inactivity_result'));
      return finder.evaluate().isEmpty
          ? null
          : tester.widget<Text>(finder).data;
    }

    testWidgets('explains the inactivity switch-off without changing anything',
        (tester) async {
      when(repo.getStylistProfile)
          .thenAnswer((_) async => _profile(_account()));
      cubit.seedStylistAccount(_status(_account()));
      await pump(tester);
      await cubit.getProfileDetails(true);
      await tester.pump();

      expect(
          find.byKey(const Key('stylist_inactivity_notice')), findsOneWidget,);
      expect(
        find.text('Your profile was hidden because of inactivity'),
        findsOneWidget,
      );
      expect(find.textContaining("hadn't used Snipfair for 30 days"),
          findsOneWidget,);
      expect(
        find.text(
          'Your account is still active and approved. Nothing else has '
          'changed.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('every existing requirement is met'),
          findsOneWidget,);
      expect(find.text('Enable Availability'), findsOneWidget);
      // The generic card is replaced, not shown twice.
      expect(find.byKey(const Key('stylist_account_banner')), findsNothing);
      // Showing it (and refreshing the profile) never switches anything on.
      verifyNever(
        () => repo.updateAvailability(isAvailable: any(named: 'isAvailable')),
      );
    });

    testWidgets(
        'Enable Availability calls the existing API and reports the '
        'confirmed result', (tester) async {
      stubUpdate(
        () async => ApiResult.success(data: SimpleResponse.fromJson({})),
      );
      when(repo.getStylistProfile).thenAnswer(
        (_) async => _profile(
          _account(
            state: 'active',
            isActive: true,
            isAvailable: true,
            offReason: null,
            offAt: null,
          ),
        ),
      );
      cubit.seedStylistAccount(_status(_account()));
      await pump(tester);

      await tester.tap(find.text('Enable Availability'));
      await tester.pumpAndSettle();

      verify(() => repo.updateAvailability(isAvailable: true)).called(1);
      verify(repo.getStylistProfile).called(1);
      expect(
        resultText(tester),
        'Availability is on. Customers can find and book you again.',
      );
      expect(find.byKey(const Key('stylist_inactivity_notice')), findsNothing);
    });

    testWidgets(
        'available but not yet listable: never claims the profile is visible',
        (tester) async {
      stubUpdate(
        () async => ApiResult.success(data: SimpleResponse.fromJson({})),
      );
      // The backend stored availability but the account is not active yet.
      when(repo.getStylistProfile).thenAnswer(
        (_) async => _profile(
          _account(
            state: 'pending_approval',
            isAvailable: true,
            offReason: null,
            offAt: null,
          ),
        ),
      );
      cubit.seedStylistAccount(_status(_account()));
      await pump(tester);

      await tester.tap(find.text('Enable Availability'));
      await tester.pumpAndSettle();

      final text = resultText(tester)!;
      expect(text, contains('once every listing requirement is met'));
      expect(text, isNot(contains('can find')));
    });

    testWidgets('a refused or failed request keeps the notice and says why',
        (tester) async {
      stubUpdate(
        () async => const ApiResult.failure(
          error: RemoteException.serverError(
            422,
            ServerError(
              message: 'Identity verification is required before you can '
                  'take bookings.',
            ),
          ),
        ),
      );
      when(repo.getStylistProfile)
          .thenAnswer((_) async => _profile(_account()));
      cubit.seedStylistAccount(_status(_account()));
      await pump(tester);

      await tester.tap(find.text('Enable Availability'));
      await tester.pumpAndSettle();

      final text = resultText(tester)!;
      expect(text, isNot(contains('Availability is on')));
      expect(text, isNotEmpty);
      expect(
          find.byKey(const Key('stylist_inactivity_notice')), findsOneWidget,);
      expect(cubit.state.stylistAccount?.isAvailable, isFalse);
    });

    testWidgets('shows a loading state and ignores taps while it runs',
        (tester) async {
      final pending = Completer<ApiResult<SimpleResponse>>();
      stubUpdate(() => pending.future);
      when(repo.getStylistProfile)
          .thenAnswer((_) async => _profile(_account()));
      cubit.seedStylistAccount(_status(_account()));
      await pump(tester);

      await tester.tap(find.text('Enable Availability'));
      await tester.pump();

      expect(
        find.descendant(
          of: find.byKey(const Key('stylist_inactivity_enable')),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('stylist_inactivity_enable')));
      verify(() => repo.updateAvailability(isAvailable: true)).called(1);

      pending.complete(ApiResult.success(data: SimpleResponse.fromJson({})));
      await tester.pumpAndSettle();
    });

    testWidgets(
        'Not now: acknowledged for this switch-off only, never re-shown for it',
        (tester) async {
      cubit.seedStylistAccount(_status(_account()));
      await pump(tester);

      await tester.tap(find.byKey(const Key('stylist_inactivity_dismiss')));
      await tester.pump();

      expect(find.byKey(const Key('stylist_inactivity_notice')), findsNothing);
      // The ordinary card stays, so availability can still be turned on.
      expect(find.byKey(const Key('stylist_account_banner')), findsOneWidget);
      expect(find.text('Turn on availability'), findsOneWidget);
      expect(store.isAcknowledged('7', _offAt), isTrue);
      verifyNever(
        () => repo.updateAvailability(isAvailable: any(named: 'isAvailable')),
      );

      // Next launch, same switch-off: still acknowledged.
      await tester.pumpWidget(const SizedBox());
      await pump(tester);
      expect(find.byKey(const Key('stylist_inactivity_notice')), findsNothing);

      // Switched off again later: explained again.
      cubit.seedStylistAccount(
        _status(_account(offAt: '2027-03-01T08:00:00+02:00')),
      );
      await tester.pump();
      expect(
          find.byKey(const Key('stylist_inactivity_notice')), findsOneWidget,);
    });

    testWidgets('other reasons keep the ordinary unavailable card',
        (tester) async {
      cubit.seedStylistAccount(_status(_account(offReason: null)));
      await pump(tester);

      expect(find.byKey(const Key('stylist_inactivity_notice')), findsNothing);
      expect(find.text('You are currently unavailable'), findsOneWidget);
    });
  });
}
