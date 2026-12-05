import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/apointment/appointment_list.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/customer_appointment.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/customer_appointment_list.dart';
import 'package:snip_fair/core/domain/entities/notifications_list/notifications_list.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/app_refresh_coordinator.dart';
import 'package:snip_fair/core/services/notification_service.dart';
import 'package:snip_fair/core/services/push_contract.dart';
import 'package:snip_fair/core/services/realtime/pusher_client.dart';
import 'package:snip_fair/core/services/realtime/realtime_log.dart';
import 'package:snip_fair/core/services/realtime/realtime_registration.dart';
import 'package:snip_fair/core/services/realtime/realtime_service.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/features/appointments/customer_appointments/cubit/customer_appointments_cubit.dart';
import 'package:snip_fair/features/appointments/stylist_appointments/cubit/seller_appoint_mgt_cubit.dart';
import 'package:snip_fair/features/notifications/cubit/notifications_cubit.dart';

/// Regression tests for the two-simulator test (appointment 79): customer
/// 310 booked, stylist 312 accepted. The backend sent `snipfair.changed`
/// to the right users; these pin the app side.

class _MockProfileRepository extends Mock implements ProfileRepository {}

class _MockAppointmentRepository extends Mock
    implements AppointmentRepository {}

const _customerId = '310';
const _stylistId = '312';

/// A Pusher server the test plays (see realtime_test.dart).
class _FakeSocket implements RealtimeSocket {
  final _incoming = StreamController<String>();
  final sent = <Map<String, dynamic>>[];

  @override
  Stream<String> get messages => _incoming.stream;

  @override
  void send(String data) =>
      sent.add(Map<String, dynamic>.from(jsonDecode(data) as Map));

  @override
  Future<void> close() async {
    if (!_incoming.isClosed) await _incoming.close();
  }

  void serverSends(Map<String, dynamic> message) =>
      _incoming.add(jsonEncode(message));

  void established() => serverSends({
        'event': 'pusher:connection_established',
        'data': jsonEncode({'socket_id': '1.1', 'activity_timeout': 120}),
      });

  void confirms(String channel) => serverSends({
        'event': 'pusher_internal:subscription_succeeded',
        'channel': channel,
        'data': '{}',
      });

  void changed(String userId, Map<String, dynamic> payload) => serverSends({
        'event': 'snipfair.changed',
        'channel': 'private-user.$userId',
        'data': jsonEncode(payload),
      });
}

