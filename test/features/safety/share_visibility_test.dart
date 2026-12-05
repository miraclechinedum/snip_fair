import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/features/safety/cubit/appointment_share_cubit.dart';
import 'package:snip_fair/features/safety/cubit/blocked_users.dart';
import 'package:snip_fair/features/safety/data/safety_copy.dart';
import 'package:snip_fair/features/safety/data/safety_repository.dart';
import 'package:snip_fair/features/safety/services/appointment_location_provider.dart';
import 'package:snip_fair/features/safety/services/appointment_location_sharing_service.dart';
import 'package:snip_fair/features/safety/services/safety_platform.dart';
import 'package:snip_fair/features/safety/widgets/appointment_safety_panel.dart';

import 'safety_fakes.dart';

/// Share appointment is shown only when the backend lists `share` for the
/// appointment (it does so only while the appointment is happening: started,
/// scheduled start passed, within its expected duration). The app adds no
/// status rule of its own.
void main() {
  late FakeSafetyRepository repo;
  late FakeShareSheet shareSheet;
  late SessionStatusHolder session;
  late AppointmentLocationSharingService sharing;

  setUp(() {
    ShareLinkMemory.clear();
    repo = FakeSafetyRepository();
    shareSheet = FakeShareSheet();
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
      ..registerSingleton<SafetyLauncher>(FakeLauncher())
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
    required String status,
    required List<String> actions,
    String role = 'customer',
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
              viewerRole: role,
              status: status,
              availableActions: actions,
              counterpartyUserId: '77',
              counterpartyName: 'Thandi',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final shareButton = find.byKey(const ValueKey('safety-panel-share'));

  // What the backend sends in each situation (lifecycle.available_actions).
  final hidden = <String, (String, List<String>)>{
    'approved, upcoming': ('approved', ['cancel', 'reschedule', 'safety']),
    'approved, time passed, not started': ('approved', ['cancel', 'safety']),
    'pending': ('pending', ['cancel', 'reschedule']),
    'in progress, started before its scheduled start': (
      'in_progress',
      ['report_issue', 'tip', 'share_location', 'safety', 'checkin'],
    ),
    'in progress, past its expected end': (
      'in_progress',
      ['report_issue', 'tip', 'share_location', 'safety', 'checkin'],
    ),
    'completed': ('completed', ['review', 'tip', 'dispute', 'safety']),
    'cancelled': ('canceled', <String>[]),
    'escalated (disputed)': ('escalated', <String>[]),
    'rescheduled (replaced)': ('rescheduled', <String>[]),
  };

  for (final MapEntry(key: label, value: (status, actions)) in hidden.entries) {
    testWidgets('hidden: $label', (tester) async {
      await pumpPanel(tester, status: status, actions: actions);
      expect(shareButton, findsNothing);
      expect(find.text(SafetyCopy.shareAppointmentLabel), findsNothing);
    });
  }

  for (final role in ['customer', 'stylist']) {
    testWidgets('shown for the $role of an active appointment; one tap shares',
        (tester) async {
      await pumpPanel(
        tester,
        status: 'in_progress',
        role: role,
        actions: const ['share', 'share_location', 'safety', 'checkin'],
      );
      expect(shareButton, findsOneWidget);

      await tester.tap(shareButton);
      await tester.pumpAndSettle();
      expect(repo.callsNamed('createShare').single.args, {'id': '42'});
      expect(shareSheet.shared.single, SafetyCopy.shareMessage(kFakeShareUrl));
      expect(find.text('Create link and share'), findsNothing);
    });
  }

  testWidgets('the backend list decides, never the status', (tester) async {
    // Same status, different lists: only the list changes the button.
    await pumpPanel(
      tester,
      status: 'in_progress',
      actions: const ['share_location', 'safety'],
    );
    expect(shareButton, findsNothing);

    await pumpPanel(
      tester,
      status: 'completion_requested',
      actions: const ['share', 'safety'],
    );
    expect(shareButton, findsOneWidget);
  });

  testWidgets('the Safety sheet offers sharing only with `share` too',
      (tester) async {
    await pumpPanel(
      tester,
      status: 'approved',
      actions: const ['cancel', 'safety'],
    );
    await tester.tap(find.byKey(const ValueKey('safety-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('safety-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey('safety-share-details')), findsNothing);
  });
}
