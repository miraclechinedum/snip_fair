import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/apointment/appointment.dart';
import 'package:snip_fair/core/domain/entities/apointment/appointment_list.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/customer_appointment_list.dart';
import 'package:snip_fair/core/domain/entities/notifications_list/notification_datum.dart';
import 'package:snip_fair/core/domain/entities/notifications_list/notifications_list.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/app_refresh_coordinator.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/features/appointments/customer_appointments/cubit/customer_appointments_cubit.dart';
import 'package:snip_fair/features/appointments/stylist_appointments/cubit/seller_appoint_mgt_cubit.dart';
import 'package:snip_fair/features/notifications/cubit/notifications_cubit.dart';

class _MockProfileRepository extends Mock implements ProfileRepository {}

class _MockAppointmentRepository extends Mock
    implements AppointmentRepository {}

/// Lets queued bus events and the coalesced (zero-timer) refreshes run.
Future<void> settle() async {
  for (var i = 0; i < 3; i++) {
    await pumpEventQueue();
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late AppRefreshBus bus;
  late SessionStatusHolder session;

  setUp(() {
    bus = AppRefreshBus();
    session = SessionStatusHolder()
      ..update(status: AuthStatus.authenticated, role: 'customer', userId: '1');
  });

  tearDown(() => bus.dispose());

  group('AppRefreshBus', () {
    test('delivers topics to a live cubit and stops after close', () async {
      final repo = _MockProfileRepository();
      when(
        () => repo.getNotifications(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
        ),
      ).thenAnswer((_) async => ApiResult.success(data: NotificationsList()));
      final cubit = NotificationsCubit(
        repo,
        refreshBus: bus,
        sessionStatus: session,
      );

      bus.publish(const RefreshTopic.notifications());
      await settle();
      verify(
        () => repo.getNotifications(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
        ),
      ).called(1);

      await cubit.close();
      bus.publish(const RefreshTopic.notifications());
      await settle();
      verifyNever(
        () => repo.getNotifications(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
        ),
      );
    });

    test('a burst of related topics causes one fetch', () async {
      final repo = _MockAppointmentRepository();
      when(
        () => repo.getCustomerAppointments(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
        ),
      ).thenAnswer(
        (_) async => ApiResult.success(data: CustomerAppointmentList()),
      );
      final cubit = CustomerAppointmentsCubit(
        repo,
        refreshBus: bus,
        sessionStatus: session,
      );
      addTearDown(cubit.close);

      bus.publishAll(const [
        RefreshTopic.appointments('4'),
        RefreshTopic.appointmentDetail('4'),
      ]);
      await settle();

      verify(
        () => repo.getCustomerAppointments(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
        ),
      ).called(1);
    });

    test('topics are ignored by cubits of the other role', () async {
      final repo = _MockAppointmentRepository();
      final stylistCubit = SellerAppointMgtCubit(
        repo,
        refreshBus: bus,
        sessionStatus: session, // a customer session
      );
      addTearDown(stylistCubit.close);

      bus.publish(const RefreshTopic.appointments());
      await settle();

      verifyNever(
        () => repo.getStylistAppointments(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
        ),
      );
    });
  });

  group('NotificationsCubit refresh', () {
    test('keeps the previous list (and badge) while refreshing', () async {
      final repo = _MockProfileRepository();
      final completer = Completer<ApiResult<NotificationsList>>();
      var calls = 0;
      when(
        () => repo.getNotifications(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
        ),
      ).thenAnswer((_) {
        calls++;
        if (calls == 1) {
          return Future.value(
            ApiResult.success(
              data: NotificationsList(
                data: [NotificationDatum(id: 1, isRead: false)],
              ),
            ),
          );
        }
        return completer.future;
      });
      final cubit = NotificationsCubit(repo, sessionStatus: session);
      addTearDown(cubit.close);

      await cubit.fetchNotifications(isInitial: true);
      expect(cubit.unreadCount, 1);

      final refreshing = cubit.fetchNotifications(isInitial: true);
      expect(cubit.state.notificationsListState.isLoading, isTrue);
      expect(cubit.state.notificationsListState.data, hasLength(1));
      expect(cubit.unreadCount, 1);

      completer.complete(
        const ApiResult.failure(error: RemoteException.timeoutError()),
      );
      await refreshing;
      expect(cubit.state.notificationsListState.hasError, isTrue);
      expect(cubit.state.notificationsListState.data, hasLength(1));
      expect(cubit.unreadCount, 1);
    });
  });

  group('appointment list failure', () {
    test('is an error state, not an empty list', () async {
      final repo = _MockAppointmentRepository();
      when(
        () => repo.getStylistAppointments(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
        ),
      ).thenAnswer(
        (_) async =>
            const ApiResult.failure(error: RemoteException.noInternetError()),
      );
      final cubit = SellerAppointMgtCubit(repo);
      addTearDown(cubit.close);

      await cubit.getAppointments();

      expect(cubit.state.appointments.hasError, isTrue);
      expect(cubit.state.appointments.isLoading, isFalse);
    });

    test('a refresh keeps the rows already shown', () async {
      final repo = _MockAppointmentRepository();
      when(
        () => repo.getStylistAppointments(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
        ),
      ).thenAnswer(
        (_) async => ApiResult.success(
          data: StylistAppointmentList(data: [StylistAppointment(id: 1)]),
        ),
      );
      final cubit = SellerAppointMgtCubit(repo);
      addTearDown(cubit.close);
      await cubit.getAppointments();

      final refresh = cubit.getAppointments();
      expect(cubit.state.appointments.data, hasLength(1));
      await refresh;
    });
  });

  group('AppRefreshCoordinator', () {
    late DateTime now;
    late List<RefreshTopic> published;
    late AppRefreshCoordinator coordinator;
    late StreamSubscription<RefreshTopic> sub;

    setUp(() {
      now = DateTime(2026);
      published = [];
      sub = bus.stream.listen(published.add);
      coordinator = AppRefreshCoordinator(bus, clock: () => now);
    });

    tearDown(() => sub.cancel());

    test('sign-in refetches appointments, chats, notifications, money',
        () async {
      coordinator.onAuthenticated();
      await settle();

      expect(
        published,
        containsAll(const [
          RefreshTopic.appointments(),
          RefreshTopic.conversations(),
          RefreshTopic.notifications(),
          RefreshTopic.wallet(),
          RefreshTopic.earnings(),
        ]),
      );
    });

    test('resume refreshes at most once per 30 s', () async {
      expect(coordinator.onResume(), isTrue);
      now = now.add(const Duration(seconds: 10));
      expect(coordinator.onResume(), isFalse);
      now = now.add(const Duration(seconds: 21));
      expect(coordinator.onResume(), isTrue);
      await settle();
      expect(
        published.where((t) => t == const RefreshTopic.notifications()),
        hasLength(2),
      );
    });

    test('a tab refreshes only when its data is older than 60 s', () {
      coordinator.onAuthenticated();
      expect(coordinator.onTabSelected(AppTab.appointments), isFalse);
      now = now.add(const Duration(seconds: 61));
      expect(coordinator.onTabSelected(AppTab.appointments), isTrue);
      expect(coordinator.onTabSelected(AppTab.appointments), isFalse);
      expect(coordinator.onTabSelected(AppTab.explore), isFalse);
    });

    test('maps tab indexes per role', () {
      expect(appTabAt(1, isStylist: true), AppTab.appointments);
      expect(appTabAt(2, isStylist: false), AppTab.appointments);
      expect(appTabAt(0, isStylist: true), AppTab.dashboard);
      expect(appTabAt(9, isStylist: false), isNull);
    });
  });
}
