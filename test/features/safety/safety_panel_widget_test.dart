import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/features/safety/cubit/blocked_users.dart';
import 'package:snip_fair/features/safety/data/safety_copy.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';
import 'package:snip_fair/features/safety/data/safety_repository.dart';
import 'package:snip_fair/features/safety/services/appointment_location_provider.dart';
import 'package:snip_fair/features/safety/services/appointment_location_sharing_service.dart';
import 'package:snip_fair/features/safety/services/safety_platform.dart';
import 'package:snip_fair/features/safety/widgets/appointment_safety_panel.dart';
import 'package:snip_fair/features/safety/widgets/safety_common.dart';

import 'safety_fakes.dart';

void main() {
  late FakeSafetyRepository repo;
  late FakeLocationProvider provider;
  late FakeLauncher launcher;
  late FakeShareSheet shareSheet;
  late AppointmentLocationSharingService sharing;
  late SessionStatusHolder session;

  setUp(() {
    EmergencyDialer.reset();
    repo = FakeSafetyRepository();
    provider = FakeLocationProvider();
    launcher = FakeLauncher();
    shareSheet = FakeShareSheet();
    session = SessionStatusHolder()
      ..update(status: AuthStatus.authenticated, role: 'customer', userId: '9');
    sharing = AppointmentLocationSharingService(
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
      ..registerSingleton<SafetyLauncher>(launcher)
      ..registerSingleton<SafetyShareSheet>(shareSheet)
      ..registerSingleton<AppointmentLocationSharingService>(sharing)
      ..registerSingleton<SessionStatusHolder>(session)
      ..registerSingleton<BlockedUsersStore>(
        BlockedUsersStore(repo, sessionStatus: session),
      );
  });

  tearDown(() async {
    await sharing.dispose();
    await getIt.reset();
  });

  Future<void> pumpPanel(
    WidgetTester tester, {
    List<String> actions = const ['safety', 'share'],
    String status = 'in_progress',
    String? counterpartyUserId = '77',
  }) async {
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AppointmentSafetyPanel(
              appointmentId: '42',
              viewerRole: 'customer',
              status: status,
              availableActions: actions,
              counterpartyUserId: counterpartyUserId,
              counterpartyName: 'Thandi',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }

  group('Safety button', () {
    testWidgets('only when available_actions has safety', (tester) async {
      await pumpPanel(tester, actions: const ['share']);
      expect(find.byKey(const ValueKey('safety-button')), findsNothing);
      await unmount(tester);

      await pumpPanel(tester);
      final button = find.byKey(const ValueKey('safety-button'));
      expect(button, findsOneWidget);
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      expect(
        find.bySemanticsLabel(SafetyCopy.safetyButtonSemantics),
        findsOneWidget,
      );
      await unmount(tester);
    });

    testWidgets('sheet dials the built-in numbers when offline',
        (tester) async {
      await pumpPanel(tester);
      await tester.tap(find.byKey(const ValueKey('safety-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('safety-sheet')), findsOneWidget);

      for (final number in ['10111', '112', '10177']) {
        final dial = find.byKey(ValueKey('safety-dial-$number'));
        expect(tester.getSize(dial).height, greaterThanOrEqualTo(48));
        await tester.tap(dial);
        await tester.pump();
      }
      expect(launcher.launched, [
        Uri.parse('tel:10111'),
        Uri.parse('tel:112'),
        Uri.parse('tel:10177'),
      ]);
      expect(
        find.bySemanticsLabel('Call SAPS (Police), 10111'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('safety-disclaimer')))
            .data,
        SafetyCopy.defaultDisclaimer,
      );
      await unmount(tester);
    });

    testWidgets('sheet uses the server numbers and disclaimer', (tester) async {
      repo.emergencyInfo = () => ok(
            const EmergencyInfo(
              numbers: [EmergencyNumber(label: 'Police', number: '10111')],
              disclaimer: 'Snipfair is not an emergency service.',
              fromServer: true,
            ),
          );
      await pumpPanel(tester);
      await tester.tap(find.byKey(const ValueKey('safety-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('safety-dial-112')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('safety-dial-10111')));
      expect(launcher.launched.single, Uri.parse('tel:10111'));
      expect(
        find.text('Snipfair is not an emergency service.'),
        findsOneWidget,
      );
      await unmount(tester);
    });

    testWidgets('help request: honest confirmation with the reference',
        (tester) async {
      await pumpPanel(tester);
      await tester.tap(find.byKey(const ValueKey('safety-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('safety-report-to-snipfair')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('safety-help-message')),
        'He will not let me leave',
      );
      await tester.tap(find.byKey(const ValueKey('safety-help-send')));
      await tester.pumpAndSettle();

      expect(repo.callsNamed('help').single.args, {
        'id': '42',
        'message': 'He will not let me leave',
      });
      final text = tester
          .widget<Text>(
            find.byKey(const ValueKey('safety-help-confirmation-text')),
          )
          .data!;
      expect(text, SafetyCopy.helpConfirmation('SC-1001'));
      expect(text.toLowerCase(), isNot(contains('dispatched')));
      expect(text.toLowerCase(), isNot(contains('on the way')));
      expect(text.toLowerCase(), isNot(contains('monitor')));
      // Emergency numbers stay one tap away.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('safety-help-confirmation')),
          matching: find.byKey(const ValueKey('safety-dial-10111')),
        ),
        findsOneWidget,
      );
      await unmount(tester);
    });

    testWidgets('help request failure says so and keeps the numbers',
        (tester) async {
      repo.help = () => err(offlineFailure);
      await pumpPanel(tester);
      await tester.tap(find.byKey(const ValueKey('safety-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('safety-report-to-snipfair')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('safety-help-send')));
      await tester.pumpAndSettle();
      expect(repo.callsNamed('help').single.args['message'], '');
      expect(find.text(SafetyCopy.helpFailed), findsOneWidget);
      expect(find.text(SafetyCopy.helpConfirmation('SC-1001')), findsNothing);
      await unmount(tester);
    });
  });

  group('location', () {
    const actions = ['safety', 'share_location'];

    testWidgets('consent is required before anything starts', (tester) async {
      await pumpPanel(tester, actions: actions);
      await tester.tap(find.byKey(const ValueKey('location-share-start')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(SafetyCopy.locationConsent('Thandi')),
        findsOneWidget,
      );
      expect(
        find.textContaining(SafetyCopy.locationBackgroundNote),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(provider.checkCount, 0);
      expect(provider.requestCount, 0);
      expect(repo.callsNamed('sharing'), isEmpty);

      await tester.tap(find.byKey(const ValueKey('location-share-start')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share my location').last);
      await tester.pumpAndSettle();
      expect(repo.callsNamed('sharing').single.args['start'], isTrue);
      expect(provider.isStreaming, isTrue);
      expect(find.byKey(const ValueKey('location-share-stop')), findsOneWidget);
      expect(find.text(SafetyCopy.locationBackgroundNote), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('location-share-stop')));
      await tester.pumpAndSettle();
      expect(repo.callsNamed('sharing').last.args['start'], isFalse);
      expect(provider.isStreaming, isFalse);
      await unmount(tester);
    });

    testWidgets('permission denied: explained, never started', (tester) async {
      provider
        ..access = LocationAccess.denied
        ..accessAfterRequest = LocationAccess.denied;
      await pumpPanel(tester, actions: actions);
      await tester.tap(find.byKey(const ValueKey('location-share-start')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share my location').last);
      await tester.pumpAndSettle();
      expect(provider.requestCount, 1);
      expect(repo.callsNamed('sharing'), isEmpty);
      expect(
        find.textContaining('Location permission is needed'),
        findsOneWidget,
      );
      await unmount(tester);
    });

    testWidgets('permanently denied offers app settings', (tester) async {
      provider.access = LocationAccess.deniedForever;
      await pumpPanel(tester, actions: actions);
      await tester.tap(find.byKey(const ValueKey('location-share-start')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share my location').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open settings'));
      await tester.pumpAndSettle();
      expect(provider.openAppSettingsCount, 1);
      expect(repo.callsNamed('sharing'), isEmpty);
      await unmount(tester);
    });

    testWidgets('stale location is flagged, never shown as current',
        (tester) async {
      repo.location = () => ok(
            AppointmentLocationSnapshot(
              fetchedAt: DateTime.now(),
              participants: [
                LocationParticipant(
                  role: 'stylist',
                  sharing: true,
                  latitude: -26.1,
                  longitude: 28,
                  accuracy: 30,
                  recordedAt: DateTime.now().subtract(
                    const Duration(minutes: 9),
                  ),
                  ageSeconds: 540,
                  stale: true,
                ),
              ],
            ),
          );
      await pumpPanel(tester, actions: actions);
      expect(
        find.byKey(const ValueKey('counterpart-location-stale')),
        findsOneWidget,
      );
      expect(find.textContaining(SafetyCopy.locationStale), findsOneWidget);
      expect(find.textContaining('Last updated 9 min ago'), findsOneWidget);
      expect(find.textContaining('accurate to about 30 m'), findsOneWidget);
      expect(find.text('Open last known location in Maps'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('counterpart-open-maps')));
      await tester.pump();
      expect(launcher.launched.single.toString(), contains('-26.1'));
      await unmount(tester);
    });

    testWidgets('fresh location has no stale flag', (tester) async {
      repo.location = () => ok(
            AppointmentLocationSnapshot(
              fetchedAt: DateTime.now(),
              participants: [
                LocationParticipant(
                  role: 'stylist',
                  sharing: true,
                  latitude: -26.1,
                  longitude: 28,
                  recordedAt: DateTime.now(),
                  ageSeconds: 20,
                ),
              ],
            ),
          );
      await pumpPanel(tester, actions: actions);
      expect(
        find.byKey(const ValueKey('counterpart-location-stale')),
        findsNothing,
      );
      expect(
        find.textContaining('Last updated less than a minute ago'),
        findsOneWidget,
      );
      expect(find.text('Open in Maps'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('"Not sharing" and "Sharing stopped" states', (tester) async {
      repo.location = () => ok(
            AppointmentLocationSnapshot(
              fetchedAt: DateTime.now(),
              participants: const [LocationParticipant(role: 'stylist')],
            ),
          );
      await pumpPanel(tester, actions: actions);
      expect(
        find.text('Thandi: ${SafetyCopy.locationNotSharing}'),
        findsOneWidget,
      );
      await unmount(tester);

      repo.location = () => ok(
            AppointmentLocationSnapshot(
              fetchedAt: DateTime.now(),
              participants: [
                LocationParticipant(
                  role: 'stylist',
                  latitude: -26.1,
                  longitude: 28,
                  recordedAt: DateTime.now(),
                  ageSeconds: 10,
                ),
              ],
            ),
          );
      await pumpPanel(tester, actions: actions);
      expect(
        find.textContaining(SafetyCopy.locationSharingStopped),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('counterpart-location-stale')),
        findsOneWidget,
      );
      await unmount(tester);
    });

    testWidgets('status leaving in_progress stops sharing', (tester) async {
      await pumpPanel(tester, actions: actions);
      await tester.tap(find.byKey(const ValueKey('location-share-start')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share my location').last);
      await tester.pumpAndSettle();
      expect(sharing.isSharing('42'), isTrue);

      await pumpPanel(tester, actions: const ['review'], status: 'completed');
      expect(sharing.isSharing('42'), isFalse);
      expect(
        sharing.statusFor('42').stopReason,
        LocationStopReason.appointmentEnded,
      );
      expect(provider.isStreaming, isFalse);
      await unmount(tester);
    });
  });

  group('check-ins', () {
    testWidgets("I'm safe", (tester) async {
      repo.checkins = () => ok(const [PendingCheckin(id: 'c1')]);
      await pumpPanel(tester);
      expect(find.text(SafetyCopy.checkinTitle), findsOneWidget);
      expect(
        find.byKey(const ValueKey('checkin-still-in-progress')),
        findsNothing,
      );
      expect(find.bySemanticsLabel("Check-in: I'm safe"), findsOneWidget);
      final safe = find.byKey(const ValueKey('checkin-safe'));
      expect(tester.getSize(safe).height, greaterThanOrEqualTo(48));

      repo.checkins = () => ok(const []);
      await tester.tap(safe);
      await tester.pumpAndSettle();
      final call = repo.callsNamed('respond').single;
      expect(call.args['response'], CheckinResponseKind.safe);
      expect(call.args['extend'], isNull);
      expect(find.text(SafetyCopy.checkinTitle), findsNothing);
      await unmount(tester);
    });

    testWidgets('end check-in: still in progress with an extension',
        (tester) async {
      repo.checkins = () => ok(const [PendingCheckin(id: 'c2', kind: 'end')]);
      await pumpPanel(tester);
      await tester.tap(find.byKey(const ValueKey('checkin-still-in-progress')));
      await tester.pumpAndSettle();
      for (final minutes in checkinExtensionChoices) {
        expect(find.byKey(ValueKey('checkin-extend-$minutes')), findsOneWidget);
      }
      await tester.tap(find.byKey(const ValueKey('checkin-extend-30')));
      await tester.pumpAndSettle();
      final call = repo.callsNamed('respond').single;
      expect(call.args['response'], CheckinResponseKind.stillInProgress);
      expect(call.args['extend'], 30);
      await unmount(tester);
    });

    testWidgets('I need help: honest confirmation and dial buttons',
        (tester) async {
      repo.checkins = () => ok(const [PendingCheckin(id: 'c3')]);
      await pumpPanel(tester);
      await tester.tap(find.byKey(const ValueKey('checkin-need-help')));
      await tester.pumpAndSettle();
      expect(
        repo.callsNamed('respond').single.args['response'],
        CheckinResponseKind.needHelp,
      );
      expect(find.text(SafetyCopy.helpConfirmation(null)), findsOneWidget);
      expect(find.byKey(const ValueKey('safety-dial-112')), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('already answered (409): refreshes and says so',
        (tester) async {
      repo.checkins = () => ok(const [PendingCheckin(id: 'c4')]);
      repo.checkinResponse = () => err(httpFailure(409));
      await pumpPanel(tester);
      final loadsBefore = repo.callsNamed('checkins').length;
      repo.checkins = () => ok(const []);
      await tester.tap(find.byKey(const ValueKey('checkin-safe')));
      await tester.pumpAndSettle();
      expect(find.text(SafetyCopy.checkinAlreadyAnswered), findsOneWidget);
      expect(repo.callsNamed('checkins').length, loadsBefore + 1);
      expect(find.text(SafetyCopy.checkinTitle), findsNothing);
      await unmount(tester);
    });

    testWidgets('a safety_checkin push reloads pending check-ins',
        (tester) async {
      final bus = AppRefreshBus();
      getIt.registerSingleton<AppRefreshBus>(bus);
      await pumpPanel(tester);
      expect(find.text(SafetyCopy.checkinTitle), findsNothing);
      repo.checkins = () => ok(const [PendingCheckin(id: 'c5')]);
      bus.publish(const RefreshTopic.safety('42'));
      await tester.pumpAndSettle();
      expect(find.text(SafetyCopy.checkinTitle), findsOneWidget);
      await unmount(tester);
      await bus.dispose();
    });
  });

  group('blocking from the panel', () {
    testWidgets('confirm explains effects, then blocks', (tester) async {
      await pumpPanel(tester);
      await tester.tap(find.byKey(const ValueKey('safety-panel-block')));
      await tester.pumpAndSettle();
      expect(find.text(SafetyCopy.blockExplanation('Thandi')), findsOneWidget);
      expect(
        SafetyCopy.blockExplanation('Thandi'),
        contains('Existing bookings are not cancelled'),
      );
      // The server's list includes them once blocked.
      repo.blocked = () => ok(const [BlockedUser(userId: '77')]);
      await tester.tap(find.text('Block'));
      await tester.pumpAndSettle();
      expect(repo.callsNamed('block').single.args['userId'], '77');
      expect(
        find.byKey(const ValueKey('safety-panel-unblock')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('safety-panel-unblock')));
      await tester.pumpAndSettle();
      repo.blocked = () => ok(const []);
      await tester.tap(find.text('Unblock'));
      await tester.pumpAndSettle();
      expect(repo.callsNamed('unblock').single.args['userId'], '77');
      await unmount(tester);
    });

    testWidgets('cancel does not block', (tester) async {
      await pumpPanel(tester);
      await tester.tap(find.byKey(const ValueKey('safety-panel-block')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(repo.callsNamed('block'), isEmpty);
      await unmount(tester);
    });
  });

  testWidgets('empty appointment id renders nothing', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: AppointmentSafetyPanel(
          appointmentId: '',
          viewerRole: 'customer',
          status: 'in_progress',
          availableActions: ['safety'],
        ),
      ),
    );
    expect(find.byKey(const ValueKey('safety-button')), findsNothing);
    expect(repo.calls, isEmpty);
  });
}
