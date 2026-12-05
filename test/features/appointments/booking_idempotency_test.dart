import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/models/remote/simple_response.dart';
import 'package:snip_fair/core/data/models/server_error.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/domain/entities/apointment/appointment.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/customer_appointment.dart';
import 'package:snip_fair/core/domain/entities/seller_portfolio_list/seller_portfolio.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/features/appointments/stylist_appointments/details/cubit/seller_appointment_details_cubit.dart';
import 'package:snip_fair/features/appointments/update_create_appointment/cubit/update_create_appointment_cubit.dart';
import 'package:snip_fair/features/appointments/update_create_appointment/data/booking_attempt.dart';

class _MockAppointmentRepository extends Mock
    implements AppointmentRepository {}

RemoteException _refusal(int status, {String? code, String? message}) =>
    RemoteException.serverError(
      status,
      ServerError(message: message ?? 'Refused'),
      code: code,
      responseBody: {if (code != null) 'code': code},
    );

void main() {
  late _MockAppointmentRepository repo;
  late UpdateCreateAppointmentCubit cubit;
  late List<ApiResult<CustomerAppointment>> walletAnswers;
  late int keysMade;

  setUp(() {
    UpdateCreateAppointmentCubit.bookingInProgressRetryGap = Duration.zero;
    repo = _MockAppointmentRepository();
    keysMade = 0;
    cubit = UpdateCreateAppointmentCubit(
      repo,
      newIdempotencyKey: () => 'booking-key-${++keysMade}',
    );
    walletAnswers = [];
    when(() => repo.customerFetchPortfolioById(id: any(named: 'id')))
        .thenAnswer(
      (_) async => ApiResult.success(
        data: SellerPortfolio(id: 3, userId: '8', price: 300),
      ),
    );
    when(() => repo.customerFetchStylistById(any())).thenAnswer(
      (_) async => ApiResult.failure(error: RemoteException.httpError(500)),
    );
    when(
      () => repo.createAppointment(
        portfolioId: any(named: 'portfolioId'),
        date: any(named: 'date'),
        time: any(named: 'time'),
        note: any(named: 'note'),
        address: any(named: 'address'),
        idempotencyKey: any(named: 'idempotencyKey'),
      ),
    ).thenAnswer((_) async => walletAnswers.removeAt(0));
    when(
      () => repo.createAppointmentWithCard(
        portfolioId: any(named: 'portfolioId'),
        date: any(named: 'date'),
        time: any(named: 'time'),
        note: any(named: 'note'),
        address: any(named: 'address'),
        idempotencyKey: any(named: 'idempotencyKey'),
      ),
    ).thenAnswer(
      (_) async => ApiResult.failure(error: RemoteException.timeoutError()),
    );
  });

  tearDown(() => cubit.close());

  List<String?> sentKeys() => verify(
        () => repo.createAppointment(
          portfolioId: any(named: 'portfolioId'),
          date: any(named: 'date'),
          time: any(named: 'time'),
          note: any(named: 'note'),
          address: any(named: 'address'),
          idempotencyKey: captureAny(named: 'idempotencyKey'),
        ),
      ).captured.cast<String?>();

  Future<void> prepareBooking(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            cubit.context = context;
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.runAsync(() => cubit.fetchPortfolioById('3'));
    cubit
      ..setPaymentMethod('wallet')
      ..onSelectDate(DateTime(2026, 12, 20))
      ..onSelectTime(const TimeOfDay(hour: 10, minute: 0));
  }

  Future<void> book(WidgetTester tester) =>
      tester.runAsync(cubit.createAppointment);

  group('booking Idempotency-Key', () {
    testWidgets('a resend after no answer reuses the key', (tester) async {
      await prepareBooking(tester);
      walletAnswers.addAll([
        ApiResult.failure(error: RemoteException.timeoutError()),
        ApiResult.failure(error: RemoteException.noInternetError()),
        ApiResult.failure(error: RemoteException.httpError(503)),
        ApiResult.success(data: CustomerAppointment(id: 9)),
      ]);

      for (var i = 0; i < 4; i++) {
        await book(tester);
      }

      expect(sentKeys(), List.filled(4, 'booking-key-1'));
      expect(cubit.state.updateOrCreateAppointmentState.hasSuccess, isTrue);
    });

    testWidgets('after a success the next booking gets a new key',
        (tester) async {
      await prepareBooking(tester);
      walletAnswers.addAll([
        ApiResult.success(data: CustomerAppointment(id: 9)),
        ApiResult.success(data: CustomerAppointment(id: 10)),
      ]);

      await book(tester);
      await book(tester);

      expect(sentKeys(), ['booking-key-1', 'booking-key-2']);
    });

    testWidgets('changing a detail makes a new key', (tester) async {
      await prepareBooking(tester);
      walletAnswers.addAll([
        ApiResult.failure(error: RemoteException.timeoutError()),
        ApiResult.failure(error: RemoteException.timeoutError()),
        ApiResult.failure(error: RemoteException.timeoutError()),
      ]);

      await book(tester);
      cubit.onSelectTime(const TimeOfDay(hour: 11, minute: 0));
      await book(tester);
      cubit.onNotesChanged('Bring towels');
      await book(tester);

      expect(sentKeys(), ['booking-key-1', 'booking-key-2', 'booking-key-3']);
    });

    testWidgets('a definitive refusal ends the attempt', (tester) async {
      await prepareBooking(tester);
      walletAnswers.addAll([
        ApiResult.failure(error: _refusal(403, code: 'USER_BLOCKED')),
        ApiResult.failure(error: _refusal(409, code: 'IDEMPOTENCY_KEY_REUSED')),
        ApiResult.success(data: CustomerAppointment(id: 9)),
      ]);

      await book(tester);
      await book(tester);
      await book(tester);

      expect(sentKeys(), ['booking-key-1', 'booking-key-2', 'booking-key-3']);
    });

    testWidgets('IDEMPOTENCY_REQUEST_IN_PROGRESS: same key, bounded wait',
        (tester) async {
      await prepareBooking(tester);
      final inProgress = ApiResult<CustomerAppointment>.failure(
        error: _refusal(409, code: 'IDEMPOTENCY_REQUEST_IN_PROGRESS'),
      );
      walletAnswers.addAll([
        inProgress,
        inProgress,
        ApiResult.success(data: CustomerAppointment(id: 9)),
      ]);

      await book(tester);

      expect(sentKeys(), List.filled(3, 'booking-key-1'));
      expect(cubit.state.updateOrCreateAppointmentState.hasSuccess, isTrue);
    });

    testWidgets('IN_PROGRESS that never settles: gives up, key kept',
        (tester) async {
      await prepareBooking(tester);
      walletAnswers.addAll([
        for (var i = 0; i < 4; i++)
          ApiResult.failure(
            error: _refusal(409, code: 'IDEMPOTENCY_REQUEST_IN_PROGRESS'),
          ),
        ApiResult.success(data: CustomerAppointment(id: 9)),
      ]);

      await book(tester); // 1 + 3 resends
      expect(cubit.state.updateOrCreateAppointmentState.hasError, isTrue);
      await book(tester); // the customer's Retry

      expect(sentKeys(), List.filled(5, 'booking-key-1'));
    });

    testWidgets('IDEMPOTENCY_KEY_INVALID: resent once with a new key',
        (tester) async {
      await prepareBooking(tester);
      walletAnswers.addAll([
        ApiResult.failure(
            error: _refusal(422, code: 'IDEMPOTENCY_KEY_INVALID')),
        ApiResult.success(data: CustomerAppointment(id: 9)),
      ]);

      await book(tester);

      expect(sentKeys(), ['booking-key-1', 'booking-key-2']);
      expect(cubit.state.updateOrCreateAppointmentState.hasSuccess, isTrue);
    });

    testWidgets('date and time are sent as Y-m-d and g:i A', (tester) async {
      await prepareBooking(tester);
      cubit.onSelectTime(const TimeOfDay(hour: 14, minute: 5));
      walletAnswers.add(ApiResult.success(data: CustomerAppointment(id: 9)));

      await book(tester);

      final sent = verify(
        () => repo.createAppointment(
          portfolioId: any(named: 'portfolioId'),
          date: captureAny(named: 'date'),
          time: captureAny(named: 'time'),
          note: any(named: 'note'),
          address: any(named: 'address'),
          idempotencyKey: any(named: 'idempotencyKey'),
        ),
      ).captured;
      expect(sent, ['2026-12-20', '2:05 PM']);
    });

    testWidgets('card bookings send the key too', (tester) async {
      await prepareBooking(tester);
      cubit.setPaymentMethod('card');

      await tester.runAsync(cubit.initializeCardPayment);
      await tester.runAsync(cubit.initializeCardPayment);

      final keys = verify(
        () => repo.createAppointmentWithCard(
          portfolioId: any(named: 'portfolioId'),
          date: any(named: 'date'),
          time: any(named: 'time'),
          note: any(named: 'note'),
          address: any(named: 'address'),
          idempotencyKey: captureAny(named: 'idempotencyKey'),
        ),
      ).captured;
      expect(keys, ['booking-key-1', 'booking-key-1']);
    });

    test('keys are valid for the backend (8-100 chars, [A-Za-z0-9_-])', () {
      final key = BookingAttempt.forRequest(
        null,
        const BookingRequest(
          portfolioId: '3',
          date: '2026-12-20',
          time: '10:00 AM',
          paymentMethod: 'wallet',
        ),
      ).idempotencyKey;
      expect(key, matches(RegExp(r'^[A-Za-z0-9_-]{8,100}$')));
    });
  });

  group('unavailable or past slot (409 / 422)', () {
    testWidgets('shows the server message and asks for another time',
        (tester) async {
      await prepareBooking(tester);
      walletAnswers.add(
        ApiResult.failure(
          error: _refusal(
            409,
            code: 'SLOT_UNAVAILABLE',
            message: 'That time was just booked. Please pick another.',
          ),
        ),
      );

      await book(tester);

      final error = cubit.state.updateOrCreateAppointmentState.error;
      expect(
        DomainError.from(error).message,
        'That time was just booked. Please pick another.',
      );
      expect(cubit.state.selectedTime, isNull);
      expect(cubit.state.selectedDate, isNotNull);
    });

    test('SLOT_UNAVAILABLE without a message: wording per reason', () {
      RemoteException slot(String reason) => RemoteException.serverError(
            422,
            const ServerError(),
            code: 'SLOT_UNAVAILABLE',
            responseBody: {'code': 'SLOT_UNAVAILABLE', 'reason': reason},
          );
      expect(
        DomainError.from(slot('in_past')).message,
        DomainError.slotInPastMessage,
      );
      expect(
        DomainError.from(slot('outside_schedule')).message,
        DomainError.slotOutsideScheduleMessage,
      );
      expect(
        DomainError.from(slot('conflict')).message,
        DomainError.slotUnavailableMessage,
      );
      expect(DomainError.from(slot('conflict')).shouldRefresh, isTrue);
      expect(
          UpdateCreateAppointmentCubit.isSlotRefusal(slot('in_past')), isTrue);
    });

    test('stylist accept refused with SLOT_UNAVAILABLE refreshes the booking',
        () async {
      when(() => repo.getStylistAppointmentById(any())).thenAnswer(
        (_) async => ApiResult.success(
          data: StylistAppointment(id: 42, status: 'pending'),
        ),
      );
      final details = SellerAppointmentDetailsCubit(repo);
      addTearDown(details.close);
      await details.getAppointmentDetails('42');
      clearInteractions(repo);
      when(
        () => repo.updateStylistAppointment(
          any(),
          verdict: any(named: 'verdict'),
          code: any(named: 'code'),
        ),
      ).thenAnswer(
        (_) async => ApiResult.failure(
          error: _refusal(
            422,
            code: 'SLOT_UNAVAILABLE',
            message: 'You already have a booking at that time.',
          ),
        ),
      );

      await details.acceptAppointment();
      await pumpEventQueue();

      expect(
        DomainError.from(details.state.updateAppointmentState.error).message,
        'You already have a booking at that time.',
      );
      verify(() => repo.getStylistAppointmentById('42')).called(1);
    });

    test('classification', () {
      expect(
        UpdateCreateAppointmentCubit.isSlotRefusal(_refusal(409)),
        isTrue,
      );
      expect(
        UpdateCreateAppointmentCubit.isSlotRefusal(
          RemoteException.serverError(
            422,
            const ServerError(message: 'The selected time is in the past.'),
            responseBody: const {
              'errors': {
                'selected_time': ['The selected time is in the past.'],
              },
            },
          ),
        ),
        isTrue,
      );
      expect(
        UpdateCreateAppointmentCubit.isSlotRefusal(
          _refusal(409, code: 'IDEMPOTENCY_KEY_REUSED'),
        ),
        isFalse,
      );
      expect(
        UpdateCreateAppointmentCubit.isSlotRefusal(
          _refusal(409, code: 'IDEMPOTENCY_REQUEST_IN_PROGRESS'),
        ),
        isFalse,
      );
      expect(
        UpdateCreateAppointmentCubit.isSlotRefusal(
          _refusal(422, code: 'IDENTITY_VERIFICATION_REQUIRED'),
        ),
        isFalse,
      );
    });
  });

  group('no emit after close (screen left mid-request)', () {
    test('booking: cancel answered after close', () async {
      when(() => repo.getCustomerAppointmentById(any())).thenAnswer(
        (_) async => ApiResult.success(data: CustomerAppointment(id: 9)),
      );
      await cubit.fetchAppointmentById('9');
      final answer = Completer<ApiResult<SimpleResponse>>();
      when(
        () => repo.updateCustomerAppointment(
          any(),
          verdict: any(named: 'verdict'),
        ),
      ).thenAnswer((_) => answer.future);

      final cancelling = cubit.cancelAppointment();
      await cubit.close();
      answer.complete(ApiResult.success(data: SimpleResponse.fromJson({})));

      await expectLater(cancelling, completes);
    });

    test('stylist: accept answered after close still refreshes lists',
        () async {
      final bus = AppRefreshBus();
      addTearDown(bus.dispose);
      final topics = <RefreshTopic>[];
      final sub = bus.stream.listen(topics.add);
      addTearDown(sub.cancel);
      when(() => repo.getStylistAppointmentById(any())).thenAnswer(
        (_) async => ApiResult.success(
          data: StylistAppointment(id: 42, status: 'pending'),
        ),
      );
      final details = SellerAppointmentDetailsCubit(repo, refreshBus: bus);
      await details.getAppointmentDetails('42');
      final answer = Completer<ApiResult<SimpleResponse>>();
      when(
        () => repo.updateStylistAppointment(
          any(),
          verdict: any(named: 'verdict'),
          code: any(named: 'code'),
        ),
      ).thenAnswer((_) => answer.future);

      final accepting = details.acceptAppointment();
      await details.close();
      answer.complete(ApiResult.success(data: SimpleResponse.fromJson({})));

      await expectLater(accepting, completes);
      await pumpEventQueue();
      expect(topics, contains(const RefreshTopic.appointments()));
    });

    test('stylist: complete refused after close', () async {
      when(() => repo.getStylistAppointmentById(any())).thenAnswer(
        (_) async => ApiResult.success(
          data: StylistAppointment(id: 42, status: 'confirmed'),
        ),
      );
      final details = SellerAppointmentDetailsCubit(repo);
      await details.getAppointmentDetails('42');
      final answer = Completer<ApiResult<SimpleResponse>>();
      when(
        () => repo.updateStylistAppointment(
          any(),
          verdict: any(named: 'verdict'),
          code: any(named: 'code'),
        ),
      ).thenAnswer((_) => answer.future);

      final completing = details.completeAppointment('1234');
      await details.close();
      answer.complete(ApiResult.failure(error: _refusal(422)));

      await expectLater(completing, completes);
    });
  });
}
