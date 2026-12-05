import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
// The url_launcher platform seam, to check what UrlSafetyLauncher asks for
// without opening anything.
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/link.dart';
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'safety_fakes.dart';

/// Emergency call buttons (Safety sheet and "Report sent" dialog): one shared
/// implementation opens the dialer with `tel:` (never places the call), tells
/// the user ON TOP of the sheet/dialog when it can't, and ignores rapid
/// repeat taps. The launcher is faked: nothing is ever dialled.
void main() {
  const numbers = ['10111', '112', '10177'];
  late FakeSafetyRepository repo;
  late FakeLauncher launcher;
  late SessionStatusHolder session;
  late AppointmentLocationSharingService sharing;

  setUp(() {
    EmergencyDialer.reset();
    repo = FakeSafetyRepository();
    launcher = FakeLauncher();
    session = SessionStatusHolder()
      ..update(status: AuthStatus.authenticated, role: 'customer', userId: '9');
    sharing = AppointmentLocationSharingService(
      repo,
      FakeLocationProvider(),
      refreshBus: AppRefreshBus(),
      sessionStatus: session,
      observeAppLifecycle: false,
    );
    getIt
      ..allowReassignment = true
      ..registerSingleton<SafetyRepository>(repo)
      ..registerSingleton<AppointmentLocationProvider>(FakeLocationProvider())
      ..registerSingleton<SafetyLauncher>(launcher)
      ..registerSingleton<SafetyShareSheet>(FakeShareSheet())
      ..registerSingleton<AppointmentLocationSharingService>(sharing)
      ..registerSingleton<SessionStatusHolder>(session)
      ..registerSingleton<BlockedUsersStore>(
        BlockedUsersStore(repo, sessionStatus: session),
      );
  });

  tearDown(() async {
    EmergencyDialer.reset();
    await sharing.dispose();
    await getIt.reset();
  });

  void useView(WidgetTester tester) {
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
  }

  /// The appointment page with its Safety sheet open.
  Future<void> openSafetySheet(WidgetTester tester) async {
    useView(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AppointmentSafetyPanel(
              appointmentId: '42',
              viewerRole: 'customer',
              status: 'in_progress',
              availableActions: ['safety'],
              counterpartyUserId: '77',
              counterpartyName: 'Thandi',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('safety-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('safety-sheet')), findsOneWidget);
  }

  /// The "Report sent" confirmation dialog.
  Future<void> openReportSentDialog(WidgetTester tester) async {
    useView(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showHelpConfirmation(
                context,
                sent: true,
                reference: 'SC-1001',
                info: EmergencyInfo.fallback,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('safety-help-confirmation')), findsOneWidget);
  }

  Finder dial(String number) => find.byKey(ValueKey('safety-dial-$number'));

  final locations = <String, Future<void> Function(WidgetTester)>{
    'Safety sheet': openSafetySheet,
    'Report sent dialog': openReportSentDialog,
  };

  for (final MapEntry(key: where, value: open) in locations.entries) {
    group(where, () {
      testWidgets('each button opens the dialer with its number',
          (tester) async {
        await open(tester);
        for (final number in numbers) {
          await tester.tap(dial(number));
          await tester.pumpAndSettle();
        }
        expect(launcher.launched, [
          for (final number in numbers) Uri.parse('tel:$number'),
        ]);
        // Labels unchanged.
        expect(find.text('Call SAPS (Police) — 10111'), findsOneWidget);
        expect(find.text('Call Mobile emergency — 112'), findsOneWidget);
        expect(find.text('Call Ambulance / Fire — 10177'), findsOneWidget);
      });

      testWidgets('nothing else happens: no report, no navigation',
          (tester) async {
        await open(tester);
        final callsBefore = repo.calls.length;
        await tester.tap(dial('10111'));
        await tester.pumpAndSettle();

        expect(repo.calls.length, callsBefore, reason: 'no API call at all');
        expect(repo.callsNamed('help'), isEmpty, reason: 'no report sent');
        expect(dial('10111'), findsOneWidget, reason: 'still open');
      });

      testWidgets('a dialer that cannot open says so, on top', (tester) async {
        launcher.result = false;
        await open(tester);
        await tester.tap(dial('112'));
        await tester.pumpAndSettle();

        final message = find.text(SafetyCopy.dialerUnavailable('112'));
        expect(message, findsOneWidget);
        expect(
          message.hitTestable(),
          findsOneWidget,
          reason: 'visible above the sheet/dialog, not hidden behind it',
        );
        expect(
          find.text('Unable to open the phone dialer. Please dial 112 manually.'),
          findsOneWidget,
        );
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('safety-dial-failed')), findsNothing);
        expect(dial('112'), findsOneWidget, reason: 'back where they were');
      });

      testWidgets('a launch error is reported and explained', (tester) async {
        launcher.error = PlatformException(code: 'ACTIVITY_NOT_FOUND');
        await open(tester);
        await tester.tap(dial('10177'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isA<PlatformException>());
        expect(find.text(SafetyCopy.dialerUnavailable('10177')), findsOneWidget);
      });
    });
  }

  group('repeat taps', () {
    testWidgets('a double tap opens the dialer once', (tester) async {
      var now = DateTime(2026, 11, 27, 12);
      EmergencyDialer.clock = () => now;
      await openSafetySheet(tester);

      await tester.tap(dial('10111'));
      await tester.pump();
      await tester.tap(dial('10111'));
      await tester.pumpAndSettle();
      expect(launcher.launched, [Uri.parse('tel:10111')]);

      // Later, a deliberate second tap works.
      now = now.add(EmergencyDialer.cooldown);
      await tester.tap(dial('10111'));
      await tester.pumpAndSettle();
      expect(launcher.launched, hasLength(2));
    });

    testWidgets('nothing else launches while the dialer is opening',
        (tester) async {
      final gate = Completer<void>();
      launcher.gate = gate;
      await openSafetySheet(tester);

      await tester.tap(dial('10111'));
      await tester.pump();
      await tester.tap(dial('112'));
      await tester.pump();
      expect(launcher.launched, [Uri.parse('tel:10111')]);

      gate.complete();
      await tester.pumpAndSettle();
      expect(launcher.launched, [Uri.parse('tel:10111')]);
    });
  });

  group('one shared implementation', () {
    testWidgets('both locations render the same EmergencyDialButtons',
        (tester) async {
      await openSafetySheet(tester);
      expect(find.byType(EmergencyDialButtons), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await openReportSentDialog(tester);
      expect(find.byType(EmergencyDialButtons), findsOneWidget);
    });

    test('the numbers come from one place', () {
      expect(
        EmergencyInfo.fallback.numbers.map((n) => n.number),
        numbers,
      );
      expect(telUri('10111'), Uri.parse('tel:10111'));
    });
  });

  group('UrlSafetyLauncher (the real launcher, platform faked)', () {
    late UrlLauncherPlatform original;
    late _RecordingUrlLauncher platform;

    setUp(() {
      original = UrlLauncherPlatform.instance;
      platform = _RecordingUrlLauncher();
      UrlLauncherPlatform.instance = platform;
    });

    tearDown(() => UrlLauncherPlatform.instance = original);

    test('opens tel: in an external app (the dialer), never a browser',
        () async {
      expect(await UrlSafetyLauncher().launch(telUri('10111')), isTrue);
      expect(platform.urls, ['tel:10111']);
      expect(platform.modes, [PreferredLaunchMode.externalApplication]);
    });

    test('no app to open it: false', () async {
      platform.answer = false;
      expect(await UrlSafetyLauncher().launch(telUri('112')), isFalse);
    });

    test('a platform error is not thrown at the caller: false', () async {
      platform.error = PlatformException(code: 'ACTIVITY_NOT_FOUND');
      expect(await UrlSafetyLauncher().launch(telUri('10177')), isFalse);
    });
  });
}

class _RecordingUrlLauncher extends UrlLauncherPlatform {
  final urls = <String>[];
  final modes = <PreferredLaunchMode>[];
  bool answer = true;
  Object? error;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    urls.add(url);
    modes.add(options.mode);
    final failure = error;
    if (failure != null) throw failure;
    return answer;
  }
}
