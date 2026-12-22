import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/models/remote/simple_response.dart';
import 'package:snip_fair/core/data/models/server_error.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/domain/entities/apointment/appointment.dart';
import 'package:snip_fair/core/domain/entities/customer_reviews/customer_reviews.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/features/appointments/lifecycle/cubit/appointment_lifecycle_cubit.dart';
import 'package:snip_fair/features/appointments/stylist_appointments/details/cubit/seller_appointment_details_cubit.dart';
import 'package:snip_fair/features/appointments/stylist_appointments/details/views/seller_appointment_details_screen.dart';
import 'package:snip_fair/features/customer_reviews/views/my_reviews_screen.dart';
import 'package:snip_fair/features/customer_reviews/views/stylist_customer_profile_screen.dart';
import 'package:snip_fair/features/customer_reviews/views/stylist_reviews_screen.dart';
import 'package:snip_fair/features/customer_reviews/widgets/review_customer_sheet.dart';
import 'package:snip_fair/features/safety/cubit/blocked_users.dart';
import 'package:snip_fair/features/safety/data/safety_repository.dart';
import 'package:snip_fair/features/safety/services/appointment_location_provider.dart';
import 'package:snip_fair/features/safety/services/appointment_location_sharing_service.dart';
import 'package:snip_fair/features/safety/services/safety_platform.dart';

import '../../helpers/appointment_fixtures.dart' show v2StylistPayload;
import '../safety/safety_fakes.dart';

class _MockRepo extends Mock implements AppointmentRepository {}

/// The app always runs inside ScreenUtilInit (AppText sizes text with it).
Widget _app(Widget home) => ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, __) => MaterialApp(home: home),
    );

/// `GET /stylist/appointment/{id}/customer-profile`, as the backend sends it.
Map<String, dynamic> _profileJson({
  List<Map<String, dynamic>>? reviews,
  bool hasMore = false,
  int page = 1,
  Map<String, dynamic>? extra,
}) {
  final items = reviews ??
      [
        {
          'rating': 5,
          'categories': {
            'respectfulness': 5,
            'punctuality': 4,
            'communication': 5,
            'overall': 5,
          },
          'comment': 'Polite and on time',
          'reviewed_at': '2027-01-20T10:00:00+02:00',
          'verified_booking': true,
          'reviewer_label': 'Verified stylist',
        },
      ];
  return {
    'data': {
      'customer': {
        'display_name': 'Xena Customer',
        'avatar': null,
        'member_since': '2025-10',
        'identity_verified': true,
      },
      'rating_summary': {
        'average': items.isEmpty ? null : 5.0,
        'count': items.length,
        'categories': {
          'respectfulness': items.isEmpty ? null : 5.0,
          'punctuality': items.isEmpty ? null : 4.0,
          'communication': items.isEmpty ? null : 5.0,
          'overall': items.isEmpty ? null : 5.0,
        },
      },
      'reviews': {
        'data': items,
        'page': page,
        'per_page': 10,
        'has_more': hasMore,
      },
      'booking_history': {
        'completed': 4,
        'customer_cancellations': 1,
        'stylist_cancellations': 2,
        'platform_cancellations': 1,
        'unattributed_cancellations': 0,
        'mutual_cancellations_tracked': false,
        'verified_no_shows': null,
        'no_shows_tracked': false,
      },
      'current_booking': {
        'id': 42,
        'status': 'pending',
        'service': 'Knotless braids',
        'category': 'Braids',
        'date': '2027-02-04',
        'time': '10:00:00',
        'duration': '3h',
        'notes': 'Please bring curl cream',
        'address': null,
        'address_note': 'Shared once you accept the booking',
      },
      'access_ends_at': null,
      ...?extra,
    },
  };
}

StylistCustomerProfile _profile([Map<String, dynamic>? json]) =>
    StylistCustomerProfile.tryParse(json ?? _profileJson())!;

