import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';
import 'package:snip_fair/features/safety/services/appointment_location_provider.dart';
import 'package:snip_fair/features/safety/services/appointment_location_sharing_service.dart';

import 'safety_fakes.dart';

void main() {
  late FakeSafetyRepository repo;
  late FakeLocationProvider provider;
  late FakeTime time;
  late SessionStatusHolder session;
  late AppRefreshBus bus;
  late AppointmentLocationSharingService service;

  setUp(() {
    repo = FakeSafetyRepository();
    provider = FakeLocationProvider();
    time = FakeTime();
    bus = AppRefreshBus();
    session = SessionStatusHolder()
      ..update(
        status: AuthStatus.authenticated,
        role: 'customer',
        userId: '9',
      );
    service = AppointmentLocationSharingService(
      repo,
      provider,
      clock: time.clock,
      timerFactory: time.timer,
      refreshBus: bus,
      sessionStatus: session,
      observeAppLifecycle: false,
    );
  });

  tearDown(() async {
    await service.dispose();
    await bus.dispose();
  });

  Future<StartSharingOutcome> start({bool consent = true}) =>
      service.start('42', viewerRole: 'customer', consentConfirmed: consent);

  int pings() => repo.callsNamed('ping').length;

  group('consent and permission', () {
    test('no consent: no permission prompt, no server call', () async {
      expect(await start(consent: false), StartSharingOutcome.consentRequired);
      expect(provider.checkCount, 0);
      expect(provider.requestCount, 0);
      expect(repo.calls, isEmpty);
      expect(service.statusFor('42').isOn, isFalse);
    });

    test('denied permission: asks once, never tells the server', () async {
      provider
        ..access = LocationAccess.denied
        ..accessAfterRequest = LocationAccess.denied;
      expect(await start(), StartSharingOutcome.permissionDenied);
      expect(provider.requestCount, 1);
      expect(repo.callsNamed('sharing'), isEmpty);
      expect(provider.isStreaming, isFalse);
    });

    test('permanently denied: no prompt, explains settings', () async {
      provider.access = LocationAccess.deniedForever;
      expect(await start(), StartSharingOutcome.permissionDeniedForever);
      expect(provider.requestCount, 0);
      expect(repo.callsNamed('sharing'), isEmpty);
    });

    test('location services off', () async {
      provider.access = LocationAccess.serviceDisabled;
      expect(await start(), StartSharingOutcome.serviceDisabled);
      expect(repo.callsNamed('sharing'), isEmpty);
    });

    test('granted after the prompt: POST start, then streaming', () async {
      provider
        ..access = LocationAccess.denied
        ..accessAfterRequest = LocationAccess.granted;
      expect(await start(), StartSharingOutcome.started);
      expect(repo.callsNamed('sharing').single.args['start'], isTrue);
      expect(provider.isStreaming, isTrue);
      expect(service.statusFor('42').phase, LocationSharingPhase.active);
    });

    test('server refuses start (409): not allowed, nothing streams', () async {
      repo.sharing = (_) => err(httpFailure(409, code: 'LOCATION_NOT_ACTIVE'));
      expect(await start(), StartSharingOutcome.notAllowed);
      expect(provider.isStreaming, isFalse);
    });
  });

  group('pings', () {
    test('at most one ping per 60 s however often the device moves', () async {
      final sentAt = <DateTime>[];
      repo.ping = () {
        sentAt.add(time.now);
        return ok(true);
      };
      await start();
      await flush();
      provider.emit(fixAt(time.now));
      await flush();
      expect(pings(), 1);

      // Moving every 10 s for 3 minutes.
      for (var i = 0; i < 18; i++) {
        await time.advance(const Duration(seconds: 10));
        provider.emit(fixAt(time.now, lat: -26.2 - i / 1000));
        await flush();
      }
      // 1 at t=0, then t=60, t=120, t=180.
      expect(pings(), 4);

      expect(sentAt, hasLength(4));
      for (var i = 1; i < sentAt.length; i++) {
        expect(
          sentAt[i].difference(sentAt[i - 1]),
          greaterThanOrEqualTo(const Duration(seconds: 60)),
        );
      }
    });

    test('a stationary user still sends a fresh fix each minute', () async {
      provider.current = fixAt(time.now);
      await start();
      await flush();
      expect(pings(), 1);
      provider.current = fixAt(time.now.add(const Duration(seconds: 60)));
      await time.advance(const Duration(seconds: 60));
      expect(pings(), 2);
      expect(provider.currentPositionCount, greaterThanOrEqualTo(2));
    });

    test('409 LOCATION_NOT_ACTIVE stops locally', () async {
      repo.ping = () => err(httpFailure(409, code: 'LOCATION_NOT_ACTIVE'));
      await start();
      provider.emit(fixAt(time.now));
      await flush();
      final status = service.statusFor('42');
      expect(status.isOn, isFalse);
      expect(status.stopReason, LocationStopReason.serverStopped);
      expect(provider.isStreaming, isFalse);
      await time.advance(const Duration(minutes: 5));
      expect(pings(), 1);
    });

    test('429 backs off (longer than the normal interval)', () async {
      repo.ping = () => err(httpFailure(429));
      await start();
      provider.emit(fixAt(time.now));
      await flush();
      expect(pings(), 1);
      expect(service.statusFor('42').backingOff, isTrue);

      repo.ping = () => ok(true);
      await time.advance(const Duration(seconds: 61));
      provider.emit(fixAt(time.now));
      await flush();
      // Still backing off (2 minutes after a first 429).
      expect(pings(), 1);
      await time.advance(const Duration(seconds: 60));
      expect(pings(), 2);
      expect(service.statusFor('42').backingOff, isFalse);
    });

    test('offline keeps only the latest point and sends it on reconnect',
        () async {
      repo.ping = () => err(offlineFailure);
      await start();
      provider.emit(fixAt(time.now));
      await flush();
      expect(service.statusFor('42').waitingToSend, isTrue);

      final latest = fixAt(time.now.add(const Duration(seconds: 30)), lat: -1);
      provider
        ..emit(fixAt(time.now.add(const Duration(seconds: 10)), lat: -2))
        ..emit(latest);
      await flush();
      expect(pings(), 1);

      repo.ping = () => ok(true);
      await time.advance(const Duration(seconds: 60));
      expect(pings(), 2);
      expect(repo.callsNamed('ping').last.args['fix'], same(latest));
      expect(service.statusFor('42').waitingToSend, isFalse);
    });
  });

  group('stopping', () {
    test('app background stops streaming and pings; foreground resumes',
        () async {
      await start();
      provider.emit(fixAt(time.now));
      await flush();
      expect(pings(), 1);

      await service.setForeground(foreground: false);
      expect(provider.isStreaming, isFalse);
      expect(service.statusFor('42').phase, LocationSharingPhase.paused);
      expect(time.activeTimers, 0);
      await time.advance(const Duration(minutes: 10));
      expect(pings(), 1);

      provider.current = fixAt(time.now);
      await service.setForeground(foreground: true);
      await flush();
      expect(provider.isStreaming, isTrue);
      expect(service.statusFor('42').phase, LocationSharingPhase.active);
      expect(pings(), 2);
    });

    test('foreground without permission asks the user to fix it', () async {
      await start();
      await service.setForeground(foreground: false);
      provider.access = LocationAccess.denied;
      await service.setForeground(foreground: true);
      expect(
        service.statusFor('42').phase,
        LocationSharingPhase.needsPermission,
      );
      expect(provider.isStreaming, isFalse);
    });

    test('status leaving in_progress stops sharing', () async {
      await start();
      service.onAppointmentStatus('42', 'in_progress');
      expect(service.statusFor('42').isOn, isTrue);
      service.onAppointmentStatus('42', 'completed');
      final status = service.statusFor('42');
      expect(status.isOn, isFalse);
      expect(status.stopReason, LocationStopReason.appointmentEnded);
      expect(provider.isStreaming, isFalse);
    });

    test('an appointment push re-checks the server and stops when off',
        () async {
      await start();
      repo.location = () => ok(
            AppointmentLocationSnapshot(
              participants: const [
                LocationParticipant(role: 'customer'),
              ],
              fetchedAt: time.now,
            ),
          );
      bus.publish(const RefreshTopic.appointmentDetail('42'));
      await flush();
      expect(service.statusFor('42').isOn, isFalse);
    });

    test('Stop: local stop then POST stop', () async {
      await start();
      expect(await service.stop('42'), isTrue);
      expect(repo.callsNamed('sharing').last.args['start'], isFalse);
      expect(service.statusFor('42').stopReason, LocationStopReason.user);
      expect(provider.isStreaming, isFalse);
    });

    test('logout stops every session and tells the server', () async {
      await start();
      await AppointmentLocationSharingService.stopAllActive();
      expect(service.isSharing('42'), isFalse);
      expect(repo.callsNamed('sharing').last.args['start'], isFalse);
    });

    test('a signed-out session never pings', () async {
      await start();
      session.update(status: AuthStatus.unAuthenticated);
      provider.emit(fixAt(time.now));
      await flush();
      expect(pings(), 0);
      expect(service.isSharing('42'), isFalse);
    });

    test('resume after restart only when the user did not stop it', () async {
      await service.resumeIfServerSharing(
        '42',
        viewerRole: 'customer',
        status: 'in_progress',
      );
      expect(service.isSharing('42'), isTrue);
      expect(provider.requestCount, 0);

      await service.stop('42');
      await service.resumeIfServerSharing(
        '42',
        viewerRole: 'customer',
        status: 'in_progress',
      );
      expect(service.isSharing('42'), isFalse);
    });
  });
}
