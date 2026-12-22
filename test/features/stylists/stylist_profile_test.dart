import 'dart:async';
import 'dart:convert';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/models/server_error.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/customer_appointment.dart';
import 'package:snip_fair/core/domain/entities/seller_details/seller_details.dart';
import 'package:snip_fair/core/domain/entities/seller_portfolio_list/seller_portfolio_list.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/utils/environment/environment.dart';
import 'package:snip_fair/features/appointments/customer_appointments/views/appointements_main_screen.dart';
import 'package:snip_fair/features/explore/widgets/default_stylist_card.dart';
import 'package:snip_fair/features/explore/widgets/popular_styles_card.dart';
import 'package:snip_fair/features/stylists/stylist_profile/cubit/stylist_seller_details_cubit.dart';
import 'package:snip_fair/features/stylists/stylist_profile/stylist_profile_display.dart';
import 'package:snip_fair/features/stylists/stylist_profile/views/stylist_seller_details_screen.dart';

class _MockRepo extends Mock implements AppointmentRepository {}

class _MockAppCubit extends MockCubit<AppState> implements AppCubit {}

/// GET /api/customer/stylist/{id}: the complete public profile (fake data,
/// shaped like CustomerApiController::getStylist).
Map<String, dynamic> _profileJson({int id = 42}) => {
      'id': id,
      'name': 'Thandi Mokoena',
      'first_name': 'Thandi',
      'last_name': 'Mokoena',
      'role': 'stylist',
      'avatar': null,
      'country': 'Cape Town, South Africa',
      'bio': 'Braids and natural hair care.',
      'average_rating': 4.8,
      'reviews_count': 12,
      'completed_appointments_count': 37,
      'years_of_experience': 6,
      'min_price': 150,
      'max_price': 900,
      'response_time': '2 hrs',
      'next_available': 'Tomorrow, 10:00',
      'favourite': false,
      'stylist_profile': {
        'id': id * 10,
        'user_id': id,
        'business_name': 'Thandi Hair Studio',
        'years_of_experience': 6,
        'status': 'approved',
        'is_available': true,
        'banner': null,
      },
      'stylist_certifications': <Object>[],
      'working_hours': [
        {'day': 'monday', 'available': true},
      ],
    };

/// The same stylist as an appointment carries it (customer appointment list:
/// `stylist_id` plus the CounterpartyUserResource subset; no profile stats).
Map<String, dynamic> _appointmentJson({Object? stylistId = 42}) => {
      'id': 7,
      'status': 'completed',
      if (stylistId != null) 'stylist_id': stylistId,
      'stylist': {
        'id': 42,
        'name': 'Thandi Mokoena',
        'first_name': 'Thandi',
        'last_name': 'Mokoena',
        'stylist_profile': {
          'id': 420,
          'user_id': 42,
          'business_name': 'Thandi Hair Studio',
        },
      },
    };

const _publicTabs = [
  'About',
  'Services & Pricing',
  'Portfolio & Work Samples',
  'Reviews',
];

const _notice = 'This stylist is no longer accepting bookings.';

/// The historical profile (HistoricalStylistResource, not yet deployed): only
/// these keys, plus profile_access and bookable.
Map<String, dynamic> _historicalJson({int id = 42}) => {
      'id': id,
      'name': 'Thandi Mokoena',
      'first_name': 'Thandi',
      'last_name': 'Mokoena',
      'avatar': null,
      'role': 'stylist',
      'bio': 'Braids and natural hair care.',
      'stylist_profile': {
        'id': id * 10,
        'user_id': id,
        'business_name': 'Thandi Hair Studio',
        'years_of_experience': 6,
        'bio': null,
        'banner': null,
      },
      'identity_verified': false,
      'profile_access': 'historical',
      'bookable': false,
    };

SellerPortfolioList _noPortfolios() => SellerPortfolioList.fromJson(
      {'data': <Object>[], 'per_page': 10, 'next_cursor': null},
    );

const _notFound = RemoteException.serverError(
  404,
  ServerError(message: 'Not found'),
);

void _stubPortfolios(_MockRepo repo) {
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
  ).thenAnswer((_) async => ApiResult.success(data: _noPortfolios()));
}

