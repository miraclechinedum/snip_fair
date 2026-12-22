import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/domain/entities/seller_portfolio_list/seller_portfolio_list.dart';
import 'package:snip_fair/core/domain/entities/stylist_list/stylist_list.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/widgets/verified_badge.dart';
import 'package:snip_fair/core/utils/environment/environment.dart';
import 'package:snip_fair/features/explore/cubit/explore_cubit.dart';
import 'package:snip_fair/features/explore/views/explore_main_screen.dart';

/// Contract between GET /api/customer/stylist/list and the app's StylistList.
///
/// The row below has exactly the keys and JSON types production returned on
/// 2026-12-07 (values are fake). Written after the "verified stylists
/// disappeared" report: it shows the app keeps every row the backend sends,
/// with or without the identity badge.
Map<String, dynamic> _productionShapedRow(
  int id,
  String business, {
  bool identityVerified = false,
}) =>
    {
      'id': id,
      'name': 'Stylist $id',
      'first_name': 'Stylist',
      'last_name': '$id',
      'gender': 'female',
      'country': 'South Africa',
      'bio': 'Fake bio',
      'type': 'individual',
      'role': 'stylist',
      'avatar': 'avatars/fake.png',
      'created_at': '2026-01-01T00:00:00.000000Z',
      'updated_at': '2026-12-01T00:00:00.000000Z',
      'deleted_at': null,
      'is_featured': false,
      'categories': [
        {'id': 3, 'name': 'Braids'},
      ],
      'portfolio_visits_count': 12,
      'profile_visits_count': 40,
      'years_of_experience': 5,
      'average_rating': 4.5,
      'reviews_count': 2,
      'portfolio_likes_count': 1,
      'profile_likes_count': 3,
      'trending': 0,
      'appointments_count': 4,
      'completed_appointments_count': 3,
      'min_price': 150,
      'max_price': 600,
      'distance': null,
      'favourite': false,
      'subscription_status': 'active',
      'availability': {
        'availability': 'Available today',
        'response_time': 'Within 1 hour',
        'next_available': 'Today',
      },
      'plan': 'basic',
      'stylist_profile': {
        'id': id * 10,
        // Production sends user_id as a string.
        'user_id': '$id',
        'business_name': business,
        'years_of_experience': 5,
        'visits_count': 40,
        'status': 'approved',
        'is_available': true,
        'created_at': '2026-01-01T00:00:00.000000Z',
        'updated_at': '2026-12-01T00:00:00.000000Z',
        'banner': 'banners/fake.png',
        'socials': <dynamic>[],
        'works': <dynamic>[],
      },
      'stylist_certifications': <dynamic>[],
      'response_time': 'Within 1 hour',
      'next_available': 'Today',
      'media_urls': <String>['https://example.test/fake.png'],
      'identity_verified': identityVerified,
    };

Map<String, dynamic> _page(List<Map<String, dynamic>> rows) => {
      'data': rows,
      'path': 'https://snipfair.com/api/customer/stylist/list',
      'per_page': 10,
      'next_cursor': null,
      'next_page_url': null,
      'prev_cursor': null,
      'prev_page_url': null,
    };

class _MockRepo extends Mock implements AppointmentRepository {}

void main() {
  group('StylistList parses the production response', () {
    test('every row is kept, verified or not', () {
      final list = StylistList.fromJson(
        _page([
          _productionShapedRow(1, 'Alpha Studio'),
          _productionShapedRow(2, 'Beta Studio', identityVerified: true),
        ]),
      );

      expect(list.data, hasLength(2));
      expect(list.data!.map((s) => s.id), [1, 2]);
      expect(list.data![0].identityVerified, isFalse);
      expect(list.data![1].identityVerified, isTrue);
      expect(list.data![0].stylistProfile?.businessName, 'Alpha Studio');
      expect(list.data![0].distance, isNull);
      expect(list.perPage, 10);
      expect(list.nextCursor, isNull);
    });

    test('fields an older backend omits are optional', () {
      final row = _productionShapedRow(1, 'Alpha Studio')
        ..remove('identity_verified')
        ..remove('availability')
        ..remove('categories');
      final list = StylistList.fromJson(_page([row]));

      expect(list.data, hasLength(1));
      expect(list.data!.single.identityVerified, isNull);
      expect(list.data!.single.bookable, isNull);
      expect(list.data!.single.profileAccess, isNull);
    });

    test('an empty page parses to an empty list', () {
      expect(StylistList.fromJson(_page([])).data, isEmpty);
      expect(StylistList.fromJson(const {}).data, isNull);
    });
  });

  group('Explore shows what the backend returns', () {
    setUpAll(() async {
      await Environment().initConfig(Environment.dev, flavor: 'development');
    });

    testWidgets('unverified stylists are shown, only the verified one badged',
        (tester) async {
      final repo = _MockRepo();
      when(
        () => repo.customerFetchStylists(
          query: any(named: 'query'),
          categoryId: any(named: 'categoryId'),
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
          sort: any(named: 'sort'),
          favourite: any(named: 'favourite'),
          topRated: any(named: 'topRated'),
          online: any(named: 'online'),
          highestRated: any(named: 'highestRated'),
          lowestPrice: any(named: 'lowestPrice'),
          minPrice: any(named: 'minPrice'),
          maxPrice: any(named: 'maxPrice'),
        ),
      ).thenAnswer(
        (_) async => ApiResult.success(
          data: StylistList.fromJson(
            _page([
              _productionShapedRow(1, 'Alpha Studio'),
              _productionShapedRow(2, 'Beta Studio', identityVerified: true),
            ]),
          ),
        ),
      );
      when(
        () => repo.customerFetchPortfolioList(
          query: any(named: 'query'),
          categoryId: any(named: 'categoryId'),
          stylistId: any(named: 'stylistId'),
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
          sort: any(named: 'sort'),
          favourite: any(named: 'favourite'),
          topRated: any(named: 'topRated'),
          online: any(named: 'online'),
          highestRated: any(named: 'highestRated'),
          lowestPrice: any(named: 'lowestPrice'),
          minPrice: any(named: 'minPrice'),
          maxPrice: any(named: 'maxPrice'),
        ),
      ).thenAnswer(
        (_) async => ApiResult.success(
          data: SellerPortfolioList.fromJson(
            {'data': <dynamic>[], 'per_page': 10, 'next_cursor': null},
          ),
        ),
      );
      final cubit = ExploreCubit(repo);
      addTearDown(cubit.close);

      tester.view
        ..physicalSize = const Size(390 * 3, 844 * 3)
        ..devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, __) => MaterialApp(
            home: BlocProvider.value(
              value: cubit,
              child: const ExploreMainScreen(),
            ),
          ),
        ),
      );
      unawaited(cubit.loadAll());
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('explore_empty')), findsNothing);
      expect(find.byKey(const Key('explore_error')), findsNothing);
      expect(find.text('Stylist 1', skipOffstage: false), findsWidgets);
      expect(find.text('Stylist 2', skipOffstage: false), findsWidgets);

      final badges = tester
          .widgetList<VerifiedBadge>(
            find.byType(VerifiedBadge, skipOffstage: false),
          )
          .toList();
      expect(badges, isNotEmpty);
      // Rendered for both stylists; visible only for the verified one.
      expect(badges.where((b) => b.verified ?? false), isNotEmpty);
      expect(badges.where((b) => !(b.verified ?? false)), isNotEmpty);
    });
  });
}
