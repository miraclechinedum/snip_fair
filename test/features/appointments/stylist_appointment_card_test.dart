import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/models/server_error.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/domain/entities/apointment/appointment.dart';
import 'package:snip_fair/core/domain/entities/customer_reviews/customer_reviews.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/routing/routes.gr.dart';
import 'package:snip_fair/core/utils/environment/environment.dart';
import 'package:snip_fair/core/utils/environment/environment_configs.dart';
import 'package:snip_fair/features/appointments/stylist_appointments/views/seller_appointments_main_screen.dart';
import 'package:snip_fair/features/customer_reviews/views/stylist_customer_profile_screen.dart';
import 'package:snip_fair/features/customer_reviews/widgets/review_customer_sheet.dart';

import '../../helpers/appointment_fixtures.dart' show v2StylistPayload;

class _MockRepo extends Mock implements AppointmentRepository {}

class _MockRouter extends Mock implements StackRouter {}

/// `GET /stylist/appointment/{id}/customer-profile`, minimal.
StylistCustomerProfile _profile() => StylistCustomerProfile.tryParse({
      'data': {
        'customer': {
          'display_name': 'Thandi Mokoena',
          'avatar': null,
          'member_since': '2025-10',
          'identity_verified': true,
        },
        'rating_summary': {
          'average': null,
          'count': 0,
          'categories': <String, dynamic>{},
        },
        'reviews': {
          'data': <Object>[],
          'page': 1,
          'per_page': 10,
          'has_more': false,
        },
        'booking_history': {'completed': 0},
      },
    })!;

StylistAppointment _appointment({
  required String status,
  required List<String> actions,
  Map<String, dynamic>? customer,
}) {
  final json = v2StylistPayload(status: status, actions: actions);
  if (customer != null) json['customer'] = customer;
  return StylistAppointment.fromJson(json);
}

