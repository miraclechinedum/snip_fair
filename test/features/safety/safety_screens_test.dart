import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/features/safety/cubit/appointment_safety_cubit.dart';
import 'package:snip_fair/features/safety/cubit/blocked_users.dart';
import 'package:snip_fair/features/safety/data/evidence_rules.dart';
import 'package:snip_fair/features/safety/data/safety_copy.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';
import 'package:snip_fair/features/safety/data/safety_repository.dart';
import 'package:snip_fair/features/safety/services/appointment_location_sharing_service.dart';
import 'package:snip_fair/features/safety/services/safety_platform.dart';
import 'package:snip_fair/features/safety/views/blocked_users_screen.dart';
import 'package:snip_fair/features/safety/views/safety_report_form_screen.dart';
import 'package:snip_fair/features/safety/views/safety_reports_screen.dart';
import 'package:snip_fair/features/safety/widgets/safety_user_actions.dart';

import 'safety_fakes.dart';

void main() {
  late FakeSafetyRepository repo;
  late FakeShareSheet shareSheet;
  late SessionStatusHolder session;

  setUp(() {
    repo = FakeSafetyRepository();
    shareSheet = FakeShareSheet();
    session = SessionStatusHolder()
      ..update(status: AuthStatus.authenticated, role: 'customer', userId: '9');
    getIt
      ..allowReassignment = true
      ..registerSingleton<SafetyRepository>(repo)
      ..registerSingleton<SafetyShareSheet>(shareSheet)
      ..registerSingleton<SafetyLauncher>(FakeLauncher())
      ..registerSingleton<BlockedUsersStore>(
        BlockedUsersStore(repo, sessionStatus: session),
      );
  });

  tearDown(getIt.reset);

  Future<void> pump(WidgetTester tester, Widget screen) async {
    tester.view
      ..physicalSize = const Size(1080, 6000)
      ..devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (_, __) => MaterialApp(home: screen),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('Safety reports', () {
    testWidgets('list and detail with outcome message', (tester) async {
      repo.reports = () => ok([
            SafetyReportSummary(
              reference: 'SC-1',
              category: 'harassment',
              status: 'under_review',
              createdAt: DateTime.utc(2026, 11, 27, 8),
            ),
          ]);
      repo.reportDetail = (ref) => ok(
            SafetyReportDetail(
              reference: ref,
              category: 'harassment',
              status: 'resolved',
              outcomeMessage: 'We spoke to the stylist.',
            ),
          );
      await pump(tester, const SafetyReportsScreen());
      expect(find.text('Harassment'), findsOneWidget);
      expect(find.text('Under review'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('safety-report-SC-1')));
      await tester.pumpAndSettle();
      expect(repo.callsNamed('reportDetail').single.args['reference'], 'SC-1');
      expect(find.text('Resolved'), findsOneWidget);
      expect(find.text('We spoke to the stylist.'), findsOneWidget);
    });

    testWidgets('a safety_case push refreshes the list', (tester) async {
      final bus = AppRefreshBus();
      getIt.registerSingleton<AppRefreshBus>(bus);
      await pump(tester, const SafetyReportsScreen());
      expect(repo.callsNamed('reports'), hasLength(1));
      bus.publish(const RefreshTopic.safety());
      await tester.pumpAndSettle();
      expect(repo.callsNamed('reports'), hasLength(2));
      await bus.dispose();
    });

    testWidgets('load failure is not shown as "no reports"', (tester) async {
      repo.reports = () => err(offlineFailure);
      await pump(tester, const SafetyReportsScreen());
      expect(find.text("Couldn't load your reports"), findsOneWidget);
    });

    testWidgets('form: evidence limits, submit and honest confirmation',
        (tester) async {
      await pump(
        tester,
        SafetyReportFormScreen(
          appointmentId: '42',
          reportedUserId: '77',
          reportedName: 'Sam',
          pickEvidence: (max) async => [
            for (var i = 0; i < 7; i++)
              EvidenceCandidate(path: '/tmp/$i.jpg', sizeBytes: 1000),
          ].take(max).toList(),
        ),
      );
      expect(
        find.textContaining('They will not see your name'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('safety-report-submit')));
      await tester.pumpAndSettle();
      expect(repo.callsNamed('report'), isEmpty);
      expect(find.text('Choose what this is about.'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('safety-category-threats')));
      await tester.enterText(
        find.byKey(const ValueKey('safety-report-description')),
        'They threatened me after the appointment.',
      );
      await tester
          .tap(find.byKey(const ValueKey('safety-report-add-evidence')));
      await tester.pumpAndSettle();
      expect(
        find.text('Maximum ${EvidenceRules.maxFiles} files'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('safety-report-submit')));
      await tester.pumpAndSettle();
      final draft =
          repo.callsNamed('report').single.args['draft']! as SafetyReportDraft;
      expect(draft.category, SafetyReportCategory.threats);
      expect(draft.evidencePaths, hasLength(5));
      expect(draft.appointmentId, '42');
      expect(draft.reportedUserId, '77');
      expect(
        find.text(SafetyCopy.reportConfirmation('SC-2002')),
        findsOneWidget,
      );
    });
  });

  group('Blocking', () {
    testWidgets('blocked users list and unblock', (tester) async {
      repo.blocked = () => ok(const [BlockedUser(userId: '77', name: 'Sam')]);
      await pump(tester, const BlockedUsersScreen());
      expect(find.text('Sam'), findsOneWidget);
      expect(
        find.textContaining('Existing bookings are not cancelled'),
        findsOneWidget,
      );
      repo.blocked = () => ok(const []);
      await tester.tap(find.text('Unblock'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unblock').last);
      await tester.pumpAndSettle();
      expect(repo.callsNamed('unblock').single.args['userId'], '77');
      expect(find.text('Sam'), findsNothing);
    });

    testWidgets('profile/chat menu: Report opens the form, Block confirms',
        (tester) async {
      await pump(
        tester,
        Scaffold(
          appBar: AppBar(
            actions: const [SafetyUserMenu(userId: '77', userName: 'Sam')],
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('safety-user-menu')));
      await tester.pumpAndSettle();
      expect(find.text('Report'), findsOneWidget);
      await tester.tap(find.text('Block user'));
      await tester.pumpAndSettle();
      expect(find.text('Block Sam?'), findsOneWidget);
      await tester.tap(find.text('Block'));
      await tester.pumpAndSettle();
      expect(repo.callsNamed('block').single.args['userId'], '77');

      await tester.tap(find.byKey(const ValueKey('safety-user-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Report'));
      await tester.pumpAndSettle();
      expect(find.byType(SafetyReportFormScreen), findsOneWidget);
    });
  });

  group('panel cubit', () {
    test('polls the location only while visible and foregrounded', () async {
      final time = FakeTime();
      final provider = FakeLocationProvider();
      final sharing = AppointmentLocationSharingService(
        repo,
        provider,
        clock: time.clock,
        timerFactory: time.timer,
        observeAppLifecycle: false,
        sessionStatus: session,
      );
      var visible = true;
      final cubit = AppointmentSafetyCubit(
        appointmentId: '42',
        viewerRole: 'customer',
        repository: repo,
        sharingService: sharing,
        timerFactory: time.timer,
        canPoll: () => visible,
      );
      await cubit.start(status: 'in_progress', locationEnabled: true);
      expect(repo.callsNamed('location'), hasLength(1));

      await time.advance(const Duration(seconds: 60));
      expect(repo.callsNamed('location'), hasLength(2));

      visible = false;
      await time.advance(const Duration(minutes: 3));
      expect(repo.callsNamed('location'), hasLength(2));

      visible = true;
      await sharing.setForeground(foreground: false);
      await time.advance(const Duration(minutes: 2));
      expect(repo.callsNamed('location'), hasLength(2));

      await sharing.setForeground(foreground: true);
      await time.advance(const Duration(seconds: 60));
      expect(repo.callsNamed('location'), hasLength(3));

      cubit.updateAppointment(status: 'completed', locationEnabled: false);
      await time.advance(const Duration(minutes: 5));
      expect(repo.callsNamed('location'), hasLength(3));

      await cubit.close();
      await sharing.dispose();
    });
  });
}
