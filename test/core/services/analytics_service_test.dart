import 'package:facebook_app_events/facebook_app_events.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/services/analytics_service.dart';
import 'package:snip_fair/core/utils/environment/environment.dart';
import 'package:snip_fair/core/utils/environment/environment_configs.dart';

class _MockFirebaseAnalytics extends Mock implements FirebaseAnalytics {}

class _MockFacebookAppEvents extends Mock implements FacebookAppEvents {}

void main() {
  late _MockFirebaseAnalytics fa;
  late _MockFacebookAppEvents fb;

  setUp(() {
    fa = _MockFirebaseAnalytics();
    fb = _MockFacebookAppEvents();
    when(() => fa.setAnalyticsCollectionEnabled(any()))
        .thenAnswer((_) async {});
    when(() => fb.setAutoLogAppEventsEnabled(any())).thenAnswer((_) async {});
    when(() => fb.setAdvertiserIdCollectionEnabled(any()))
        .thenAnswer((_) async {});
  });

  AnalyticsService service({required bool tracking}) =>
      AnalyticsService.forTesting(
        firebaseAnalytics: fa,
        facebookAppEvents: fb,
        trackingEnabled: () => tracking,
      );

  Future<void> logEverything(AnalyticsService s) async {
    await s.logSignUp(method: 'email');
    await s.logLogin(method: 'google');
    await s.logSearch(query: 'braids');
    await s.logViewStylist(stylistId: '7', price: 100, currency: 'ZAR');
    await s.logInitiateCheckout(amount: 250, currency: 'ZAR');
    await s.logPurchase(amount: 250, transactionId: 't1', currency: 'ZAR');
    await s.logEvent(name: 'custom', parameters: {'a': 1});
    await s.requestTrackingConsentIfNeeded();
  }

  group('a build that does not track (development / staging)', () {
    test('init switches collection off in both SDKs', () async {
      await service(tracking: false).init();

      verify(() => fa.setAnalyticsCollectionEnabled(false)).called(1);
      verify(() => fb.setAutoLogAppEventsEnabled(false)).called(1);
      verify(() => fb.setAdvertiserIdCollectionEnabled(false)).called(1);
      verifyNoMoreInteractions(fa);
      verifyNoMoreInteractions(fb);
    });

    test('one SDK failing does not leave the other collecting', () async {
      when(() => fa.setAnalyticsCollectionEnabled(any()))
          .thenThrow(Exception('firebase down'));

      await service(tracking: false).init();

      verify(() => fb.setAutoLogAppEventsEnabled(false)).called(1);
      verify(() => fb.setAdvertiserIdCollectionEnabled(false)).called(1);
    });

    test('every log method sends nothing', () async {
      await logEverything(service(tracking: false));

      verifyZeroInteractions(fa);
      verifyZeroInteractions(fb);
    });
  });

  group('a build that tracks (production)', () {
    test('init leaves Firebase collection as configured natively', () async {
      await service(tracking: true).init();

      verifyNever(() => fa.setAnalyticsCollectionEnabled(any()));
      verifyNever(() => fb.setAutoLogAppEventsEnabled(any()));
      verify(() => fb.setAdvertiserIdCollectionEnabled(any())).called(1);
    });

    test('events reach both SDKs', () async {
      when(
        () => fa.logPurchase(
          value: any(named: 'value'),
          currency: any(named: 'currency'),
          transactionId: any(named: 'transactionId'),
        ),
      ).thenAnswer((_) async {});
      when(
        () => fb.logPurchase(
          amount: any(named: 'amount'),
          currency: any(named: 'currency'),
          parameters: any(named: 'parameters'),
        ),
      ).thenAnswer((_) async {});

      await service(tracking: true)
          .logPurchase(amount: 250, transactionId: 't1', currency: 'ZAR');

      verify(
        () => fa.logPurchase(
          value: 250,
          currency: 'ZAR',
          transactionId: 't1',
        ),
      ).called(1);
      verify(
        () => fb.logPurchase(
          amount: 250,
          currency: 'ZAR',
          parameters: {'transaction_id': 't1'},
        ),
      ).called(1);
    });
  });

  group('the app instance follows the environment', () {
    // Declared first: Environment().config is unset until a test assigns it.
    test('does not track before the environment is loaded', () {
      expect(AnalyticsService.instance.isTrackingEnabled, isFalse);
    });

    test('development does not track', () {
      Environment().config = const DevConfig('http://10.0.2.2:8000/api');
      expect(AnalyticsService.instance.isTrackingEnabled, isFalse);
    });

    test('staging does not track', () {
      Environment().config = const StagingConfig('https://staging.example/api');
      expect(AnalyticsService.instance.isTrackingEnabled, isFalse);
    });

    test('production tracks', () {
      Environment().config = const ProdConfig(productionApiBaseUrl);
      expect(AnalyticsService.instance.isTrackingEnabled, isTrue);
    });
  });
}
