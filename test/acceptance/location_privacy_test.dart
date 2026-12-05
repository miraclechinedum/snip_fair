import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/push_contract.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/features/safety/cubit/blocked_users.dart';
import 'package:snip_fair/features/safety/data/safety_copy.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';
import 'package:snip_fair/features/safety/data/safety_repository.dart';
import 'package:snip_fair/features/safety/services/appointment_location_provider.dart';
import 'package:snip_fair/features/safety/services/appointment_location_sharing_service.dart';
import 'package:snip_fair/features/safety/services/safety_platform.dart';
import 'package:snip_fair/features/safety/widgets/appointment_safety_panel.dart';

import '../features/safety/safety_fakes.dart';

/// Records every call that would reach the real device location plugin.
/// Returns harmless values (denied / off / no positions) so nothing crashes.
class _GeolocatorTripwire extends GeolocatorPlatform {
  final calls = <String>[];

  @override
  Future<LocationPermission> checkPermission() async {
    calls.add('checkPermission');
    return LocationPermission.denied;
  }

  @override
  Future<LocationPermission> requestPermission() async {
    calls.add('requestPermission');
    return LocationPermission.denied;
  }

  @override
  Future<bool> isLocationServiceEnabled() async {
    calls.add('isLocationServiceEnabled');
    return true;
  }

  @override
  Future<Position?> getLastKnownPosition({
    bool forceLocationManager = false,
  }) async {
    calls.add('getLastKnownPosition');
    return null;
  }

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) {
    calls.add('getCurrentPosition');
    return Future.error(const PermissionDeniedException('tripwire'));
  }

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    calls.add('getPositionStream');
    return const Stream.empty();
  }

  @override
  Stream<ServiceStatus> getServiceStatusStream() {
    calls.add('getServiceStatusStream');
    return const Stream.empty();
  }

  @override
  Future<bool> openAppSettings() async {
    calls.add('openAppSettings');
    return false;
  }

  @override
  Future<bool> openLocationSettings() async {
    calls.add('openLocationSettings');
    return false;
  }
}