/// Lets CoalescedRefresh (Timer.run) and the fakes' futures complete.
Future<void> _settle() async {
  for (var i = 0; i < 6; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}

SessionStatusHolder _session(String role, String userId) =>
    SessionStatusHolder()
      ..update(status: AuthStatus.authenticated, role: role, userId: userId);

/// The `snipfair.changed` payloads the backend sent in the test.
Map<String, dynamic> _booked({String changeId = 'd4880724'}) => {
      'change_id': changeId,
      'type': 'appointment',
      'event': 'appointment.booked',
      'type_identifier': '79',
      'at': '2026-11-28T18:51:01+00:00',
    };

Map<String, dynamic> _approved({String changeId = 'fa8c93e8'}) => {
      'change_id': changeId,
      'type': 'appointment',
      'event': 'appointment.approved',
      'type_identifier': '79',
      'at': '2026-11-28T18:51:26+00:00',
    };

/// A live realtime connection for the [session]'s user on the fake server.
Future<(RealtimeService, _FakeSocket)> _live(
  SessionStatusHolder session,
  AppRefreshBus bus, {
  SeenChanges? seen,
  String key = 'k',
  String signature = 'k:sig',
}) async {
  final sockets = <_FakeSocket>[];
  final service = RealtimeService(
    session: session,
    publish: bus.publishAll,
    config: () => RealtimeConfig(key: key, cluster: 'eu'),
    authorizer: (_, __) async => signature,
    connector: (_) async => (sockets..add(_FakeSocket())).last,
    seen: seen ?? SeenChanges(),
  )..attach(observeLifecycle: false);
  await _settle();
  sockets.last
    ..established()
    ..confirms('private-user.${session.userId}');
  await _settle();
  expect(service.isLive, isTrue);
  return (service, sockets.last);
}

void _stubNotifications(_MockProfileRepository repo, int Function() count) {
  when(
    () => repo.getNotifications(
      page: any(named: 'page'),
      perPage: any(named: 'perPage'),
    ),
  ).thenAnswer((_) async => ApiResult.success(data: NotificationsList()));
  when(repo.getUnreadNotificationsCount)
      .thenAnswer((_) async => ApiResult.success(data: count()));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppRefreshBus bus;
  late _MockProfileRepository profile;
  late _MockAppointmentRepository appointments;

  setUp(() {
    bus = AppRefreshBus();
    profile = _MockProfileRepository();
    appointments = _MockAppointmentRepository();
    SeenChanges.shared.clear();
  });

  tearDown(() async {
    SeenChanges.shared.clear();
    await bus.dispose();
  });

  group('sign-in loads the bell badge without opening notifications', () {
    testWidgets('an eager provider fetches the unread count on sign-in',
        (tester) async {
      var count = 0;
      _stubNotifications(profile, () => count);
      final session = SessionStatusHolder();
      final coordinator = AppRefreshCoordinator(bus);

      // As app.dart provides it: created with the app, before sign-in.
      await tester.pumpWidget(
        BlocProvider<NotificationsCubit>(
          lazy: false,
          create: (_) => NotificationsCubit(
            profile,
            refreshBus: bus,
            sessionStatus: session,
          ),
          child: const SizedBox(),
        ),
      );
      final cubit = BlocProvider.of<NotificationsCubit>(
        tester.element(find.byType(SizedBox)),
      );
      // Signed out: the existing guard makes no request.
      bus.publish(const RefreshTopic.notifications());
      await tester.pump(const Duration(milliseconds: 5));
      verifyNever(profile.getUnreadNotificationsCount);

      // Sign-in (session restore) as App does it: nobody opens the screen.
      count = 3;
      session.update(
        status: AuthStatus.authenticated,
        role: 'stylist',
        userId: _stylistId,
      );
      coordinator.onAuthenticated();
      await tester.pump(const Duration(milliseconds: 5));
      await tester.pump(const Duration(milliseconds: 5));

      verify(profile.getUnreadNotificationsCount).called(1);
      expect(cubit.unreadCount, 3);
    });

    testWidgets('(why) a lazy provider misses the sign-in refresh',
        (tester) async {
      _stubNotifications(profile, () => 3);
      final session = _session('stylist', _stylistId);
      await tester.pumpWidget(
        BlocProvider<NotificationsCubit>(
          create: (_) => NotificationsCubit(
            profile,
            refreshBus: bus,
            sessionStatus: session,
          ),
          child: const SizedBox(),
        ),
      );
      AppRefreshCoordinator(bus).onAuthenticated();
      await tester.pump(const Duration(milliseconds: 5));
      // Created only now (the bell builds after sign-in): the bus does not
      // replay, so the count was never fetched.
      final cubit = BlocProvider.of<NotificationsCubit>(
        tester.element(find.byType(SizedBox)),
      );
      await tester.pump(const Duration(milliseconds: 5));
      verifyNever(profile.getUnreadNotificationsCount);
      expect(cubit.unreadCount, 0);
    });

    test('app.dart creates the three session cubits eagerly', () {
      final source = File('lib/core/presentation/app.dart').readAsStringSync();
      for (final cubit in [
        'NotificationsCubit',
        'CustomerAppointmentsCubit',
        'SellerAppointMgtCubit',
      ]) {
        expect(
          RegExp(r'lazy: false,\s*create: \(context\) => getIt<'
                  '$cubit'
                  r'>\(\)')
              .hasMatch(source),
          isTrue,
          reason: cubit,
        );
      }
    });

    test(
        'the eager cubits keep their role guards: no request for the wrong '
        'role or before sign-in', () async {
      final customer = _session('customer', _customerId);
      final signedOut = SessionStatusHolder();
      final sellerForCustomer = SellerAppointMgtCubit(
        appointments,
        refreshBus: bus,
        sessionStatus: customer,
      );
      final customerForSignedOut = CustomerAppointmentsCubit(
        appointments,
        refreshBus: bus,
        sessionStatus: signedOut,
      );
      final notificationsSignedOut = NotificationsCubit(
        profile,
        refreshBus: bus,
        sessionStatus: signedOut,
      );

      AppRefreshCoordinator(bus).onAuthenticated();
      await _settle();

      verifyZeroInteractions(appointments);
      verifyZeroInteractions(profile);
      await sellerForCustomer.close();
      await customerForSignedOut.close();
      await notificationsSignedOut.close();
    });
  });

  group('appointment.booked reaches the stylist', () {
    test("the stylist's bell count and list refresh", () async {
      var count = 0;
      _stubNotifications(profile, () => count);
      when(
        () => appointments.getStylistAppointments(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
        ),
      ).thenAnswer(
        (_) async => ApiResult.success(data: StylistAppointmentList(data: [])),
      );
      final session = _session('stylist', _stylistId);
      final notifications = NotificationsCubit(
        profile,
        refreshBus: bus,
        sessionStatus: session,
      );
      final list = SellerAppointMgtCubit(
        appointments,
        refreshBus: bus,
        sessionStatus: session,
      );
      final (service, socket) = await _live(session, bus);

      count = 1;
      socket.changed(_stylistId, _booked());
      await _settle();

      verify(profile.getUnreadNotificationsCount).called(1);
      expect(notifications.unreadCount, 1);
      verify(
        () => appointments.getStylistAppointments(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
        ),
      ).called(1);

      await service.dispose();
      await notifications.close();
      await list.close();
    });

    test("the customer's own channel does not carry the stylist's event",
        () async {
      _stubNotifications(profile, () => 0);
      final session = _session('customer', _customerId);
      final notifications = NotificationsCubit(
        profile,
        refreshBus: bus,
        sessionStatus: session,
      );
      final (service, socket) = await _live(session, bus);

      // Sent to private-user.312: never delivered to (or acted on by) 310.
      socket.changed(_stylistId, _booked());
      await _settle();

      verifyNever(profile.getUnreadNotificationsCount);
      await service.dispose();
      await notifications.close();
    });
  });

  group('appointment.approved reaches the customer', () {
    test("the customer's appointments refetch and show Approved", () async {
      var status = 'pending';
      when(
        () => appointments.getCustomerAppointments(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
        ),
      ).thenAnswer(
        (_) async => ApiResult.success(
          data: CustomerAppointmentList(
            data: [CustomerAppointment(id: 79, status: status)],
          ),
        ),
      );
      _stubNotifications(profile, () => 1);
      final session = _session('customer', _customerId);
      final list = CustomerAppointmentsCubit(
        appointments,
        refreshBus: bus,
        sessionStatus: session,
      );
      final notifications = NotificationsCubit(
        profile,
        refreshBus: bus,
        sessionStatus: session,
      );
      await list.getAppointments();
      expect(list.state.appointments.data!.single.status, 'pending');
      final (service, socket) = await _live(session, bus);

      status = 'approved';
      socket.changed(_customerId, _approved());
      await _settle();

      expect(list.state.appointments.data!.single.status, 'approved');
      expect(notifications.unreadCount, 1);
      await service.dispose();
      await list.close();
      await notifications.close();
    });
  });

  group('duplicate change_id and early events', () {
    NotificationService fcm() => NotificationService.forTesting(
          publishTopics: bus.publishAll,
          display: ({required id, title, body, payload}) async {},
        );

    test('FCM then realtime for the same change: one refresh', () async {
      _stubNotifications(profile, () => 1);
      final session = _session('stylist', _stylistId);
      final notifications = NotificationsCubit(
        profile,
        refreshBus: bus,
        sessionStatus: session,
      );
      final (service, socket) =
          await _live(session, bus, seen: SeenChanges.shared);

      await fcm().handleForegroundMessage(_booked(), messageId: 'm1');
      await _settle();
      socket.changed(_stylistId, _booked());
      await _settle();

      verify(profile.getUnreadNotificationsCount).called(1);
      expect(notifications.unreadCount, 1);
      await service.dispose();
      await notifications.close();
    });

    test('realtime then FCM for the same change: one refresh', () async {
      _stubNotifications(profile, () => 1);
      final session = _session('stylist', _stylistId);
      final notifications = NotificationsCubit(
        profile,
        refreshBus: bus,
        sessionStatus: session,
      );
      final (service, socket) =
          await _live(session, bus, seen: SeenChanges.shared);

      socket.changed(_stylistId, _booked());
      await _settle();
      await fcm().handleForegroundMessage(_booked(), messageId: 'm1');
      await _settle();

      verify(profile.getUnreadNotificationsCount).called(1);
      await service.dispose();
      await notifications.close();
    });

    test('different changes are never suppressed', () async {
      var count = 1;
      _stubNotifications(profile, () => count);
      final session = _session('stylist', _stylistId);
      final notifications = NotificationsCubit(
        profile,
        refreshBus: bus,
        sessionStatus: session,
      );
      final (service, socket) =
          await _live(session, bus, seen: SeenChanges.shared);

      socket.changed(_stylistId, _booked(changeId: 'a'));
      await _settle();
      count = 2;
      socket.changed(_stylistId, _booked(changeId: 'b'));
      await _settle();

      verify(profile.getUnreadNotificationsCount).called(2);
      expect(notifications.unreadCount, 2);
      await service.dispose();
      await notifications.close();
    });

    test(
        'a push that arrives before sign-in completes does not leave the '
        'badge stale, and its realtime duplicate is still skipped', () async {
      var count = 0;
      _stubNotifications(profile, () => count);
      final session = SessionStatusHolder();
      // Eager, as app.dart now creates it.
      final notifications = NotificationsCubit(
        profile,
        refreshBus: bus,
        sessionStatus: session,
      );

      // Cold start: the push is handled while the session is still being
      // restored. Its change id is now "seen"; the cubit's guard skips it.
      count = 1;
      await fcm().handleForegroundMessage(_booked(), messageId: 'm1');
      await _settle();
      verifyNever(profile.getUnreadNotificationsCount);

      // Sign-in completes: the session refresh loads the count anyway.
      session.update(
        status: AuthStatus.authenticated,
        role: 'stylist',
        userId: _stylistId,
      );
      AppRefreshCoordinator(bus).onAuthenticated();
      await _settle();
      verify(profile.getUnreadNotificationsCount).called(1);
      expect(notifications.unreadCount, 1);

      // The realtime copy of the same change arrives later: skipped.
      final (service, socket) =
          await _live(session, bus, seen: SeenChanges.shared);
      socket.changed(_stylistId, _booked());
      await _settle();
      verifyNever(profile.getUnreadNotificationsCount);
      expect(notifications.unreadCount, 1);

      await service.dispose();
      await notifications.close();
    });
  });

  group('debug diagnostics', () {
    late List<String> logs;

    setUp(() {
      logs = [];
      debugRealtimeLogSink = logs.add;
    });

    tearDown(() => debugRealtimeLogSink = null);

    String all() => logs.join('\n');

    test('a working connection logs each step, never the key or signature',
        () async {
      _stubNotifications(profile, () => 1);
      final session = _session('stylist', _stylistId);
      final notifications = NotificationsCubit(
        profile,
        refreshBus: bus,
        sessionStatus: session,
      );
      final (service, socket) = await _live(
        session,
        bus,
        key: 'secret-app-key-123',
        signature: 'secret-app-key-123:hmacSIGNATUREvalue',
      );
      // Extra payload fields (never sent by the backend) are not logged.
      socket.changed(_stylistId, {..._booked(), 'body': 'private text'});
      await _settle();

      final text = all();
      const starting = 'realtime starting for user 312: ws-eu.pusher.com, '
          'channel private-user.312';
      const received = 'received snipfair.changed (type=appointment '
          'event=appointment.booked id=79 change_id=d4880724) -> refresh '
          'notifications';
      for (final step in [
        starting,
        'WebSocket connecting to ws-eu.pusher.com',
        'Pusher connection established',
        'authorising private-user.312',
        'channel auth OK for private-user.312',
        'subscribed to private-user.312',
        'realtime LIVE on private-user.312',
        received,
      ]) {
        expect(text, contains(step));
      }
      expect(logs, everyElement(startsWith('[realtime] ')));
      expect(text, isNot(contains('secret-app-key-123')));
      expect(text, isNot(contains('hmacSIGNATUREvalue')));
      expect(text, isNot(contains('private text')));
      await service.dispose();
      await notifications.close();
    });

    test('realtime disabled by configuration says why', () async {
      expect(realtimeConfigFor('dev', const {}), isNull);
      final service = RealtimeService(
        session: _session('customer', _customerId),
        publish: (_) {},
        config: () => null,
        authorizer: (_, __) async => fail('no auth when off'),
      )..attach(observeLifecycle: false);
      await _settle();

      expect(
        all(),
        contains('Realtime off (dev): DEV_PUSHER_APP_KEY is not set'),
      );
      expect(all(), contains('realtime OFF: no Pusher configuration'));
      await service.dispose();
    });

    test('waiting for sign-in is distinguishable from being off', () async {
      final service = RealtimeService(
        session: SessionStatusHolder(),
        publish: (_) {},
        config: () => const RealtimeConfig(key: 'k', cluster: 'eu'),
        authorizer: (_, __) async => 'k:sig',
        connector: (_) async => _FakeSocket(),
      )..attach(observeLifecycle: false);
      await _settle();
      expect(all(), contains('realtime waiting: no signed-in user yet'));
      expect(all(), isNot(contains('realtime OFF')));
      await service.dispose();
    });

    test('a WebSocket failure is logged with the key masked', () async {
      final client = PusherClient(
        endpoint: const RealtimeConfig(key: 'secret-app-key-123', cluster: 'eu')
            .endpoint,
        authorizer: (_, __) async => 'sig',
        connector: (uri) async => throw WebSocketException(
          'Connection to $uri was not upgraded to websocket',
        ),
        baseDelay: const Duration(hours: 1),
      );
      await client.connect();
      await _settle();

      expect(all(), contains('WebSocket connect failed: WebSocketException'));
      expect(all(), contains('<app-key>'));
      expect(all(), contains('reconnecting in'));
      expect(all(), isNot(contains('secret-app-key-123')));
      await client.dispose();
    });

    test('a refused channel auth and Pusher errors are logged', () async {
      final sockets = <_FakeSocket>[];
      final client = PusherClient(
        endpoint: const RealtimeConfig(key: 'secret-app-key-123', cluster: 'eu')
            .endpoint,
        authorizer: (_, __) async => throw StateError('HTTP 403'),
        connector: (_) async => (sockets..add(_FakeSocket())).last,
      )..subscribe('private-user.312');
      await client.connect();
      await _settle();
      sockets.last.established();
      await _settle();
      expect(
        all(),
        contains('channel auth FAILED for private-user.312: StateError'),
      );

      sockets.last
        ..serverSends({
          'event': 'pusher:subscription_error',
          'channel': 'private-user.312',
          'data': jsonEncode({'type': 'AuthError', 'status': 403}),
        })
        ..serverSends({
          'event': 'pusher:error',
          'data': {
            'code': 4001,
            'message': 'App key secret-app-key-123 not in this cluster.',
          },
        });
      await _settle();
      expect(
        all(),
        contains('subscription to private-user.312 refused by Pusher '
            '(type AuthError, status 403)'),
      );
      expect(all(), contains('Pusher error 4001: App key <app-key> not in'));
      expect(all(), contains('not reconnecting'));
      expect(all(), isNot(contains('secret-app-key-123')));
      await client.dispose();
    });

    test('events the app does not act on are reported as ignored', () async {
      final session = _session('customer', _customerId);
      final (service, socket) = await _live(session, bus);
      socket.serverSends({
        'event': 'appointment.status.updated',
        'channel': 'private-user.$_customerId',
        'data': jsonEncode({'appointment_id': 79, 'status': 'approved'}),
      });
      await _settle();
      expect(
        all(),
        contains('ignored "appointment.status.updated" on '
            'private-user.310 (the app acts on snipfair.changed only)'),
      );
      expect(all(), isNot(contains('approved')));
      await service.dispose();
    });
  });
}