void main() {
  late _MockRepo repo;

  setUpAll(() {
    registerFallbackValue(
      const StylistCustomerReviewInput(
        overall: 1,
        respectfulness: 1,
        punctuality: 1,
        communication: 1,
      ),
    );
  });

  setUp(() => repo = _MockRepo());

  void stubProfile(
    Future<ApiResult<StylistCustomerProfile>> Function(int page) answer,
  ) {
    when(
      () => repo.getStylistCustomerProfile(any(), page: any(named: 'page')),
    ).thenAnswer((inv) => answer(inv.namedArguments[#page] as int));
  }

  Future<void> pumpProfile(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(390 * 3, 1600 * 3)
      ..devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(StylistCustomerProfileScreen(appointmentId: '42', repository: repo)),
    );
  }

  group('API response parsing', () {
    test('a full profile', () {
      final p = _profile();
      expect(p.displayName, 'Xena Customer');
      expect(p.identityVerified, isTrue);
      expect(p.ratingSummary.average, 5.0);
      expect(p.ratingSummary.count, 1);
      expect(p.ratingSummary.categories['punctuality'], 4.0);
      expect(p.reviews.items.single.reviewerLabel, 'Verified stylist');
      expect(p.reviews.items.single.verifiedBooking, isTrue);
      expect(p.reviews.items.single.categories['respectfulness'], 5);
      expect(p.reviews.items.single.id, isNull, reason: 'stylists get no ids');
      expect(p.history.customerCancellations, 1);
      expect(p.history.stylistCancellations, 2);
      expect(p.history.noShowsTracked, isFalse);
      expect(p.history.verifiedNoShows, isNull);
      expect(p.booking.notes, 'Please bring curl cream');
      expect(p.booking.address, isNull);
    });

    test('missing or malformed fields never crash', () {
      expect(StylistCustomerProfile.tryParse(null), isNull);
      expect(StylistCustomerProfile.tryParse('nope'), isNull);
      expect(
        StylistCustomerProfile.tryParse({'data': <String, dynamic>{}}),
        isNull,
      );
      final minimal = StylistCustomerProfile.tryParse({
        'data': {
          'customer': {'display_name': 'Sam'},
          'reviews': {
            'data': [
              'junk',
              {'comment': 'no rating'},
              {'rating': '4'},
            ],
          },
        },
      })!;
      expect(minimal.displayName, 'Sam');
      expect(minimal.ratingSummary.count, 0);
      expect(minimal.reviews.items.single.rating, 4);
      expect(minimal.history.completed, 0);
    });

    test('the customer collections parse apart', () {
      final received = ReceivedCustomerReviews.fromJson(const {
        'data': {
          'rating_summary': {'average': 4.5, 'count': 2},
          'reviews': {
            'data': [
              {'id': 7, 'rating': 4, 'comment': 'About me'},
            ],
          },
        },
      });
      expect(received.summary.count, 2);
      expect(received.reviews.items.single.id, 7);

      final written = WrittenStylistReviewPage.fromJson(const {
        'data': {
          'reviews': {
            'data': [
              {
                'id': 3,
                'appointment_id': 42,
                'rating': 5,
                'comment': 'Lovely braids',
                'business_name': 'Glow Studio',
                'published': false,
                'visible_from': '2027-02-15T10:00:00+02:00',
              },
            ],
            'has_more': false,
          },
        },
      });
      expect(written.items.single.published, isFalse);
      expect(written.items.single.businessName, 'Glow Studio');
    });

    test('the stylist review body', () {
      expect(
        const StylistCustomerReviewInput(
          overall: 4,
          respectfulness: 5,
          punctuality: 3,
          communication: 4,
          comment: '  Kind  ',
        ).toJson(),
        {
          'rating': 4,
          'respectfulness': 5,
          'punctuality': 3,
          'communication': 4,
          'comment': 'Kind',
        },
      );
    });
  });

  group('Stylist customer profile screen', () {
    testWidgets(
        'renders the customer, their rating, reviews about them and '
        'a compact history; never the booking itself', (tester) async {
      stubProfile((_) async => ApiResult.success(data: _profile()));
      await pumpProfile(tester);
      await tester.pumpAndSettle();

      expect(find.text('Xena Customer'), findsOneWidget);
      expect(find.text('Member since October 2025'), findsOneWidget);
      expect(find.byKey(const Key('customer-rating-summary')), findsOneWidget);
      expect(find.text('5.0'), findsWidgets);
      expect(find.text('1 review from stylists'), findsOneWidget);
      expect(find.text('Polite and on time'), findsOneWidget);
      expect(find.text('Verified stylist'), findsOneWidget);
      expect(find.text('Verified completed booking'), findsOneWidget);
      // Objective history: stylist/platform cancellations are not the
      // customer's, and no-shows are not claimed.
      expect(
        find.descendant(
          of: find.byKey(const Key('history-customer-cancellations')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('history-other-cancellations')),
          matching: find.text('3'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('history-completed')),
          matching: find.text('4'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('history-no-shows')),
          matching: find.text('Not tracked'),
        ),
        findsOneWidget,
      );
      // The explanation of other cancellations is a tap-to-show tooltip,
      // not a paragraph in the grid.
      final info = tester.widget<Tooltip>(
        find.byKey(const Key('history-other-cancellations-info')),
      );
      expect(info.message, contains('not counted against the customer'));
      expect(find.textContaining('not counted against'), findsNothing);
      // The booking the stylist came from is not repeated here.
      expect(find.text('This booking'), findsNothing);
      expect(find.text('Please bring curl cream'), findsNothing);
      expect(find.text('Knotless braids · Braids'), findsNothing);
      expect(find.text('Shared once you accept the booking'), findsNothing);
      expect(find.byKey(const Key('booking-notes')), findsNothing);
      // Sections in order: header, rating, reviews, history.
      final y = [
        find.byKey(const Key('customer-profile-header')),
        find.text('Rating from stylists'),
        find.text('Reviews from stylists'),
        find.text('Booking history'),
      ].map((f) => tester.getTopLeft(f).dy).toList();
      expect(y, orderedEquals([...y]..sort()));
    });

    testWidgets('no rating is never shown as 0.0', (tester) async {
      final json = _profileJson(reviews: []);
      // Even if a zero average were ever sent with no reviews.
      (json['data'] as Map)['rating_summary'] = {
        'average': 0.0,
        'count': 0,
        'categories': {'overall': 0.0},
      };
      stubProfile((_) async => ApiResult.success(data: _profile(json)));
      await pumpProfile(tester);
      await tester.pumpAndSettle();

      expect(find.text('No ratings yet'), findsOneWidget);
      expect(find.text('0.0'), findsNothing);
      expect(find.text('0'), findsNothing, reason: 'no review count badge');
    });

    for (final width in [320.0, 360.0, 390.0]) {
      testWidgets('lays out without overflow at ${width.toInt()} pt',
          (tester) async {
        stubProfile((_) async => ApiResult.success(data: _profile()));
        tester.view
          ..physicalSize = Size(width * 3, 1600 * 3)
          ..devicePixelRatio = 3.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          _app(
            StylistCustomerProfileScreen(appointmentId: '42', repository: repo),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Cancelled by customer'), findsOneWidget);
        expect(find.text('Other cancellations'), findsOneWidget);
      });
    }

    testWidgets('a customer with no reviews', (tester) async {
      stubProfile(
        (_) async =>
            ApiResult.success(data: _profile(_profileJson(reviews: []))),
      );
      await pumpProfile(tester);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('customer-rating-empty')), findsOneWidget);
      expect(find.text('No ratings yet'), findsOneWidget);
      expect(find.byKey(const Key('customer-reviews-empty')), findsOneWidget);
      expect(find.text('No reviews yet'), findsOneWidget);
      expect(find.byKey(const Key('customer-review-card')), findsNothing);
      expect(find.text('0.0'), findsNothing);
    });

    testWidgets('shows only what the backend sent: nothing else is rendered',
        (tester) async {
      // Even if a response ever carried another collection, the app has no
      // field for it and never shows it.
      stubProfile(
        (_) async => ApiResult.success(
          data: _profile(
            _profileJson(
              extra: {
                'written_reviews': [
                  {'rating': 1, 'comment': 'PRIVATE review X wrote'},
                ],
              },
            ),
          ),
        ),
      );
      await pumpProfile(tester);
      await tester.pumpAndSettle();

      expect(find.textContaining('PRIVATE'), findsNothing);
      expect(find.byKey(const Key('customer-review-card')), findsOneWidget);
    });

    testWidgets('loading, then error with retry', (tester) async {
      final first = Completer<ApiResult<StylistCustomerProfile>>();
      var calls = 0;
      stubProfile((_) {
        calls++;
        return calls == 1
            ? first.future
            : Future.value(ApiResult.success(data: _profile()));
      });
      await pumpProfile(tester);
      expect(find.byKey(const Key('customer-profile-loading')), findsOneWidget);

      first.complete(
        const ApiResult.failure(
          error: RemoteException.serverError(
            403,
            ServerError(
              message:
                  'The customer profile is only available while this booking '
                  'is active.',
            ),
            code: 'CUSTOMER_PROFILE_UNAVAILABLE',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('reviews-error')), findsOneWidget);
      expect(find.textContaining('only available while'), findsOneWidget);

      await tester.tap(find.byKey(const Key('reviews-retry')));
      await tester.pumpAndSettle();
      expect(find.text('Xena Customer'), findsOneWidget);
      expect(calls, 2);
    });

    testWidgets('more reviews load page by page', (tester) async {
      stubProfile(
        (page) async => ApiResult.success(
          data: _profile(
            _profileJson(
              page: page,
              hasMore: page == 1,
              reviews: [
                {
                  'rating': 4,
                  'comment': 'Page $page review',
                  'reviewer_label': 'Verified stylist',
                },
              ],
            ),
          ),
        ),
      );
      await pumpProfile(tester);
      await tester.pumpAndSettle();
      expect(find.text('Page 1 review'), findsOneWidget);

      await tester.tap(find.byKey(const Key('customer-reviews-more')));
      await tester.pumpAndSettle();
      expect(find.text('Page 2 review'), findsOneWidget);
      expect(find.byKey(const Key('customer-reviews-more')), findsNothing);
    });
  });

  group('Booking to profile', () {
    // The details screen embeds the existing safety/messaging widgets, which
    // read their collaborators from DI (the same fakes as the safety tests).
    late AppointmentLocationSharingService sharing;
    setUp(() {
      final safety = FakeSafetyRepository();
      final session = SessionStatusHolder()
        ..update(
          status: AuthStatus.authenticated,
          role: 'stylist',
          userId: '7',
        );
      sharing = AppointmentLocationSharingService(
        safety,
        FakeLocationProvider(),
        refreshBus: AppRefreshBus(),
        sessionStatus: session,
        observeAppLifecycle: false,
      );
      getIt
        ..allowReassignment = true
        ..registerSingleton<SafetyRepository>(safety)
        ..registerSingleton<AppointmentLocationProvider>(FakeLocationProvider())
        ..registerSingleton<SafetyLauncher>(FakeLauncher())
        ..registerSingleton<SafetyShareSheet>(FakeShareSheet())
        ..registerSingleton<AppointmentLocationSharingService>(sharing)
        ..registerSingleton<SessionStatusHolder>(session)
        ..registerSingleton<BlockedUsersStore>(
          BlockedUsersStore(safety, sessionStatus: session),
        )
        // The profile screen opened from the button uses the app's repository.
        ..registerSingleton<AppointmentRepository>(repo);
    });
    tearDown(() async {
      await sharing.dispose();
      await getIt.reset();
    });

    Future<void> pumpDetails(
      WidgetTester tester,
      List<String> actions, {
      double width = 600,
      String? bookingId,
      String status = 'pending',
    }) async {
      when(() => repo.getStylistAppointmentById(any())).thenAnswer(
        (_) async => ApiResult.success(
          data: StylistAppointment.fromJson(
            v2StylistPayload(status: status, actions: actions)
              ..addAll({if (bookingId != null) 'booking_id': bookingId}),
          ),
        ),
      );
      stubProfile((_) async => ApiResult.success(data: _profile()));
      final details = SellerAppointmentDetailsCubit(repo);
      final lifecycle = AppointmentLifecycleCubit(repo);
      addTearDown(details.close);
      addTearDown(lifecycle.close);
      // Wider than a phone: the screen's existing "Booking ID" header row
      // overflows at 390 pt with these fixture values (not part of this test).
      tester.view
        ..physicalSize = Size(width * 3, 2400 * 3)
        ..devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, __) => MaterialApp(
            home: MultiBlocProvider(
              providers: [
                BlocProvider.value(value: details),
                BlocProvider.value(value: lifecycle),
              ],
              child: const SellerAppointmentDetailsScreen(appointmentId: '42'),
            ),
          ),
        ),
      );
      await details.getAppointmentDetails('42');
      await tester.pumpAndSettle();
    }

    testWidgets('"View Customer Profile" opens the profile of this booking',
        (tester) async {
      await pumpDetails(tester, ['approve', 'reject', 'view_customer_profile']);

      final button = find.byKey(const Key('view-customer-profile'));
      expect(button, findsOneWidget);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(find.byType(StylistCustomerProfileScreen), findsOneWidget);
      expect(find.text('Xena Customer'), findsOneWidget);
      verify(() => repo.getStylistCustomerProfile('42')).called(1);
    });

    for (final width in [320.0, 360.0, 390.0]) {
      testWidgets(
          'a long Booking ID wraps at ${width.toInt()} pt and stays complete',
          (tester) async {
        const id = 'SNP-2027-0000004242-REBOOKED-FROM-SNP-2026-0000003131';
        await pumpDetails(
          tester,
          ['approve', 'reject'],
          width: width,
          bookingId: id,
        );

        // No overflow anywhere on the screen (the test fails on one).
        expect(tester.takeException(), isNull);
        final text = tester.widget<SelectableText>(
          find.byKey(const Key('booking-id-text')),
        );
        expect(text.data, id, reason: 'never truncated');
        final box = tester.getRect(find.byKey(const Key('booking-id-text')));
        expect(box.right, lessThanOrEqualTo(width));
        expect(find.byKey(const Key('booking-id-copy')), findsOneWidget);
      });
    }

    // The button follows the backend's offer for both, so an awaiting-approval
    // request (pending) and a rescheduled booking behave alike.
    for (final (status, label, actions) in [
      (
        'pending',
        'Awaiting your approval',
        ['reject', 'view_customer_profile']
      ),
      ('rescheduled', null, ['view_customer_profile']),
    ]) {
      testWidgets('a $status booking opens the customer profile',
          (tester) async {
        await pumpDetails(tester, actions, status: status);

        if (label != null) expect(find.text(label), findsWidgets);
        final button = find.byKey(const Key('view-customer-profile'));
        expect(button, findsOneWidget);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();

        expect(find.byType(StylistCustomerProfileScreen), findsOneWidget);
        expect(find.text('Booking history'), findsOneWidget);
        expect(find.text('This booking'), findsNothing);
      });
    }

    testWidgets('not offered unless the backend offers it', (tester) async {
      await pumpDetails(tester, ['approve', 'reject']);

      expect(find.byKey(const Key('view-customer-profile')), findsNothing);
      expect(find.byKey(const Key('review-customer')), findsNothing);
    });

    test('the buttons are gated by the backend actions only', () {
      // Whitespace-insensitive: formatting may wrap the condition.
      final source = File(
        'lib/features/appointments/stylist_appointments/details/views/'
        'seller_appointment_details_screen.dart',
      ).readAsStringSync().replaceAll(RegExp(r'\s+'), '');
      String gateOf(String label) {
        final at = source.indexOf(label);
        expect(at, isNonNegative, reason: label);
        return source.substring(source.lastIndexOf('if(', at), at);
      }

      expect(
        gateOf("'ViewCustomerProfile'"),
        startsWith('if(allows(AppointmentAction.viewCustomerProfile,))'),
      );
      expect(
        gateOf("'Reviewcustomer'"),
        startsWith('if(allows(AppointmentAction.reviewCustomer))'),
      );
      // Never decided from the booking status.
      expect(gateOf("'ViewCustomerProfile'"), isNot(contains('status')));
      expect(gateOf("'Reviewcustomer'"), isNot(contains('status')));
    });
  });

  group('Customer review history', () {
    void stubHistory({
      ApiResult<ReceivedCustomerReviews>? received,
      ApiResult<WrittenStylistReviewPage>? written,
    }) {
      when(() => repo.getMyReceivedReviews(page: any(named: 'page')))
          .thenAnswer(
        (_) async =>
            received ??
            ApiResult.success(
              data: ReceivedCustomerReviews.fromJson(const {
                'data': {
                  'rating_summary': {'average': 4.0, 'count': 1},
                  'reviews': {
                    'data': [
                      {
                        'id': 7,
                        'rating': 4,
                        'comment': 'ABOUT-ME',
                        'verified_booking': true,
                        'reviewer_label': 'Verified stylist',
                      },
                    ],
                  },
                },
              }),
            ),
      );
      when(() => repo.getMyWrittenReviews(page: any(named: 'page'))).thenAnswer(
        (_) async =>
            written ??
            ApiResult.success(
              data: WrittenStylistReviewPage.fromJson(const {
                'data': {
                  'reviews': {
                    'data': [
                      {
                        'id': 3,
                        'rating': 5,
                        'comment': 'BY-ME',
                        'business_name': 'Glow Studio',
                        'published': false,
                      },
                    ],
                  },
                },
              }),
            ),
      );
    }

    Future<void> pumpMine(WidgetTester tester) async {
      tester.view
        ..physicalSize = const Size(390 * 3, 1600 * 3)
        ..devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(MyReviewsScreen(repository: repo)),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('two separate tabs: about me, and written by me',
        (tester) async {
      stubHistory();
      await pumpMine(tester);

      expect(find.text('ABOUT-ME'), findsOneWidget);
      expect(find.text('BY-ME'), findsNothing);

      await tester.tap(find.byKey(const Key('tab-written-by-me')));
      await tester.pumpAndSettle();
      expect(find.text('BY-ME'), findsOneWidget);
      expect(find.text('ABOUT-ME'), findsNothing);
      expect(find.byKey(const Key('written-review-pending')), findsOneWidget);
    });

    testWidgets('empty states', (tester) async {
      stubHistory(
        received: ApiResult.success(
          data: ReceivedCustomerReviews.fromJson(const {}),
        ),
        written: ApiResult.success(
          data: WrittenStylistReviewPage.fromJson(const {}),
        ),
      );
      await pumpMine(tester);
      expect(find.byKey(const Key('received-empty')), findsOneWidget);
      await tester.tap(find.byKey(const Key('tab-written-by-me')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('written-empty')), findsOneWidget);
    });

    testWidgets('a review about me can be reported', (tester) async {
      stubHistory();
      when(
        () => repo.reportReceivedReview(
          any(),
          reason: any(named: 'reason'),
          details: any(named: 'details'),
        ),
      ).thenAnswer(
        (_) async => ApiResult.success(data: SimpleResponse.fromJson({})),
      );
      await pumpMine(tester);

      await tester.tap(find.byKey(const Key('report-review-7')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('report-reason-offensive')));
      await tester.tap(find.byKey(const Key('report-submit')));
      await tester.pumpAndSettle();

      verify(
        () => repo.reportReceivedReview(
          7,
          reason: 'offensive',
          details: any(named: 'details'),
        ),
      ).called(1);
      expect(find.textContaining('Our team will look'), findsOneWidget);
    });

    testWidgets('a failed load can be retried', (tester) async {
      stubHistory(
        received: const ApiResult.failure(
          error: RemoteException.timeoutError(),
        ),
      );
      await pumpMine(tester);
      expect(find.byKey(const Key('reviews-error')), findsOneWidget);
      stubHistory();
      await tester.tap(find.byKey(const Key('reviews-retry')));
      await tester.pumpAndSettle();
      expect(find.text('ABOUT-ME'), findsOneWidget);
    });
  });

  group('Stylist reviews a customer', () {
    testWidgets('all four ratings are required, then it submits',
        (tester) async {
      StylistCustomerReviewInput? sent;
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: ReviewCustomerSheet(
              onSubmit: (input) async {
                sent = input;
                return null;
              },
            ),
          ),
        ),
      );

      final submit = find.byKey(const Key('review-customer-submit'));
      await tester.tap(find.byKey(const Key('rate-overall-4')));
      await tester.pump();
      await tester.tap(submit, warnIfMissed: false);
      await tester.pump();
      expect(sent, isNull, reason: 'three categories still unrated');

      for (final key in ['respectfulness', 'punctuality', 'communication']) {
        await tester.tap(find.byKey(Key('rate-$key-5')));
      }
      await tester.enterText(
        find.byKey(const Key('review-customer-comment')),
        'Friendly',
      );
      await tester.pump();
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();

      expect(sent?.toJson(), {
        'rating': 4,
        'respectfulness': 5,
        'punctuality': 5,
        'communication': 5,
        'comment': 'Friendly',
      });
    });

    testWidgets('a refusal is shown and nothing is closed', (tester) async {
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: ReviewCustomerSheet(
              onSubmit: (_) async =>
                  'You have already reviewed this customer for this '
                  'appointment.',
            ),
          ),
        ),
      );
      for (final key in CustomerRatingCategory.all) {
        await tester.tap(find.byKey(Key('rate-$key-3')));
      }
      await tester.pump();
      final submit = find.byKey(const Key('review-customer-submit'));
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('review-customer-error')), findsOneWidget);
      expect(find.byType(ReviewCustomerSheet), findsOneWidget);
    });
  });

  group('Stylist: reviews about me', () {
    Future<void> pumpStylistReviews(WidgetTester tester) async {
      tester.view
        ..physicalSize = const Size(390 * 3, 1600 * 3)
        ..devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(StylistReviewsScreen(repository: repo)));
      await tester.pumpAndSettle();
    }

    void stubReceived(ApiResult<CustomerReviewPage> Function() answer) {
      when(() => repo.getStylistReceivedReviews(page: any(named: 'page')))
          .thenAnswer((_) async => answer());
    }

    CustomerReviewPage page(List<Map<String, dynamic>> items) =>
        CustomerReviewPage.fromJson({'data': items, 'has_more': false});

    testWidgets('lists reviews about the stylist and reports one',
        (tester) async {
      stubReceived(
        () => ApiResult.success(
          data: page([
            {
              'id': 11,
              'rating': 2,
              'comment': 'ABOUT-THE-STYLIST',
              'verified_booking': true,
              'reviewer_label': 'Verified customer',
            },
          ]),
        ),
      );
      when(
        () => repo.reportStylistReview(
          any(),
          reason: any(named: 'reason'),
          details: any(named: 'details'),
        ),
      ).thenAnswer(
        (_) async => ApiResult.success(data: SimpleResponse.fromJson({})),
      );
      await pumpStylistReviews(tester);

      expect(find.text('ABOUT-THE-STYLIST'), findsOneWidget);
      expect(find.text('Verified customer'), findsOneWidget);

      await tester.tap(find.byKey(const Key('report-stylist-review-11')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('report-reason-harassment')));
      await tester.tap(find.byKey(const Key('report-submit')));
      await tester.pumpAndSettle();

      verify(
        () => repo.reportStylistReview(
          11,
          reason: 'harassment',
          details: any(named: 'details'),
        ),
      ).called(1);
      expect(find.textContaining('Our team will look'), findsOneWidget);
    });

    testWidgets('a refused report shows why and keeps the sheet open',
        (tester) async {
      stubReceived(
        () => ApiResult.success(
          data: page([
            {'id': 12, 'rating': 4, 'comment': 'Fine'},
          ]),
        ),
      );
      when(
        () => repo.reportStylistReview(
          any(),
          reason: any(named: 'reason'),
          details: any(named: 'details'),
        ),
      ).thenAnswer(
        (_) async => const ApiResult.failure(
          error: RemoteException.serverError(
            409,
            ServerError(message: 'You have already reported this review.'),
            code: 'ALREADY_REPORTED',
          ),
        ),
      );
      await pumpStylistReviews(tester);
      await tester.tap(find.byKey(const Key('report-stylist-review-12')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('report-submit')));
      await tester.pumpAndSettle();

      expect(
        find.text('You have already reported this review.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('report-submit')), findsOneWidget);
    });

    testWidgets('empty, then error with retry', (tester) async {
      stubReceived(() => ApiResult.success(data: page(const [])));
      await pumpStylistReviews(tester);
      expect(find.byKey(const Key('stylist-reviews-empty')), findsOneWidget);

      stubReceived(
        () => const ApiResult.failure(error: RemoteException.timeoutError()),
      );
      await tester.pumpWidget(const SizedBox());
      await pumpStylistReviews(tester);
      expect(find.byKey(const Key('reviews-error')), findsOneWidget);

      stubReceived(
        () => ApiResult.success(
          data: page([
            {'id': 13, 'rating': 5, 'comment': 'Back again'},
          ]),
        ),
      );
      await tester.tap(find.byKey(const Key('reviews-retry')));
      await tester.pumpAndSettle();
      expect(find.text('Back again'), findsOneWidget);
    });

    test('parses the received list', () {
      final parsed = CustomerReviewPage.fromJson(const {
        'data': [
          {'id': 1, 'rating': 3, 'reviewer_label': 'Verified customer'},
          'junk',
        ],
        'page': 1,
        'has_more': true,
      });
      expect(parsed.items.single.id, 1);
      expect(parsed.items.single.reviewerLabel, 'Verified customer');
      expect(parsed.hasMore, isTrue);
    });
  });
}