Future<StylistSellerDetailsCubit> _opened(
  _MockRepo repo, {
  String? id,
  SellerDetails? seller,
}) async {
  final cubit = StylistSellerDetailsCubit(repo)..init(id: id, seller: seller);
  await pumpEventQueue();
  return cubit;
}

void main() {
  setUpAll(() async {
    await Environment().initConfig(Environment.dev, flavor: 'development');
  });

  late _MockRepo repo;

  setUp(() {
    repo = _MockRepo();
    _stubPortfolios(repo);
    when(() => repo.customerFetchStylistById(any())).thenAnswer(
      (_) async =>
          ApiResult.success(data: SellerDetails.fromJson(_profileJson())),
    );
  });

  group('both entry points load the same complete profile', () {
    test('Explore (listed seller) fetches the complete profile by user id',
        () async {
      // The Explore card's entry has no profile stats of its own.
      final listed = SellerDetails.fromJson({'id': 42, 'name': 'Thandi'});

      final cubit = await _opened(repo, seller: listed);

      verify(() => repo.customerFetchStylistById('42')).called(1);
      final data = cubit.state.sellerDetails.data!;
      expect(cubit.state.sellerDetails.hasSuccess, isTrue);
      expect(data.name, 'Thandi Mokoena');
      expect(data.completedAppointmentsCount, 37);
      expect(data.stylistProfile?.yearsOfExperience, 6);
      expect(data.responseTime, '2 hrs');
      expect([data.minPrice, data.maxPrice], [150, 900]);
      expect(data.bio, isNotNull);
      await cubit.close();
    });

    test('Appointments fetches the same record with the same request',
        () async {
      final appointment = CustomerAppointment.fromJson(_appointmentJson());

      final fromAppointments =
          await _opened(repo, id: stylistUserIdOf(appointment));
      final fromExplore = await _opened(
        repo,
        seller: SellerDetails.fromJson({'id': 42}),
      );

      // Same stylist user id, same endpoint, same complete data.
      verify(() => repo.customerFetchStylistById('42')).called(2);
      expect(
        jsonEncode(fromAppointments.state.sellerDetails.data),
        jsonEncode(fromExplore.state.sellerDetails.data),
      );
      expect(fromAppointments.state.sellerDetails.data!.bio, isNotNull);
      await fromAppointments.close();
      await fromExplore.close();
    });

    test('the appointment resolves to the stylist USER id, not the profile id',
        () {
      final appointment = CustomerAppointment.fromJson(_appointmentJson());
      expect(stylistUserIdOf(appointment), '42');
      expect(
        StylistSellerDetailsCubit.resolveStylistId(
          seller: SellerDetails.fromJson(_profileJson()),
        ),
        '42',
      );
    });

    test('falls back to the loaded stylist when stylist_id is missing', () {
      final appointment =
          CustomerAppointment.fromJson(_appointmentJson(stylistId: null));
      expect(stylistUserIdOf(appointment), '42');
    });
  });

  group('no profile is never shown as an empty one', () {
    test('without any stylist id: an error, and nothing is requested',
        () async {
      final cubit = await _opened(repo);

      expect(cubit.state.sellerDetails.hasError, isTrue);
      expect(
        StylistSellerDetailsCubit.isProfileUnavailable(
          cubit.state.sellerDetails.error,
        ),
        isTrue,
      );
      verifyNever(() => repo.customerFetchStylistById(any()));
      await cubit.close();
    });

    test('a stylist without a public profile (404) is "not available"',
        () async {
      when(() => repo.customerFetchStylistById(any())).thenAnswer(
        (_) async => const ApiResult.failure(error: _notFound),
      );

      final cubit = await _opened(repo, id: '42');

      expect(cubit.state.sellerDetails.hasError, isTrue);
      expect(cubit.state.sellerDetails.data, isNull);
      expect(
        StylistSellerDetailsCubit.isProfileUnavailable(
          cubit.state.sellerDetails.error,
        ),
        isTrue,
      );
      await cubit.close();
    });

    test('retry loads the profile again after a network error', () async {
      var calls = 0;
      when(() => repo.customerFetchStylistById(any())).thenAnswer((_) async {
        calls++;
        return calls == 1
            ? const ApiResult.failure(
                error: RemoteException.serverError(
                  500,
                  ServerError(message: 'Server Error'),
                ),
              )
            : ApiResult.success(data: SellerDetails.fromJson(_profileJson()));
      });
      final cubit = await _opened(repo, id: '42');
      expect(cubit.state.sellerDetails.hasError, isTrue);

      await cubit.retry();
      await pumpEventQueue();

      expect(cubit.state.sellerDetails.hasSuccess, isTrue);
      verify(() => repo.customerFetchStylistById('42')).called(2);
      await cubit.close();
    });
  });

  group('display of a loaded profile', () {
    test('complete data', () {
      final seller = SellerDetails.fromJson(_profileJson());
      expect(StylistProfileDisplay.name(seller), 'Thandi Mokoena');
      expect(StylistProfileDisplay.initials(seller), 'TM');
      expect(StylistProfileDisplay.servicesCompleted(seller), '37+');
      expect(StylistProfileDisplay.experience(seller), '6+ years');
      expect(StylistProfileDisplay.responseTime(seller), '2 hrs');
      expect(StylistProfileDisplay.priceRange(seller), contains(' - '));
      expect(StylistProfileDisplay.priceRange(seller), isNot(contains('null')));
      expect(StylistProfileDisplay.location(seller), 'Cape Town, South Africa');
    });

    test('missing optional fields: unknown or hidden, never invented', () {
      final seller = SellerDetails.fromJson({'id': 42, 'first_name': 'Thandi'});
      expect(StylistProfileDisplay.name(seller), 'Thandi');
      expect(StylistProfileDisplay.initials(seller), 'T');
      expect(StylistProfileDisplay.servicesCompleted(seller), '—');
      expect(StylistProfileDisplay.experience(seller), '—');
      expect(StylistProfileDisplay.responseTime(seller), '—');
      expect(StylistProfileDisplay.priceRange(seller), 'Not listed');
      expect(StylistProfileDisplay.location(seller), isNull);
      expect(StylistProfileDisplay.nextAvailable(seller), isNull);
    });

    test('one price, zero values and a single year', () {
      final seller = SellerDetails.fromJson({
        'id': 1,
        'min_price': 200,
        'completed_appointments_count': 0,
        'stylist_profile': {'years_of_experience': 1},
      });
      expect(StylistProfileDisplay.priceRange(seller), isNot(contains('-')));
      expect(StylistProfileDisplay.priceRange(seller), contains('200'));
      expect(StylistProfileDisplay.servicesCompleted(seller), '0+');
      expect(StylistProfileDisplay.experience(seller), '1+ year');
    });
  });

  group('screen', () {
    late _MockAppCubit app;

    setUp(() {
      app = _MockAppCubit();
      when(() => app.state).thenReturn(const AppState.initial());
    });

    Future<StylistSellerDetailsCubit> pumpScreen(
      WidgetTester tester, {
      String? id,
    }) async {
      // A phone-sized screen (the header has fixed-height stat boxes).
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final cubit = StylistSellerDetailsCubit(repo)..init(id: id);
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, __) => MaterialApp(
            home: MultiBlocProvider(
              providers: [
                BlocProvider<AppCubit>.value(value: app),
                BlocProvider.value(value: cubit),
              ],
              child: StylistSellerDetailsScreen(id: id),
            ),
          ),
        ),
      );
      return cubit;
    }

    testWidgets('while loading: a spinner, never placeholder values',
        (tester) async {
      final pending = Completer<ApiResult<SellerDetails>>();
      when(() => repo.customerFetchStylistById(any()))
          .thenAnswer((_) => pending.future);

      final cubit = await pumpScreen(tester, id: '42');
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('N/A'), findsNothing);
      expect(find.textContaining('null'), findsNothing);
      expect(find.text('0+'), findsNothing);

      pending.complete(const ApiResult.failure(error: _notFound));
      await tester.pump();
      await cubit.close();
    });

    testWidgets('a loaded profile shows its real values, not placeholders',
        (tester) async {
      final cubit = await pumpScreen(tester, id: '42');
      await tester.pump();
      await tester.pump();

      expect(find.text('Thandi Mokoena'), findsOneWidget);
      expect(find.text('Thandi Hair Studio'), findsOneWidget);
      expect(find.text('37+'), findsOneWidget);
      expect(find.text('6+ years'), findsOneWidget);
      expect(find.text('2 hrs'), findsOneWidget);
      expect(find.text('Cape Town, South Africa'), findsOneWidget);
      expect(find.textContaining('null'), findsNothing);
      expect(find.text('N/A'), findsNothing);
      await cubit.close();
    });

    testWidgets('a profile the backend refuses shows "Profile not available"',
        (tester) async {
      when(() => repo.customerFetchStylistById(any())).thenAnswer(
        (_) async => const ApiResult.failure(error: _notFound),
      );

      final cubit = await pumpScreen(tester, id: '42');
      await tester.pump();
      await tester.pump();

      expect(find.text('Profile not available'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      expect(find.text('N/A'), findsNothing);
      expect(find.textContaining('null - null'), findsNothing);
      expect(find.textContaining('years'), findsNothing);
      expect(find.text('No about available'), findsNothing);
      await cubit.close();
    });

    testWidgets('a network error offers Retry, which loads the profile',
        (tester) async {
      var calls = 0;
      when(() => repo.customerFetchStylistById(any())).thenAnswer((_) async {
        calls++;
        return calls == 1
            ? const ApiResult.failure(
                error: RemoteException.serverError(
                  503,
                  ServerError(message: 'Server Error'),
                ),
              )
            : const ApiResult.failure(error: _notFound);
      });

      final cubit = await pumpScreen(tester, id: '42');
      await tester.pump();
      await tester.pump();
      expect(find.text("Couldn't load this profile"), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump();

      verify(() => repo.customerFetchStylistById('42')).called(2);
      expect(find.text('Profile not available'), findsOneWidget);
      await cubit.close();
    });

    void answerWith(Map<String, dynamic> json) {
      when(() => repo.customerFetchStylistById(any())).thenAnswer(
        (_) async => ApiResult.success(data: SellerDetails.fromJson(json)),
      );
    }

    Finder tab(String title) => find.descendant(
          of: find.byType(TabBar),
          matching: find.text(title),
        );

    testWidgets('a normal public profile keeps every tab and booking entry',
        (tester) async {
      final cubit = await pumpScreen(tester, id: '42');
      await tester.pump();
      await tester.pump();

      for (final title in _publicTabs) {
        expect(tab(title), findsOneWidget, reason: title);
      }
      expect(find.text('Historical profile'), findsNothing);
      expect(find.text(_notice), findsNothing);
      expect(find.text('Price range'), findsOneWidget);
      expect(find.byType(LikeItemWidget), findsOneWidget);
      verify(
        () => repo.customerFetchPortfolioList(
          query: any(named: 'query'),
          categoryId: any(named: 'categoryId'),
          stylistId: '42',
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
      ).called(1);
      await cubit.close();
    });

    testWidgets('null flags keep the normal public profile', (tester) async {
      answerWith({..._profileJson(), 'profile_access': null, 'bookable': null});

      final cubit = await pumpScreen(tester, id: '42');
      await tester.pump();
      await tester.pump();

      for (final title in _publicTabs) {
        expect(tab(title), findsOneWidget, reason: title);
      }
      expect(find.text('Historical profile'), findsNothing);
      expect(find.text(_notice), findsNothing);
      await cubit.close();
    });

    testWidgets('a historical profile: indicator, notice and its own fields',
        (tester) async {
      answerWith(_historicalJson());

      final cubit = await pumpScreen(tester, id: '42');
      await tester.pump();
      await tester.pump();

      expect(find.text('Historical profile'), findsOneWidget);
      expect(find.text(_notice), findsOneWidget);
      // The fields Laravel returns.
      expect(find.text('Thandi Mokoena'), findsOneWidget);
      expect(find.text('Thandi Hair Studio'), findsOneWidget);
      expect(find.text('6+ years experience'), findsOneWidget);
      expect(find.text('Braids and natural hair care.'), findsOneWidget);
      // Nothing invented: no rating, stats, prices, availability or hours.
      expect(find.textContaining('Reviews)'), findsNothing);
      expect(find.text('Price range'), findsNothing);
      expect(find.text('Not listed'), findsNothing);
      expect(find.text('—'), findsNothing);
      expect(find.text('Working Hours & Availability'), findsNothing);
      expect(find.text('Specialties'), findsNothing);
      expect(
        find.text('No education or certifications available'),
        findsNothing,
      );
      expect(find.text('N/A'), findsNothing);
      expect(find.textContaining('null'), findsNothing);
      expect(find.text('Customer Care'), findsOneWidget);
      await cubit.close();
    });

    testWidgets('a historical profile offers no booking, services or portfolio',
        (tester) async {
      answerWith(_historicalJson());

      final cubit = await pumpScreen(tester, id: '42');
      await tester.pump();
      await tester.pump();

      expect(tab('About'), findsOneWidget);
      expect(tab('Services & Pricing'), findsNothing);
      expect(tab('Portfolio & Work Samples'), findsNothing);
      expect(tab('Reviews'), findsNothing);
      expect(find.byType(ServicesListView), findsNothing);
      expect(find.byType(PortfolioView), findsNothing);
      expect(find.byType(PopularStyleCard), findsNothing);
      expect(find.byType(LikeItemWidget), findsNothing);
      // The services/portfolio list (where a booking starts) is not requested.
      verifyNever(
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
      );
      await cubit.close();
    });

    testWidgets('opening a booked stylist from Appointments shows their '
        'historical profile', (tester) async {
      answerWith(_historicalJson());
      final appointment = CustomerAppointment.fromJson(_appointmentJson());

      final cubit = await pumpScreen(tester, id: stylistUserIdOf(appointment));
      await tester.pump();
      await tester.pump();

      verify(() => repo.customerFetchStylistById('42')).called(1);
      expect(find.text('Historical profile'), findsOneWidget);
      expect(find.text('Thandi Mokoena'), findsOneWidget);
      await cubit.close();
    });
  });

  group('historical flags', () {
    test('parsed from a historical response', () {
      final seller = SellerDetails.fromJson(_historicalJson());
      expect(seller.profileAccess, 'historical');
      expect(seller.bookable, isFalse);
      expect(StylistProfileDisplay.isHistorical(seller), isTrue);
      expect(StylistProfileDisplay.canBook(seller), isFalse);
    });

    test('missing or null flags: an ordinary public profile', () {
      for (final json in [
        _profileJson(),
        {..._profileJson(), 'profile_access': null, 'bookable': null},
        {..._profileJson(), 'profile_access': 42, 'bookable': 'maybe'},
      ]) {
        final seller = SellerDetails.fromJson(json);
        expect(StylistProfileDisplay.isHistorical(seller), isFalse);
        expect(StylistProfileDisplay.canBook(seller), isTrue);
        expect(
          StylistProfileSections.of(seller).map((s) => s.title),
          _publicTabs,
        );
      }
      expect(StylistProfileDisplay.isHistorical(null), isFalse);
    });

    test('flags are tolerant of their JSON form', () {
      final seller = SellerDetails.fromJson(
        {'id': 1, 'profile_access': ' Historical ', 'bookable': 0},
      );
      expect(StylistProfileDisplay.isHistorical(seller), isTrue);
      expect(seller.bookable, isFalse);
      expect(
        SellerDetails.fromJson({'id': 1, 'bookable': 'true'}).bookable,
        isTrue,
      );
    });

    test('historical status is never inferred from missing fields', () {
      // A sparse public response (no stats, prices or hours) is NOT historical.
      final sparse = SellerDetails.fromJson({'id': 42, 'name': 'Thandi'});
      expect(StylistProfileDisplay.isHistorical(sparse), isFalse);
      expect(
        StylistProfileSections.of(sparse).map((s) => s.title),
        _publicTabs,
      );
    });

    test('tabs: historical shows About only; bookable false hides services',
        () {
      expect(
        StylistProfileSections.of(SellerDetails.fromJson(_historicalJson()))
            .map((s) => s.title),
        ['About'],
      );
      expect(
        StylistProfileSections.of(
          SellerDetails.fromJson({..._profileJson(), 'bookable': false}),
        ).map((s) => s.title),
        ['About', 'Portfolio & Work Samples', 'Reviews'],
      );
    });

    test('the historical profile does not request services or portfolio',
        () async {
      when(() => repo.customerFetchStylistById(any())).thenAnswer(
        (_) async =>
            ApiResult.success(data: SellerDetails.fromJson(_historicalJson())),
      );

      final cubit = await _opened(repo, id: '42');

      expect(cubit.state.sellerDetails.hasSuccess, isTrue);
      expect(cubit.state.sellePortfolio.isIdle, isTrue);
      await cubit.close();
    });
  });
}
