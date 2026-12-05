import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/utils/environment/environment.dart';
import 'package:snip_fair/core/data/models/server_error.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/domain/entities/seller_portfolio_list/seller_portfolio_list.dart';
import 'package:snip_fair/core/domain/entities/stylist_list/stylist_list.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/utils/base/process_state.dart';
import 'package:snip_fair/features/explore/cubit/explore_cubit.dart';
import 'package:snip_fair/features/explore/views/explore_main_screen.dart';

class _MockRepo extends Mock implements AppointmentRepository {}

/// A public stylist entry, shaped like PublicStylistResource (fake data).
Map<String, dynamic> _stylist(int id, String business, {double? distance}) => {
      'id': id,
      'name': 'Stylist $id',
      'first_name': 'Stylist',
      'last_name': '$id',
      'role': 'stylist',
      'avatar': null,
      'distance': distance,
      'average_rating': 4.5,
      'reviews_count': 2,
      'media_urls': <String>[],
      'stylist_profile': {
        'id': id * 10,
        'business_name': business,
        'status': 'approved',
        'is_available': true,
        'banner': null,
      },
    };

StylistList _stylists(List<Map<String, dynamic>> data) =>
    StylistList.fromJson({'data': data, 'per_page': 10, 'next_cursor': null});

SellerPortfolioList _portfolios([List<Map<String, dynamic>> data = const []]) =>
    SellerPortfolioList.fromJson(
      {'data': data, 'per_page': 10, 'next_cursor': null},
    );

const _serverError = ApiResult<StylistList>.failure(
  error: RemoteException.serverError(
    500,
    ServerError(message: 'Server Error'),
  ),
);

void _stubStylists(
  _MockRepo repo,
  Future<ApiResult<StylistList>> Function() answer,
) {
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
  ).thenAnswer((_) => answer());
}

void _stubPortfolios(
  _MockRepo repo,
  Future<ApiResult<SellerPortfolioList>> Function() answer,
) {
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
  ).thenAnswer((_) => answer());
}

