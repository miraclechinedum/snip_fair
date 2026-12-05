import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/customer_appointment.dart';
import 'package:snip_fair/core/domain/entities/seller_portfolio_list/seller_portfolio.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/push_contract.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/features/appointments/update_create_appointment/cubit/update_create_appointment_cubit.dart';
import 'package:snip_fair/features/safety/cubit/appointment_safety_cubit.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';
import 'package:snip_fair/features/safety/services/appointment_location_sharing_service.dart';

import '../features/safety/safety_fakes.dart';

/// Boundary 4: a push about appointment X never refreshes / overwrites the
/// open screen of appointment Y, end to end (raw FCM data → topicsForPush →
/// AppRefreshBus → screen cubits). The stylist detail cubit is covered by
/// test/features/appointments/stylist_appointment_details_refresh_test.dart.

class _MockAppointmentRepository extends Mock
    implements AppointmentRepository {}

/// Contract-shaped pushes (§5) about [id].
List<Map<String, dynamic>> _pushesAbout(String id) => [
      {
        'type': 'appointment',
        'type_identifier': id,
        'event': 'appointment.started',
      },
      {
        'type': 'appointment',
        'type_identifier': id,
        'event': 'appointment.safety_hold',
      },
      {
        'type': 'safety_checkin',
        'type_identifier': 'c-$id',
        'event': 'checkin.due',
        'appointment_id': id,
      },
      {
        'type': 'safety_case',
        'type_identifier': 'SC-$id',
        'event': 'safety_case.updated',
        'appointment_id': id,
      },
      {
        'type': 'dispute',
        'type_identifier': 'd-$id',
        'event': 'dispute.updated',
        'appointment_id': id,
      },
    ];

void main() {
  late AppRefreshBus bus;

  setUp(() => bus = AppRefreshBus());
  tearDown(() => bus.dispose());

  void deliver(Map<String, dynamic> push) =>
      bus.publishAll(topicsForPush(push));

  test('dispute / safety pushes carry their appointment into the topics', () {
    for (final push in _pushesAbout('42')) {
      expect(
        topicsForPush(push),
        contains(const RefreshTopic.appointmentDetail('42')),
        reason: '${push['type']}',
      );
      expect(
        topicsForPush(push).where((t) => t.concernsAppointment('7')),
        isEmpty,
        reason: '${push['type']}',
      );
    }
  });

  group('customer appointment screen (UpdateCreateAppointmentCubit)', () {
    late _MockAppointmentRepository repo;
    late UpdateCreateAppointmentCubit cubit;
    var serverStatus = 'approved';

    setUp(() async {
      repo = _MockAppointmentRepository();
      serverStatus = 'approved';
      when(() => repo.getCustomerAppointmentById(any())).thenAnswer(
        (i) async => ApiResult.success(
          data: CustomerAppointment(
            id: int.parse(i.positionalArguments.first as String),
            status: serverStatus,
            portfolioId: 3,
          ),
        ),
      );
      when(() => repo.customerFetchPortfolioById(id: any(named: 'id')))
          .thenAnswer(
        (_) async => ApiResult.success(
          data: SellerPortfolio(id: 3, userId: '8', price: 300),
        ),
      );
      when(() => repo.customerFetchStylistById(any())).thenAnswer(
        (_) async => ApiResult.failure(error: RemoteException.httpError(500)),
      );
      cubit = UpdateCreateAppointmentCubit(repo, refreshBus: bus);
      await cubit.fetchAppointmentById('42');
      await flush();
      clearInteractions(repo);
    });

    tearDown(() => cubit.close());

    test('pushes about appointment 7 never refetch or overwrite 42', () async {
      serverStatus = 'completed';
      for (final push in _pushesAbout('7')) {
        deliver(push);
      }
      await flush();

      verifyNever(() => repo.getCustomerAppointmentById(any()));
      expect(cubit.state.fetchAppointmentState.data?.id, 42);
      expect(cubit.state.fetchAppointmentState.data?.status, 'approved');
    });

    for (final push in _pushesAbout('42')) {
      test('${push['type']} ${push['event']} for 42 refreshes 42 once',
          () async {
        serverStatus = 'in_progress';
        deliver(push);
        await flush();

        verify(() => repo.getCustomerAppointmentById('42')).called(1);
        expect(cubit.state.fetchAppointmentState.data?.id, 42);
        expect(cubit.state.fetchAppointmentState.data?.status, 'in_progress');
      });
    }
  });

  group('safety panel (AppointmentSafetyCubit)', () {
    late FakeSafetyRepository repo;
    late AppointmentLocationSharingService sharing;
    late AppointmentSafetyCubit cubit;

    setUp(() async {
      repo = FakeSafetyRepository();
      sharing = AppointmentLocationSharingService(
        repo,
        FakeLocationProvider(),
        refreshBus: bus,
        sessionStatus: SessionStatusHolder()
          ..update(
            status: AuthStatus.authenticated,
            role: 'customer',
            userId: '9',
          ),
        observeAppLifecycle: false,
      );
      cubit = AppointmentSafetyCubit(
        appointmentId: '42',
        viewerRole: 'customer',
        repository: repo,
        sharingService: sharing,
        refreshBus: bus,
        timerFactory: FakeTime().timer,
      );
      await cubit.start(status: 'in_progress', locationEnabled: false);
      repo.calls.clear();
    });

    tearDown(() async {
      await cubit.close();
      await sharing.dispose();
    });

    test('a check-in push for appointment 7 does not reload 42', () async {
      repo.checkins = () => ok(const [PendingCheckin(id: 'c-7')]);
      for (final push in _pushesAbout('7')) {
        deliver(push);
      }
      await flush();
      expect(repo.callsNamed('checkins'), isEmpty);
      expect(cubit.state.checkins, isEmpty);
    });

    test('a check-in push for 42 reloads 42 only', () async {
      repo.checkins = () => ok(const [PendingCheckin(id: 'c-42')]);
      deliver(_pushesAbout('42')[2]);
      await flush();
      expect(
        repo.callsNamed('checkins').map((c) => c.args['id']),
        ['42'],
      );
      expect(cubit.state.checkins.single.id, 'c-42');
    });
  });
}