void main() {
  late GeolocatorPlatform originalPlatform;
  late _GeolocatorTripwire tripwire;

  setUp(() {
    originalPlatform = GeolocatorPlatform.instance;
    tripwire = _GeolocatorTripwire();
    GeolocatorPlatform.instance = tripwire;
  });

  tearDown(() => GeolocatorPlatform.instance = originalPlatform);

  group('no real location in tests (geolocator is faked)', () {
    test('the tripwire is live: the real provider would hit it', () async {
      final real = GeolocatorAppointmentLocationProvider();
      expect(await real.requestAccess(), LocationAccess.denied);
      expect(
        tripwire.calls,
        containsAll(['isLocationServiceEnabled', 'checkPermission']),
      );
    });

    testWidgets(
        'full panel flow (consent → share → stop) never touches geolocator',
        (tester) async {
      final repo = FakeSafetyRepository();
      final provider = FakeLocationProvider();
      final session = SessionStatusHolder()
        ..update(
          status: AuthStatus.authenticated,
          role: 'customer',
          userId: '9',
        );
      final sharing = AppointmentLocationSharingService(
        repo,
        provider,
        refreshBus: AppRefreshBus(),
        sessionStatus: session,
        observeAppLifecycle: false,
      );
      getIt
        ..allowReassignment = true
        ..registerSingleton<SafetyRepository>(repo)
        ..registerSingleton<AppointmentLocationProvider>(provider)
        ..registerSingleton<SafetyLauncher>(FakeLauncher())
        ..registerSingleton<SafetyShareSheet>(FakeShareSheet())
        ..registerSingleton<AppointmentLocationSharingService>(sharing)
        ..registerSingleton<SessionStatusHolder>(session)
        ..registerSingleton<BlockedUsersStore>(
          BlockedUsersStore(repo, sessionStatus: session),
        );
      addTearDown(() async {
        await sharing.dispose();
        await getIt.reset();
      });
      tester.view
        ..physicalSize = const Size(1080, 2400)
        ..devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AppointmentSafetyPanel(
                appointmentId: '42',
                viewerRole: 'customer',
                status: 'in_progress',
                availableActions: ['safety', 'share_location'],
                counterpartyUserId: '77',
                counterpartyName: 'Thandi',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Opt-in is explicit: nothing is asked or sent before consent.
      expect(provider.checkCount + provider.requestCount, 0);
      expect(repo.callsNamed('sharing'), isEmpty);
      expect(repo.callsNamed('ping'), isEmpty);

      await tester.tap(find.byKey(const ValueKey('location-share-start')));
      await tester.pumpAndSettle();
      // Foreground-only wording is part of the consent.
      expect(
        find.textContaining(SafetyCopy.locationBackgroundNote),
        findsOneWidget,
      );
      await tester.tap(find.text('Share my location').last);
      await tester.pumpAndSettle();
      expect(provider.isStreaming, isTrue);
      provider.emit(fixAt(DateTime.now()));
      await tester.pumpAndSettle();
      expect(repo.callsNamed('ping'), isNotEmpty);

      await tester.tap(find.byKey(const ValueKey('location-share-stop')));
      await tester.pumpAndSettle();

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(tripwire.calls, isEmpty);
    });
  });

  group('sharing follows the appointment status', () {
    late FakeSafetyRepository repo;
    late FakeLocationProvider provider;
    late AppRefreshBus bus;
    late AppointmentLocationSharingService service;

    setUp(() {
      repo = FakeSafetyRepository();
      provider = FakeLocationProvider();
      bus = AppRefreshBus();
      final time = FakeTime();
      service = AppointmentLocationSharingService(
        repo,
        provider,
        clock: time.clock,
        timerFactory: time.timer,
        refreshBus: bus,
        sessionStatus: SessionStatusHolder()
          ..update(
            status: AuthStatus.authenticated,
            role: 'customer',
            userId: '9',
          ),
        observeAppLifecycle: false,
      );
    });

    tearDown(() async {
      await service.dispose();
      await bus.dispose();
    });

    Future<void> start() async {
      expect(
        await service.start(
          '42',
          viewerRole: 'customer',
          consentConfirmed: true,
        ),
        StartSharingOutcome.started,
      );
    }

    for (final status in locationSharingStatuses) {
      test('$status keeps sharing on', () async {
        await start();
        service.onAppointmentStatus('42', status);
        expect(service.isSharing('42'), isTrue);
        expect(provider.isStreaming, isTrue);
      });
    }

    for (final status in [
      'completed',
      'canceled',
      'cancelled',
      'rejected',
      'disputed',
      'escalated',
      'pending',
      'approved',
      'reschedule_requested',
    ]) {
      test('$status stops sharing (appointment ended)', () async {
        await start();
        service.onAppointmentStatus('42', status);
        expect(service.isSharing('42'), isFalse);
        expect(
          service.statusFor('42').stopReason,
          LocationStopReason.appointmentEnded,
        );
        expect(provider.isStreaming, isFalse);
      });
    }

    test('a push for another appointment never touches this sharing',
        () async {
      await start();
      repo.location = () => ok(
            AppointmentLocationSnapshot(
              participants: const [LocationParticipant(role: 'customer')],
              fetchedAt: DateTime.now(),
            ),
          );
      bus
        ..publishAll(
          topicsForPush({
            'type': 'appointment',
            'type_identifier': '7',
            'event': 'appointment.completed',
          }),
        )
        ..publishAll(
          topicsForPush({
            'type': 'safety_checkin',
            'type_identifier': 'c-1',
            'appointment_id': '7',
            'event': 'checkin.due',
          }),
        );
      await flush();
      expect(repo.callsNamed('location'), isEmpty);
      expect(service.isSharing('42'), isTrue);

      // The same push for 42 re-checks and stops (server says not sharing).
      bus.publishAll(
        topicsForPush({
          'type': 'appointment',
          'type_identifier': '42',
          'event': 'appointment.completed',
        }),
      );
      await flush();
      expect(repo.callsNamed('location').single.args['id'], '42');
      expect(service.isSharing('42'), isFalse);
    });
  });

  group('foreground-only platform declarations', () {
    test('Android never requests background location', () {
      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, isNot(contains('ACCESS_BACKGROUND_LOCATION')));
      expect(manifest, isNot(contains('FOREGROUND_SERVICE_LOCATION')));
    });

    test('iOS has no location background mode', () {
      final plist = File('ios/Runner/Info.plist').readAsStringSync();
      final modes = RegExp(
        r'<key>UIBackgroundModes</key>\s*<array>([\s\S]*?)</array>',
      ).firstMatch(plist)?.group(1);
      expect(modes ?? '', isNot(contains('<string>location</string>')));
    });
  });
}