void main() {
  setUpAll(() async {
    await Environment().initConfig(Environment.dev, flavor: 'development');
  });

  // ---------------------------------------------------------------- state

  group('ExploreState.pageStatus', () {
    final some = ProcessState<StylistList>.success(
      _stylists([_stylist(1, 'A Studio')]),
    );
    final none = ProcessState<StylistList>.success(_stylists([]));
    const failed = ProcessState<StylistList>.error('boom');

    test('nothing requested yet counts as loading, never blank', () {
      expect(
        const ExploreState.initial().pageStatus,
        ExplorePageStatus.loading,
      );
    });

    test('content, partial failure, empty and error are told apart', () {
      const base = ExploreState.initial();
      final emptyTrending =
          base.copyWith(trendingServices: const ProcessState.success([]));

      expect(
        emptyTrending
            .copyWith(topRated: none, nearByStylists: some, mostPopular: none)
            .pageStatus,
        ExplorePageStatus.content,
      );
      expect(
        emptyTrending
            .copyWith(topRated: none, nearByStylists: some, mostPopular: failed)
            .pageStatus,
        ExplorePageStatus.partialError,
      );
      expect(
        emptyTrending
            .copyWith(topRated: none, nearByStylists: none, mostPopular: none)
            .pageStatus,
        ExplorePageStatus.empty,
      );
      final allFailed = emptyTrending.copyWith(
        topRated: failed,
        nearByStylists: failed,
        mostPopular: failed,
      );
      expect(allFailed.pageStatus, ExplorePageStatus.error);
      expect(allFailed.firstError, 'boom');
    });
  });

  // ---------------------------------------------------------------- screen

  group('Explore screen', () {
    late _MockRepo repo;
    late ExploreCubit cubit;

    setUp(() {
      repo = _MockRepo();
      cubit = ExploreCubit(repo);
      _stubPortfolios(repo, () async => ApiResult.success(data: _portfolios()));
    });
    tearDown(() => cubit.close());

    Future<void> pump(WidgetTester tester, {bool load = true}) async {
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
      if (load) {
        unawaited(cubit.loadAll());
        await tester.pumpAndSettle();
      }
    }

    testWidgets('valid results are rendered, with no status message',
        (tester) async {
      _stubStylists(
        repo,
        () async => ApiResult.success(
          data: _stylists([
            _stylist(1, 'Alpha Studio'),
            _stylist(2, 'Beta Studio', distance: 3.4),
          ]),
        ),
      );
      await pump(tester);

      expect(find.text('NearBy'), findsOneWidget);
      expect(find.text('Most popular'), findsOneWidget);
      expect(find.byKey(const Key('explore_empty')), findsNothing);
      expect(find.byKey(const Key('explore_error')), findsNothing);
      expect(find.byKey(const Key('explore_loading')), findsNothing);
    });

    testWidgets('a customer without a location still gets the stylists',
        (tester) async {
      // Same list, distance unknown (null) for every stylist.
      _stubStylists(
        repo,
        () async => ApiResult.success(
          data: _stylists([
            _stylist(1, 'Alpha Studio'),
            _stylist(2, 'Beta Studio'),
          ]),
        ),
      );
      await pump(tester);

      expect(find.text('NearBy'), findsOneWidget);
      expect(find.text('0 km'), findsNothing, reason: 'no fake distance');
      expect(find.byKey(const Key('explore_empty')), findsNothing);
    });

    testWidgets('loading shows a spinner instead of a blank page',
        (tester) async {
      final pending = Completer<ApiResult<StylistList>>();
      _stubStylists(repo, () => pending.future);
      _stubPortfolios(
        repo,
        () => Completer<ApiResult<SellerPortfolioList>>().future,
      );
      await pump(tester, load: false);
      unawaited(cubit.loadAll());
      await tester.pump();

      expect(find.byKey(const Key('explore_loading')), findsOneWidget);
      expect(find.text('Finding stylists…'), findsOneWidget);

      pending.complete(ApiResult.success(data: _stylists([])));
    });

    testWidgets('failures show the reason and retry reloads', (tester) async {
      var fail = true;
      _stubStylists(
        repo,
        () async => fail
            ? _serverError
            : ApiResult.success(data: _stylists([_stylist(1, 'Alpha Studio')])),
      );
      _stubPortfolios(
        repo,
        () async => const ApiResult.failure(
          error: RemoteException.timeoutError(),
        ),
      );
      await pump(tester);

      expect(find.byKey(const Key('explore_error')), findsOneWidget);
      expect(find.text("We couldn't load stylists"), findsOneWidget);
      expect(find.byKey(const Key('explore_retry')), findsOneWidget);

      fail = false;
      await tester.tap(find.byKey(const Key('explore_retry')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('explore_error')), findsNothing);
      expect(find.text('NearBy'), findsOneWidget);
      expect(
        find.byKey(const Key('explore_partial_error')),
        findsOneWidget,
        reason: 'trending styles still failed',
      );
    });

    testWidgets('genuinely no stylists shows an explanation', (tester) async {
      _stubStylists(
        repo,
        () async => ApiResult.success(data: _stylists([])),
      );
      await pump(tester);

      expect(find.byKey(const Key('explore_empty')), findsOneWidget);
      expect(find.text('No stylists available right now'), findsOneWidget);
    });

    testWidgets('pull to refresh waits for every request', (tester) async {
      _stubStylists(
        repo,
        () async => ApiResult.success(data: _stylists([])),
      );
      await pump(tester);
      clearInteractions(repo);

      await cubit.loadAll();

      verify(
        () => repo.customerFetchStylists(
          perPage: any(named: 'perPage'),
          sort: any(named: 'sort'),
          topRated: any(named: 'topRated'),
        ),
      ).called(4);
      verify(
        () => repo.customerFetchPortfolioList(
          sort: any(named: 'sort'),
          perPage: any(named: 'perPage'),
        ),
      ).called(1);
    });
  });

  // ---------------------------------------------------------------- accounts

  group('account switching', () {
    late _MockRepo customerA;
    late _MockRepo customerB;
    late _MockRepo active;

    setUp(() {
      customerA = _MockRepo();
      customerB = _MockRepo();
      for (final r in [customerA, customerB]) {
        _stubPortfolios(r, () async => ApiResult.success(data: _portfolios()));
      }
      _stubStylists(
        customerA,
        () async => ApiResult.success(
          data: _stylists([_stylist(1, 'Alpha Studio', distance: 2.1)]),
        ),
      );
      _stubStylists(
        customerB,
        () async => ApiResult.success(
          data: _stylists([_stylist(2, 'Beta Studio')]),
        ),
      );
      active = customerA;
      if (getIt.isRegistered<ExploreCubit>()) {
        getIt.unregister<ExploreCubit>();
      }
      getIt.registerFactory<ExploreCubit>(() => ExploreCubit(active));
    });
    tearDown(() => getIt.unregister<ExploreCubit>());

    Future<void> showExploreRoute(WidgetTester tester, String session) async {
      tester.view
        ..physicalSize = const Size(390 * 3, 844 * 3)
        ..devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      // A new session replaces the whole main route, so the Explore route
      // (and its cubit) is built again: keyed by session here.
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, __) => MaterialApp(
            key: ValueKey(session),
            home: Builder(
              builder: (context) =>
                  const ExploreMainScreen().wrappedRoute(context),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets("the next customer gets a fresh load, never the last one's",
        (tester) async {
      await showExploreRoute(tester, 'customer A');
      expect(find.text('Alpha Studio'), findsWidgets);

      active = customerB; // signed out, customer B signs in
      await showExploreRoute(tester, 'customer B');

      expect(find.text('Beta Studio'), findsWidgets);
      expect(find.text('Alpha Studio'), findsNothing);
      verify(
        () => customerB.customerFetchStylists(
          perPage: any(named: 'perPage'),
          sort: any(named: 'sort'),
          topRated: any(named: 'topRated'),
        ),
      ).called(4);
    });
  });
}
