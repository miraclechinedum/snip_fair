import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/features/safety/cubit/appointment_share_cubit.dart';
import 'package:snip_fair/features/safety/cubit/blocked_users.dart';
import 'package:snip_fair/features/safety/data/safety_copy.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';
import 'package:snip_fair/features/safety/data/safety_repository.dart';
import 'package:snip_fair/features/safety/services/appointment_location_provider.dart';
import 'package:snip_fair/features/safety/services/appointment_location_sharing_service.dart';
import 'package:snip_fair/features/safety/services/safety_platform.dart';
import 'package:snip_fair/features/safety/widgets/appointment_safety_panel.dart';

import 'safety_fakes.dart';

/// One-tap Share appointment: link → native share sheet, no options screen.
void main() {
  late FakeSafetyRepository repo;
  late FakeShareSheet shareSheet;
  late SessionStatusHolder session;

  SessionStatusHolder sessionFor(String userId) => SessionStatusHolder()
    ..update(
      status: AuthStatus.authenticated,
      role: 'customer',
      userId: userId,
    );

  AppointmentShare liveShare(String id) => AppointmentShare(
        id: id,
        createdAt: DateTime.now(),
        expiresAt: DateTime.now().add(const Duration(hours: 20)),
      );

  setUp(() {
    ShareLinkMemory.clear();
    repo = FakeSafetyRepository();
    shareSheet = FakeShareSheet();
    session = sessionFor('9');
  });

  AppointmentShareCubit cubitFor({SessionStatusHolder? as}) =>
      AppointmentShareCubit(
        repo,
        shareSheet,
        appointmentId: '42',
        sessionStatus: as ?? session,
      );

  group('share link validation', () {
    test('only {base}/s/{43-character token}', () {
      expect(isUsableShareUrl(kFakeShareUrl), isTrue);
      for (final bad in [
        '',
        '   ',
        'https://snipfair.test/s/',
        'https://snipfair.test/s/short',
        'https://snipfair.test/x/${kFakeShareUrl.split('/').last}',
        'ftp://snipfair.test/s/${kFakeShareUrl.split('/').last}',
        '/s/${kFakeShareUrl.split('/').last}',
        'https://snipfair.test/s/42',
      ]) {
        expect(isUsableShareUrl(bad), isFalse, reason: bad);
      }
    });
  });

  group('AppointmentShareCubit', () {
    test('creates a link and opens the share sheet with the message',
        () async {
      final cubit = cubitFor();
      final result = await cubit.share();

      expect(result.ok, isTrue);
      expect(result.message, isNull);
      expect(repo.callsNamed('createShare').single.args, {'id': '42'});
      expect(shareSheet.shared.single, SafetyCopy.shareMessage(kFakeShareUrl));
      expect(
        shareSheet.shared.single,
        startsWith("I'm sharing my Snipfair appointment with you."),
      );
      expect(shareSheet.subjects.single, SafetyCopy.shareSubject);
      expect(cubit.state.sharing, isFalse);
      expect(cubit.state.activeLinks, 1);
      await cubit.close();
    });

    const ended = 'This appointment has ended and can no longer be shared.';
    const canceled = "This appointment was cancelled, so it can't be shared.";
    const notApproved = 'This appointment can be shared once it has been approved.';
    for (final (label, failure, kind, message) in [
      // The reported case: the backend's own wording is shown.
      (
        'ended (past appointment)',
        httpFailure(409, code: 'SHARE_APPOINTMENT_ENDED', message: ended),
        ShareFailure.ended,
        ended,
      ),
      (
        'cancelled',
        httpFailure(409, code: 'SHARE_APPOINTMENT_CANCELED', message: canceled),
        ShareFailure.canceled,
        canceled,
      ),
      (
        'not eligible yet',
        httpFailure(409, code: 'SHARE_NOT_AVAILABLE', message: notApproved),
        ShareFailure.notEligible,
        notApproved,
      ),
      (
        'ended, no server message',
        httpFailure(409, code: 'SHARE_APPOINTMENT_ENDED', message: ''),
        ShareFailure.ended,
        SafetyCopy.shareEnded,
      ),
      (
        'limit reached',
        httpFailure(409, code: 'SHARE_LIMIT_REACHED', message: 'server text'),
        ShareFailure.limitReached,
        SafetyCopy.shareLimitReached,
      ),
      (
        'not a participant',
        httpFailure(404, code: 'APPOINTMENT_NOT_FOUND', message: 'Appointment not found.'),
        ShareFailure.unauthorized,
        SafetyCopy.shareUnauthorized,
      ),
      (
        'signed out',
        httpFailure(401, message: 'Unauthenticated.'),
        ShareFailure.unauthorized,
        SafetyCopy.shareUnauthorized,
      ),
      ('offline', offlineFailure, ShareFailure.network, SafetyCopy.shareOffline),
      (
        'server unreachable',
        const RemoteException.noInternetError(),
        ShareFailure.network,
        SafetyCopy.shareOffline,
      ),
      (
        'throttled',
        httpFailure(429, message: 'Too Many Attempts.'),
        ShareFailure.rateLimited,
        SafetyCopy.shareRateLimited,
      ),
      (
        'server error never shows its body',
        httpFailure(500, message: 'SQLSTATE[42S22] at /var/www/app/Services/AppointmentShares.php:42 user_id=310'),
        ShareFailure.server,
        SafetyCopy.shareFailed,
      ),
      (
        'known code on a 5xx is still a server error',
        httpFailure(503, code: 'SHARE_APPOINTMENT_ENDED', message: 'Service Unavailable'),
        ShareFailure.ended,
        SafetyCopy.shareEnded,
      ),
      (
        'unknown 4xx code',
        httpFailure(422, code: 'SOMETHING_NEW', message: 'Raw validation text'),
        ShareFailure.server,
        SafetyCopy.shareFailed,
      ),
    ]) {
      test('create failure ($label): specific message, no share sheet',
          () async {
        repo.createShareResult = () => err(failure);
        final cubit = cubitFor();
        final result = await cubit.share();

        expect(result.ok, isFalse);
        expect(result.failure, kind);
        expect(result.message, message);
        expect(result.message, isNot(contains('SQLSTATE')));
        expect(result.message, isNot(contains('310')));
        expect(shareSheet.shared, isEmpty);
        expect(cubit.state.sharing, isFalse);
        await cubit.close();
      });
    }

    test('an overlong server message is not shown', () {
      final (kind, message) = describeShareFailure(
        httpFailure(409, code: 'SHARE_NOT_AVAILABLE', message: 'x' * 500),
      );
      expect(kind, ShareFailure.notEligible);
      expect(message, SafetyCopy.shareNotAvailable);
    });

    for (final url in ['', 'https://snipfair.test/s/', 'not a url']) {
      test('an empty or malformed link is never shared ("$url")', () async {
        repo.createShareResult =
            () => ok(CreatedAppointmentShare(id: '7', url: url));
        final cubit = cubitFor();
        final result = await cubit.share();

        expect(result.ok, isFalse);
        expect(result.message, SafetyCopy.shareInvalidLink);
        expect(shareSheet.shared, isEmpty);
        expect(ShareLinkMemory.get('42', '9'), isNull);
        await cubit.close();
      });
    }

    test('repeated taps while preparing make one request', () async {
      final gate = Completer<void>();
      repo.createShareGate = gate;
      final cubit = cubitFor();

      final first = cubit.share();
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state.sharing, isTrue);
      final again = await cubit.share();
      final andAgain = await cubit.share();
      expect(again.ok, isFalse);
      expect(again.message, isNull, reason: 'an ignored tap says nothing');
      expect(andAgain.ok, isFalse);

      gate.complete();
      expect((await first).ok, isTrue);
      expect(repo.callsNamed('createShare'), hasLength(1));
      expect(shareSheet.shared, hasLength(1));
      await cubit.close();
    });

    test('closing the share sheet is not an error', () async {
      shareSheet.outcome = ShareSheetOutcome.dismissed;
      final cubit = cubitFor();
      final result = await cubit.share();

      expect(result.ok, isTrue);
      expect(result.message, isNull);
      await cubit.close();
    });

    test('an unreported outcome (Android) is not an error', () async {
      shareSheet.outcome = ShareSheetOutcome.unknown;
      final cubit = cubitFor();
      expect((await cubit.share()).message, isNull);
      await cubit.close();
    });

    test('a share sheet that cannot open says so', () async {
      shareSheet.outcome = ShareSheetOutcome.failed;
      final cubit = cubitFor();
      final result = await cubit.share();

      expect(result.ok, isFalse);
      expect(result.message, SafetyCopy.shareSheetUnavailable);
      await cubit.close();
    });

    test('sharing again re-sends the same live link', () async {
      final cubit = cubitFor();
      await cubit.share();
      repo.shares = () => ok([liveShare('7')]);

      final again = await cubit.share();
      expect(again.ok, isTrue);
      expect(repo.callsNamed('createShare'), hasLength(1));
      expect(repo.callsNamed('shares'), hasLength(1), reason: 'checked live');
      expect(shareSheet.shared, hasLength(2));
      expect(shareSheet.shared.last, shareSheet.shared.first);
      await cubit.close();

      // A new screen (new cubit) in the same session re-uses it too.
      final later = cubitFor();
      await later.share();
      expect(repo.callsNamed('createShare'), hasLength(1));
      await later.close();
    });

    test('a link revoked elsewhere is replaced, not re-shared', () async {
      final cubit = cubitFor();
      await cubit.share();
      repo.shares = () => ok([
            AppointmentShare(
              id: '7',
              expiresAt: DateTime.now().add(const Duration(hours: 20)),
              revokedAt: DateTime.now(),
            ),
          ]);

      await cubit.share();
      expect(repo.callsNamed('createShare'), hasLength(2));
      await cubit.close();
    });

    test('a link that cannot be checked is replaced', () async {
      final cubit = cubitFor();
      await cubit.share();
      repo.shares = () => err(offlineFailure);

      await cubit.share();
      expect(repo.callsNamed('createShare'), hasLength(2));
      await cubit.close();
    });

    test('a link about to expire is replaced without asking', () async {
      repo.createShareResult = () => ok(
            CreatedAppointmentShare(
              id: '7',
              url: kFakeShareUrl,
              expiresAt: DateTime.now().add(const Duration(minutes: 5)),
            ),
          );
      final cubit = cubitFor();
      await cubit.share();
      await cubit.share();
      expect(repo.callsNamed('createShare'), hasLength(2));
      expect(repo.callsNamed('shares'), isEmpty);
      await cubit.close();
    });

    test('another account on this device never re-uses the link', () async {
      final first = cubitFor();
      await first.share();
      await first.close();
      repo.shares = () => ok([liveShare('7')]);

      final other = cubitFor(as: sessionFor('10'));
      await other.share();
      expect(repo.callsNamed('createShare'), hasLength(2));
      await other.close();
    });

    test('stop sharing revokes every link and forgets this one', () async {
      final cubit = cubitFor();
      await cubit.share();
      repo.revokeAll = () => ok(2);

      final result = await cubit.stopSharing();
      expect(result.ok, isTrue);
      expect(result.message, SafetyCopy.sharingStopped);
      expect(repo.callsNamed('revokeAll').single.args, {'id': '42'});
      expect(cubit.state.activeLinks, 0);
      expect(ShareLinkMemory.get('42', '9'), isNull);

      repo.shares = () => ok([liveShare('7')]);
      await cubit.share();
      expect(repo.callsNamed('createShare'), hasLength(2));
      await cubit.close();
    });

    test('stop sharing failure keeps the state and says so', () async {
      repo.revokeAll = () => err(httpFailure(500));
      final cubit = cubitFor();
      final result = await cubit.stopSharing();
      expect(result.ok, isFalse);
      expect(result.message, SafetyCopy.stopSharingFailed);
      expect(cubit.state.stopping, isFalse);
      await cubit.close();
    });
  });

  group('Appointment details panel', () {
    late AppointmentLocationSharingService sharing;

    setUp(() {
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
        ..registerSingleton<AppointmentLocationProvider>(
          FakeLocationProvider(),
        )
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
      List<String> actions = const ['safety', 'share'],
      String status = 'approved',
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

    testWidgets('tap opens the native share sheet directly', (tester) async {
      await pumpPanel(tester);
      final routesBefore = find.byType(Scaffold).evaluate().length;

      await tester.tap(shareButton);
      await tester.pumpAndSettle();

      expect(repo.callsNamed('createShare').single.args, {'id': '42'});
      expect(shareSheet.shared.single, SafetyCopy.shareMessage(kFakeShareUrl));
      // No intermediate screen, options or second button.
      expect(find.byType(Scaffold).evaluate().length, routesBefore);
      expect(find.text('Create link and share'), findsNothing);
      expect(find.textContaining('Include live location'), findsNothing);
      expect(find.textContaining('Include appointment address'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('loading state; taps while preparing are ignored',
        (tester) async {
      final gate = Completer<void>();
      repo.createShareGate = gate;
      await pumpPanel(tester);

      await tester.tap(shareButton);
      await tester.pump();
      expect(
        find.byKey(const ValueKey('safety-panel-share-loading')),
        findsOneWidget,
      );
      expect(find.text(SafetyCopy.sharingInProgressLabel), findsOneWidget);
      expect(tester.widget<TextButton>(shareButton).onPressed, isNull);
      await tester.tap(shareButton, warnIfMissed: false);
      await tester.tap(shareButton, warnIfMissed: false);

      gate.complete();
      await tester.pumpAndSettle();
      expect(repo.callsNamed('createShare'), hasLength(1));
      expect(shareSheet.shared, hasLength(1));
      expect(find.text(SafetyCopy.shareAppointmentLabel), findsOneWidget);
    });

    testWidgets('failure shows an error and never opens the share sheet',
        (tester) async {
      repo.createShareResult = () => err(httpFailure(500));
      await pumpPanel(tester);

      await tester.tap(shareButton);
      await tester.pumpAndSettle();

      expect(shareSheet.shared, isEmpty);
      expect(find.text(SafetyCopy.shareFailed), findsOneWidget);
    });

    testWidgets('the backend reason is shown for the reported past booking',
        (tester) async {
      // Differs from the app's fallback copy, so this proves the server's
      // wording is what the user sees.
      const serverWording =
          'This appointment ended on 7 October and can no longer be shared.';
      repo.createShareResult = () => err(
            httpFailure(
              409,
              code: 'SHARE_APPOINTMENT_ENDED',
              message: serverWording,
            ),
          );
      await pumpPanel(tester);

      await tester.tap(shareButton);
      await tester.pumpAndSettle();

      expect(find.text(serverWording), findsOneWidget);
      expect(find.text("This appointment can't be shared now."), findsNothing);
      expect(shareSheet.shared, isEmpty);
    });

    testWidgets('only offered when the appointment can be shared',
        (tester) async {
      await pumpPanel(tester, actions: const ['safety'], status: 'pending');
      expect(shareButton, findsNothing);
    });

    testWidgets('Safety sheet shares in one tap too', (tester) async {
      await pumpPanel(tester);
      await tester.tap(find.byKey(const ValueKey('safety-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('safety-share-details')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('safety-sheet')), findsNothing);
      expect(repo.callsNamed('createShare'), hasLength(1));
      expect(shareSheet.shared, hasLength(1));
    });

    testWidgets('Stop sharing appears with live links and revokes them',
        (tester) async {
      repo.shares = () => ok([liveShare('5'), liveShare('6')]);
      await pumpPanel(tester);
      final stop = find.byKey(const ValueKey('safety-panel-stop-sharing'));
      expect(stop, findsOneWidget);

      await tester.tap(stop);
      await tester.pumpAndSettle();
      expect(find.text(SafetyCopy.stopSharingTitle), findsOneWidget);
      await tester.tap(find.text(SafetyCopy.stopSharingLabel).last);
      await tester.pumpAndSettle();

      expect(repo.callsNamed('revokeAll').single.args, {'id': '42'});
      expect(find.text(SafetyCopy.sharingStopped), findsOneWidget);
      expect(stop, findsNothing);
    });

    testWidgets('links already sent can be stopped after completion',
        (tester) async {
      repo.shares = () => ok([liveShare('5')]);
      await pumpPanel(tester, actions: const [], status: 'completed');
      expect(shareButton, findsNothing);
      expect(
        find.byKey(const ValueKey('safety-panel-stop-sharing')),
        findsOneWidget,
      );
    });

    testWidgets('no Stop sharing without live links', (tester) async {
      repo.shares = () => ok([
            AppointmentShare(
              id: '5',
              expiresAt: DateTime.now().subtract(const Duration(minutes: 1)),
            ),
          ]);
      await pumpPanel(tester);
      expect(
        find.byKey(const ValueKey('safety-panel-stop-sharing')),
        findsNothing,
      );
    });
  });
}