void main() {
  late _MockRepo repo;
  late _MockRouter router;

  setUpAll(() {
    // Avatar URLs are completed against the API host.
    Environment().config = const DevConfig('http://localhost/api');
    registerFallbackValue(SellerAppointmentDetailsRoute(appointmentId: '0'));
  });

  setUp(() {
    repo = _MockRepo();
    router = _MockRouter();
    when(() => router.push<Object?>(any())).thenAnswer((_) async => null);
    when(
      () => repo.getStylistCustomerProfile(any(), page: any(named: 'page')),
    ).thenAnswer((_) async => ApiResult.success(data: _profile()));
    getIt
      ..allowReassignment = true
      // The profile screen opened from the card uses the app's repository.
      ..registerSingleton<AppointmentRepository>(repo);
  });

  tearDown(() async => getIt.reset());

  Future<void> pumpCard(
    WidgetTester tester,
    StylistAppointment appointment, {
    double width = 390,
    VoidCallback? onReviewed,
  }) async {
    tester.view
      ..physicalSize = Size(width * 3, 900 * 3)
      ..devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (_, __) => MaterialApp(
          home: StackRouterScope(
            controller: router,
            stateHash: 0,
            child: Scaffold(
              backgroundColor: Colors.grey,
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: AppointmentCard(
                  appointment: appointment,
                  onCustomerReviewed: onReviewed,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  group('customer identity on the stylist appointment card', () {
    for (final (status, label) in [
      ('pending', 'a pending request'),
      ('rescheduled', 'a rescheduled booking'),
      ('approved', 'an accepted booking'),
    ]) {
      testWidgets('$label: tapping the initials avatar opens the profile',
          (tester) async {
        await pumpCard(
          tester,
          _appointment(status: status, actions: ['view_customer_profile']),
        );
        // No photo: the avatar shows the customer's initials.
        expect(
          find.byKey(const Key('appointment-card-customer-initials')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('appointment-card-customer-avatar')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(StylistCustomerProfileScreen), findsOneWidget);
        expect(
          tester
              .widget<StylistCustomerProfileScreen>(
                find.byType(StylistCustomerProfileScreen),
              )
              .appointmentId,
          '42',
        );
        verify(() => repo.getStylistCustomerProfile('42')).called(1);
        verifyNever(() => router.push<Object?>(any()));
      });
    }

    testWidgets('tapping the initials text itself opens the profile',
        (tester) async {
      await pumpCard(
        tester,
        _appointment(status: 'pending', actions: ['view_customer_profile']),
      );
      await tester.tap(
        find.byKey(const Key('appointment-card-customer-initials')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(StylistCustomerProfileScreen), findsOneWidget);
      expect(find.text('Thandi Mokoena'), findsWidgets);
    });

    testWidgets('a photo avatar opens the profile, not the photo preview',
        (tester) async {
      await pumpCard(
        tester,
        _appointment(
          status: 'pending',
          actions: ['view_customer_profile'],
          customer: {
            'id': 9,
            'name': 'Thandi Mokoena',
            'first_name': 'Thandi',
            'last_name': 'Mokoena',
            'avatar': 'avatars/thandi.jpg',
            'role': 'customer',
          },
        ),
      );
      expect(
        find.byKey(const Key('appointment-card-customer-initials')),
        findsNothing,
      );
      await tester.tap(
        find.byKey(const Key('appointment-card-customer-avatar')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(StylistCustomerProfileScreen), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('tapping the customer name opens the profile', (tester) async {
      await pumpCard(
        tester,
        _appointment(status: 'pending', actions: ['view_customer_profile']),
      );
      final name = find.byKey(const Key('appointment-card-customer-name'));
      expect(
        find.descendant(of: name, matching: find.text('Thandi Mokoena')),
        findsOneWidget,
      );
      await tester.tap(name);
      await tester.pumpAndSettle();
      expect(find.byType(StylistCustomerProfileScreen), findsOneWidget);
      verify(() => repo.getStylistCustomerProfile('42')).called(1);
    });

    testWidgets('"View Details" still opens the details of this booking',
        (tester) async {
      await pumpCard(
        tester,
        _appointment(status: 'pending', actions: ['view_customer_profile']),
      );
      await tester.tap(find.byKey(const Key('appointment-card-view-details')));
      await tester.pumpAndSettle();

      final pushed = verify(() => router.push<Object?>(captureAny()))
          .captured
          .single as SellerAppointmentDetailsRoute;
      expect(pushed.args?.appointmentId, '42');
      expect(find.byType(StylistCustomerProfileScreen), findsNothing);
      verifyNever(
        () => repo.getStylistCustomerProfile(any(), page: any(named: 'page')),
      );
    });

    for (final (status, label) in [
      ('canceled', 'a declined request'),
      ('completed', 'a booking whose access has ended'),
    ]) {
      testWidgets(
          '$label (profile not offered): avatar and name do not open it',
          (tester) async {
        await pumpCard(tester, _appointment(status: status, actions: []));

        await tester.tap(
          find.byKey(const Key('appointment-card-customer-avatar')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('appointment-card-customer-name')),
          warnIfMissed: false,
        );
        await tester.pumpAndSettle();

        expect(find.byType(StylistCustomerProfileScreen), findsNothing);
        expect(
          tester
              .widget(find.byKey(const Key('appointment-card-customer-name'))),
          isNot(isA<InkWell>()),
          reason: 'the name is plain text, not a link',
        );
        verifyNever(
          () => repo.getStylistCustomerProfile(any(), page: any(named: 'page')),
        );
      });
    }

    testWidgets(
        'an unrelated or stale booking: the server refusal is shown, '
        'no profile data', (tester) async {
      // The card trusts the row's available_actions only to show the link;
      // the profile endpoint authorizes again for this stylist and booking.
      when(
        () => repo.getStylistCustomerProfile(any(), page: any(named: 'page')),
      ).thenAnswer(
        (_) async => const ApiResult.failure(
          error: RemoteException.serverError(
            403,
            ServerError(
              message: 'The customer profile is only available while this '
                  'booking is active.',
            ),
            code: 'CUSTOMER_PROFILE_UNAVAILABLE',
          ),
        ),
      );
      await pumpCard(
        tester,
        _appointment(status: 'pending', actions: ['view_customer_profile']),
      );
      await tester.tap(find.byKey(const Key('appointment-card-customer-name')));
      await tester.pumpAndSettle();

      expect(find.byType(StylistCustomerProfileScreen), findsOneWidget);
      expect(find.textContaining('only available while'), findsOneWidget);
      expect(find.byKey(const Key('customer-profile-header')), findsNothing);
    });
  });

  group('"Review customer" on the card', () {
    testWidgets('offered after completion: opens the review sheet',
        (tester) async {
      await pumpCard(
        tester,
        _appointment(status: 'completed', actions: ['review_customer']),
      );
      final button = find.byKey(const Key('appointment-card-review-customer'));
      expect(button, findsOneWidget);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.byType(ReviewCustomerSheet), findsOneWidget);
    });

    testWidgets('not offered: no button', (tester) async {
      await pumpCard(
        tester,
        _appointment(status: 'completed', actions: []),
      );
      expect(
        find.byKey(const Key('appointment-card-review-customer')),
        findsNothing,
      );
    });
  });

  group('narrow screens', () {
    for (final width in [320.0, 360.0, 390.0]) {
      testWidgets('no overflow at $width pt', (tester) async {
        await pumpCard(
          tester,
          _appointment(
            status: 'completed',
            actions: ['view_customer_profile', 'review_customer'],
            customer: {
              'id': 9,
              'name': 'Nomvula Thandiwe Mokoena-Dlamini van der Merwe',
              'first_name': 'Nomvula',
              'last_name': 'Mokoena-Dlamini',
              'avatar': null,
              'role': 'customer',
            },
          ),
          width: width,
        );
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const Key('appointment-card-customer-name')),
          findsOneWidget,
        );
      });
    }
  });
}
