import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/models/remote/simple_response.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/domain/entities/apointment/appointment.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/features/appointments/stylist_appointments/details/cubit/seller_appointment_details_cubit.dart';

class _MockAppointmentRepository extends Mock
    implements AppointmentRepository {}

Future<void> _settle() async {
  for (var i = 0; i < 3; i++) {
    await pumpEventQueue();
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late _MockAppointmentRepository repo;
  late AppRefreshBus bus;
  late SellerAppointmentDetailsCubit cubit;

  setUp(() async {
    repo = _MockAppointmentRepository();
    bus = AppRefreshBus();
    when(() => repo.getStylistAppointmentById(any())).thenAnswer(
      (_) async => ApiResult.success(
        data: StylistAppointment(id: 42, status: 'pending'),
      ),
    );
    cubit = SellerAppointmentDetailsCubit(repo, refreshBus: bus);
    await cubit.getAppointmentDetails('42');
    clearInteractions(repo);
  });

  tearDown(() async {
    await cubit.close();
    await bus.dispose();
  });

  test('refreshes in place when its appointment topic fires', () async {
    bus.publishAll(const [
      RefreshTopic.appointments('42'),
      RefreshTopic.appointmentDetail('42'),
      RefreshTopic.safety('42'),
    ]);
    await _settle();

    verify(() => repo.getStylistAppointmentById('42')).called(1);
    // A silent refresh never blanks the screen.
    expect(cubit.state.fetchAppointmentDetailsState.hasSuccess, isTrue);
  });

  test('ignores topics for other appointments', () async {
    bus.publishAll(const [
      RefreshTopic.appointmentDetail('7'),
      RefreshTopic.appointments(),
      RefreshTopic.wallet(),
    ]);
    await _settle();

    verifyNever(() => repo.getStylistAppointmentById(any()));
  });

  test('stops refreshing once the screen closed', () async {
    await cubit.close();
    bus.publish(const RefreshTopic.appointmentDetail('42'));
    await _settle();

    verifyNever(() => repo.getStylistAppointmentById(any()));
  });

  test('a second reject while one is in flight is not sent', () async {
    final completer = Completer<ApiResult<SimpleResponse>>();
    when(
      () => repo.updateStylistAppointment(
        any(),
        verdict: any(named: 'verdict'),
        code: any(named: 'code'),
      ),
    ).thenAnswer((_) => completer.future);

    final first = cubit.rejectAppointment();
    await cubit.rejectAppointment();
    await cubit.acceptAppointment();
    completer.complete(ApiResult.success(data: SimpleResponse.fromJson({})));
    await first;

    verify(
      () => repo.updateStylistAppointment(
        '42',
        verdict: 'reject',
        code: any(named: 'code'),
      ),
    ).called(1);
    verifyNever(
      () => repo.updateStylistAppointment(
        any(),
        verdict: 'approve',
        code: any(named: 'code'),
      ),
    );
  });

  test('only one accept/reject decision can be open at a time', () {
    expect(cubit.beginDecision(), isTrue);
    expect(cubit.beginDecision(), isFalse); // the double tap
    cubit.endDecision();
    expect(cubit.beginDecision(), isTrue);
  });
}
