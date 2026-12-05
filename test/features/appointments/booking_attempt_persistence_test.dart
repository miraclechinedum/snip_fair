
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/models/server_error.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/domain/entities/checkout_payment/checkout_payment_data.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/customer_appointment.dart';
import 'package:snip_fair/core/domain/entities/seller_portfolio_list/seller_portfolio.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/location_service.dart';
import 'package:snip_fair/core/utils/preferences/access_token_store.dart';
import 'package:snip_fair/features/appointments/update_create_appointment/cubit/update_create_appointment_cubit.dart';
import 'package:snip_fair/features/appointments/update_create_appointment/data/booking_attempt.dart';
import 'package:snip_fair/features/appointments/update_create_appointment/data/booking_attempt_reconciler.dart';
import 'package:snip_fair/features/appointments/update_create_appointment/data/booking_attempt_store.dart';

class _MockAppointmentRepository extends Mock
    implements AppointmentRepository {}

/// Secure storage that is unavailable (locked Keychain, Keystore error).
class _BrokenSecureStore implements SecureValueStore {
  int calls = 0;

  @override
  Future<String?> read(String key) async {
    calls++;
    throw StateError('keychain unavailable');
  }

  @override
  Future<void> write(String key, String value) async {
    calls++;
    throw StateError('keychain unavailable');
  }

  @override
  Future<void> delete(String key) async {
    calls++;
    throw StateError('keychain unavailable');
  }
}

RemoteException _refusal(int status, {String? code}) =>
    RemoteException.serverError(
      status,
      const ServerError(message: 'Refused'),
      code: code,
      responseBody: {if (code != null) 'code': code},
    );

/// The app's sign-in session as the booking cubit sees it.
class _Session {
  _Session([this.userId = '7']);

  String? userId;
  int epoch = 0;

  void logout() {
    userId = null;
    epoch++;
  }

  void login(String id) {
    userId = id;
    epoch++;
  }
}

ApiResult<BookingAttemptStatus> _status(Map<String, dynamic> json) =>
    ApiResult.success(data: BookingAttemptStatus.fromJson(json));

final _none = _status({'state': 'none'});
final _inProgress = _status({'state': 'in_progress'});
ApiResult<BookingAttemptStatus> _booked({
  String method = 'wallet',
  bool pending = false,
  String status = 'pending',
}) =>
    _status({
      'state': 'booked',
      'payment_method': method,
      'payment_pending': pending,
      'appointment': {'id': 9, 'status': status, 'portfolio_id': 3},
    });

const _checkout = CheckoutPaymentData(
  appointmentId: '9',
  isInitialized: true,
  depositId: '55',
  checkoutId: 'chk-original',
  redirectUrl: 'https://checkout.example.test/pay/chk-original',
);

void main() {
  late _MockAppointmentRepository repo;
  late InMemorySecureValueStore device; // what survives an app restart
  late DateTime now;
  late List<ApiResult<CustomerAppointment>> walletAnswers;
  late List<ApiResult<CheckoutPaymentData>> cardAnswers;
  // Answers of GET .../book/attempts/{key}; `none` once empty.
  late List<ApiResult<BookingAttemptStatus>> statusAnswers;
  // Every key sent / queried, in order (verify() can only be read once).
  late List<String?> sentWallet;
  late List<String?> sentCard;
  late List<String> queried;
  late int keysMade;
  late List<UpdateCreateAppointmentCubit> cubits;

  setUp(() {
    UpdateCreateAppointmentCubit.bookingInProgressRetryGap = Duration.zero;
    repo = _MockAppointmentRepository();
    device = InMemorySecureValueStore();
    now = DateTime.utc(2026, 11, 30, 9);
    walletAnswers = [];
    cardAnswers = [];
    statusAnswers = [];
    sentWallet = [];
    sentCard = [];
    queried = [];
    keysMade = 0;
    cubits = [];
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
    ).thenAnswer((i) async {
      sentWallet.add(i.namedArguments[#idempotencyKey] as String?);
      return walletAnswers.removeAt(0);
    });
    when(
      () => repo.createAppointmentWithCard(
        portfolioId: any(named: 'portfolioId'),
        date: any(named: 'date'),
        time: any(named: 'time'),
        note: any(named: 'note'),
        address: any(named: 'address'),
        idempotencyKey: any(named: 'idempotencyKey'),
      ),
    ).thenAnswer((i) async {
      sentCard.add(i.namedArguments[#idempotencyKey] as String?);
      return cardAnswers.removeAt(0);
    });
    when(() => repo.bookingAttemptStatus(any())).thenAnswer((i) async {
      queried.add(i.positionalArguments.single as String);
      return statusAnswers.isEmpty ? _none : statusAnswers.removeAt(0);
    });
    when(() => repo.getCustomerAppointmentById(any())).thenAnswer(
      (_) async => ApiResult.success(
        data: CustomerAppointment(id: 9, status: 'pending', amount: 300),
      ),
    );
  });

  tearDown(() async {
    for (final cubit in cubits) {
      await cubit.close();
    }
  });

  /// A fresh store on the device's storage: what the app has after a
  /// restart.
  BookingAttemptStore launchStore({SecureValueStore? secure}) =>
      BookingAttemptStore(secure: secure ?? device, clock: () => now);

  UpdateCreateAppointmentCubit newCubit(
    BookingAttemptStore store, {
    String? userId = '7',
    _Session? session,
    AppRefreshBus? bus,
  }) {
    final current = session ?? _Session(userId);
    final cubit = UpdateCreateAppointmentCubit(
      repo,
      newIdempotencyKey: () => 'booking-key-${++keysMade}',
      bookingAttempts: store,
      currentUserId: () => current.userId,
      currentSession: () => current.epoch,
      refreshBus: bus,
      refreshLocation: () async => LocationRefreshResult.unavailable,
    );
    cubits.add(cubit);
    return cubit;
  }

  Future<void> prepare(
    WidgetTester tester,
    UpdateCreateAppointmentCubit cubit, {
    String method = 'wallet',
    TimeOfDay time = const TimeOfDay(hour: 10, minute: 0),
  }) async {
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
      ..setPaymentMethod(method)
      ..onSelectDate(DateTime(2026, 12, 20))
      ..onSelectTime(time)
      ..onNotesChanged('Bring towels');
  }

  Future<void> book(WidgetTester tester, UpdateCreateAppointmentCubit cubit) =>
      tester.runAsync(cubit.createAppointment);

  List<String?> walletKeys() => sentWallet;

  List<String?> cardKeys() => sentCard;

  Future<List<StoredBookingAttempt>> storedOn(
    WidgetTester tester,
    String userId,
  ) async {
    final store = launchStore();
    await tester.runAsync(() => store.hasUnresolved(userId));
    return store.attemptsInMemoryOf(userId);
  }

  List<String> statusKeys() => queried;

  ApiResult<CustomerAppointment> timeout() =>
      const ApiResult.failure(error: RemoteException.timeoutError());

  group('persisted booking attempts', () {
    testWidgets('timeout then retry: same key, saved before it was sent',
        (tester) async {
      final cubit = newCubit(launchStore());
      await prepare(tester, cubit);
      walletAnswers.addAll([
        timeout(),
        ApiResult.success(data: CustomerAppointment(id: 9)),
      ]);

      await book(tester, cubit);
      final saved = await storedOn(tester, '7');
      expect(saved.single.idempotencyKey, 'booking-key-1');
      expect(saved.single.portfolioId, '3');
      // Details only as a digest: no note or address in clear, no token.
      final raw = device.values[BookingAttemptStore.secureKey]!;
      expect(raw, isNot(contains('towels')));
      expect(raw, contains('"users":{"7":'));

      await book(tester, cubit);
      expect(walletKeys(), ['booking-key-1', 'booking-key-1']);
      expect(cubit.state.updateOrCreateAppointmentState.hasSuccess, isTrue);
      expect(device.values, isNot(contains(BookingAttemptStore.secureKey)));
    });

    testWidgets(
        'app restart: the retry reuses the saved key, the replay is a '
        'success and ends the attempt', (tester) async {
      final before = newCubit(launchStore());
      await prepare(tester, before);
      walletAnswers.add(timeout()); // booked server-side, answer lost
      await book(tester, before);
      await tester.runAsync(before.close);

      // Restart: new store and cubit, same device storage.
      final after = newCubit(launchStore());
      await prepare(tester, after);
      walletAnswers.add(ApiResult.success(data: CustomerAppointment(id: 9)));
      await book(tester, after);

      expect(walletKeys(), ['booking-key-1', 'booking-key-1']);
      expect(keysMade, 1);
      expect(after.state.updateOrCreateAppointmentState.hasSuccess, isTrue);
      expect(after.state.fetchAppointmentState.data?.id, 9);
      expect(await storedOn(tester, '7'), isEmpty);
    });

    testWidgets('after a restart, changed details get a new key; the old '
        'unresolved attempt stays', (tester) async {
      final before = newCubit(launchStore());
      await prepare(tester, before);
      walletAnswers.add(timeout());
      await book(tester, before);

      final after = newCubit(launchStore());
      await prepare(tester, after, time: const TimeOfDay(hour: 11, minute: 0));
      walletAnswers.add(timeout());
      await book(tester, after);

      expect(walletKeys(), ['booking-key-1', 'booking-key-2']);
      expect(
        (await storedOn(tester, '7')).map((a) => a.idempotencyKey),
        ['booking-key-1', 'booking-key-2'],
      );
    });

    testWidgets('a non-retryable refusal ends the saved attempt',
        (tester) async {
      final cubit = newCubit(launchStore());
      await prepare(tester, cubit);
      walletAnswers.addAll([
        timeout(),
        ApiResult.failure(error: _refusal(400)), // e.g. balance
      ]);

      await book(tester, cubit);
      await book(tester, cubit);

      expect(await storedOn(tester, '7'), isEmpty);
    });

    testWidgets('double tap: one request in flight, one key', (tester) async {
      final cubit = newCubit(launchStore());
      await prepare(tester, cubit);
      // The answer arrives a little later (real time: runAsync).
      when(
        () => repo.createAppointment(
          portfolioId: any(named: 'portfolioId'),
          date: any(named: 'date'),
          time: any(named: 'time'),
          note: any(named: 'note'),
          address: any(named: 'address'),
          idempotencyKey: any(named: 'idempotencyKey'),
        ),
      ).thenAnswer((i) async {
        sentWallet.add(i.namedArguments[#idempotencyKey] as String?);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return ApiResult.success(data: CustomerAppointment(id: 9));
      });

      await tester.runAsync(
        () => Future.wait([
          cubit.createAppointment(),
          cubit.createAppointment(), // second tap while the first is sent
          Future<void>.delayed(
            const Duration(milliseconds: 5),
            cubit.createAppointment, // third tap, mid-request
          ),
        ]),
      );

      expect(walletKeys(), ['booking-key-1']);
      expect(cubit.state.updateOrCreateAppointmentState.hasSuccess, isTrue);
    });

    // Was 'logout clears the saved attempts': clearing on sign-out made the
    // same customer's retry after signing in again use a NEW key (a
    // possible second booking). Attempts are now kept per customer.
    testWidgets('logout keeps the attempt; the same user signing in again '
        'reconciles it and, the server having none, reuses the same key',
        (tester) async {
      final session = _Session();
      final cubit = newCubit(launchStore(), session: session);
      await prepare(tester, cubit);
      walletAnswers.add(timeout());
      await book(tester, cubit);
      session.logout(); // the app no longer clears the store on sign-out
      await tester.runAsync(cubit.close);
      expect(device.values, contains(BookingAttemptStore.secureKey));

      session.login('7');
      final next = newCubit(launchStore(), session: session);
      await prepare(tester, next);
      statusAnswers.add(_none);
      walletAnswers.add(ApiResult.success(data: CustomerAppointment(id: 9)));
      await book(tester, next);

      expect(statusKeys(), ['booking-key-1']);
      expect(walletKeys(), ['booking-key-1', 'booking-key-1']);
      expect(keysMade, 1);
      expect(next.state.updateOrCreateAppointmentState.hasSuccess, isTrue);
      expect(await storedOn(tester, '7'), isEmpty);
    });

    testWidgets('an attempt older than 24 h is not reused and is dropped',
        (tester) async {
      final before = newCubit(launchStore());
      await prepare(tester, before);
      walletAnswers.add(timeout());
      await book(tester, before);

      now = now.add(BookingAttemptStore.maxAge);
      final after = newCubit(launchStore());
      await prepare(tester, after);
      walletAnswers.add(timeout());
      await book(tester, after);

      expect(walletKeys(), ['booking-key-1', 'booking-key-2']);
      expect(
        (await storedOn(tester, '7')).map((a) => a.idempotencyKey),
        ['booking-key-2'],
      );
    });

    testWidgets('within 24 h the saved key is still reused', (tester) async {
      final before = newCubit(launchStore());
      await prepare(tester, before);
      walletAnswers.add(timeout());
      await book(tester, before);

      now = now.add(const Duration(hours: 23));
      final after = newCubit(launchStore());
      await prepare(tester, after);
      walletAnswers.add(ApiResult.success(data: CustomerAppointment(id: 9)));
      await book(tester, after);

      expect(walletKeys(), ['booking-key-1', 'booking-key-1']);
    });

    testWidgets(
        "another user never sees or uses the previous user's attempt, which "
        'survives for them', (tester) async {
      final session = _Session();
      final before = newCubit(launchStore(), session: session);
      await prepare(tester, before);
      walletAnswers.add(timeout());
      await book(tester, before);
      session
        ..logout()
        ..login('8');

      final other = newCubit(launchStore(), session: session);
      await prepare(tester, other);
      walletAnswers.add(timeout());
      await book(tester, other);

      // A new key for user 8; user 7's key never queried nor sent by 8.
      expect(walletKeys(), ['booking-key-1', 'booking-key-2']);
      expect(statusKeys(), isEmpty);
      expect(
        (await storedOn(tester, '8')).map((a) => a.idempotencyKey),
        ['booking-key-2'],
      );
      // User 7's attempt is untouched, under their own id only.
      expect(
        (await storedOn(tester, '7')).map((a) => a.idempotencyKey),
        ['booking-key-1'],
      );
      // Same details, two accounts: unrelated fingerprints.
      expect(
        (await storedOn(tester, '7')).single.fingerprint,
        isNot((await storedOn(tester, '8')).single.fingerprint),
      );
    });

    testWidgets('storage failure: booking still works, key kept in memory',
        (tester) async {
      final broken = _BrokenSecureStore();
      final cubit = newCubit(launchStore(secure: broken));
      await prepare(tester, cubit);
      walletAnswers.addAll([
        timeout(),
        ApiResult.success(data: CustomerAppointment(id: 9)),
      ]);

      await book(tester, cubit);
      await book(tester, cubit);

      expect(broken.calls, greaterThan(0));
      expect(walletKeys(), ['booking-key-1', 'booking-key-1']);
      expect(cubit.state.updateOrCreateAppointmentState.hasSuccess, isTrue);
    });

    testWidgets('a write failure keeps the attempt in memory', (tester) async {
      device.failWrites = true;
      final store = launchStore();
      final first = newCubit(store);
      await prepare(tester, first);
      walletAnswers.add(timeout());
      await book(tester, first);
      await tester.runAsync(first.close);

      // Same app session (store kept), new booking screen: same key.
      final second = newCubit(store);
      await prepare(tester, second);
      walletAnswers.add(timeout());
      await book(tester, second);

      expect(walletKeys(), ['booking-key-1', 'booking-key-1']);
    });

    testWidgets('signed out: nothing is saved', (tester) async {
      final cubit = newCubit(launchStore(), userId: null);
      await prepare(tester, cubit);
      walletAnswers.add(timeout());
      await book(tester, cubit);

      expect(device.values, isEmpty);
    });

    testWidgets(
        'card: after a restart the replay resumes the original checkout',
        (tester) async {
      final before = newCubit(launchStore());
      await prepare(tester, before, method: 'card');
      cardAnswers.add(
        const ApiResult.failure(error: RemoteException.timeoutError()),
      );
      await book(tester, before);
      await tester.runAsync(before.close);

      final after = newCubit(launchStore());
      await prepare(tester, after, method: 'card');
      cardAnswers.add(const ApiResult.success(data: _checkout)); // the replay
      await book(tester, after);

      expect(cardKeys(), ['booking-key-1', 'booking-key-1']);
      expect(after.state.cardPaymentPhase, CardPaymentPhase.checkoutOpen);
      expect(after.state.activeCardCheckout?.checkoutId, 'chk-original');
      expect(await storedOn(tester, '7'), isEmpty);
      // The checkout is open: another tap starts nothing.
      await book(tester, after);
      expect(cardKeys(), hasLength(2));
    });

    testWidgets('opening the booking screen with an unresolved attempt '
        "refreshes the customer's appointments", (tester) async {
      final before = newCubit(launchStore());
      await prepare(tester, before);
      walletAnswers.add(timeout());
      await book(tester, before);

      final bus = AppRefreshBus();
      addTearDown(bus.dispose);
      final topics = <RefreshTopic>[];
      final sub = bus.stream.listen(topics.add);
      addTearDown(sub.cancel);
      final after = newCubit(launchStore(), bus: bus);
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.runAsync(() async {
        after.initialize(context, portfolioId: '3');
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });

      expect(topics, contains(const RefreshTopic.appointments()));
    });
  });

  group('reconciliation with the server', () {
    void walletAnswersFrom(Future<ApiResult<CustomerAppointment>> answer) {
      when(
        () => repo.createAppointment(
          portfolioId: any(named: 'portfolioId'),
          date: any(named: 'date'),
          time: any(named: 'time'),
          note: any(named: 'note'),
          address: any(named: 'address'),
          idempotencyKey: any(named: 'idempotencyKey'),
        ),
      ).thenAnswer((i) {
        sentWallet.add(i.namedArguments[#idempotencyKey] as String?);
        return answer;
      });
    }

    testWidgets(
        'logout while the request is in flight: the late answer settles '
        'nothing; signing in again reconciles (booked: no new request)',
        (tester) async {
      final session = _Session();
      final cubit = newCubit(launchStore(), session: session);
      await prepare(tester, cubit);
      await tester.runAsync(() async {
        // Made in the real zone: its completion must not wait for fake time.
        final answer = Completer<ApiResult<CustomerAppointment>>();
        walletAnswersFrom(answer.future);
        final sending = cubit.createAppointment();
        await Future<void>.delayed(const Duration(milliseconds: 10));
        session.logout();
        answer.complete(ApiResult.success(data: CustomerAppointment(id: 9)));
        await sending;
      });

      expect(cubit.state.updateOrCreateAppointmentState.hasSuccess, isFalse);
      expect(
        (await storedOn(tester, '7')).map((a) => a.idempotencyKey),
        ['booking-key-1'],
      );

      session.login('7');
      final next = newCubit(launchStore(), session: session);
      await prepare(tester, next);
      statusAnswers.add(_booked());
      await book(tester, next);

      expect(walletKeys(), ['booking-key-1'], reason: 'no second POST');
      expect(statusKeys(), ['booking-key-1']);
      expect(next.state.updateOrCreateAppointmentState.hasSuccess, isTrue);
      expect(next.state.fetchAppointmentState.data?.id, 9);
      expect(await storedOn(tester, '7'), isEmpty);
    });

    testWidgets(
        'an answer arriving after logout and a new sign-in (same user, new '
        'session) does not settle the attempt either', (tester) async {
      final session = _Session();
      final cubit = newCubit(launchStore(), session: session);
      await prepare(tester, cubit);
      await tester.runAsync(() async {
        // Made in the real zone: its completion must not wait for fake time.
        final answer = Completer<ApiResult<CustomerAppointment>>();
        walletAnswersFrom(answer.future);
        final sending = cubit.createAppointment();
        await Future<void>.delayed(const Duration(milliseconds: 10));
        session
          ..logout()
          ..login('7');
        answer.complete(ApiResult.failure(error: _refusal(400)));
        await sending;
      });

      expect(
        (await storedOn(tester, '7')).map((a) => a.idempotencyKey),
        ['booking-key-1'],
      );
    });

    testWidgets(
        'server made the booking, the answer was lost: after a restart the '
        'same details reconcile to it and nothing is sent', (tester) async {
      final before = newCubit(launchStore());
      await prepare(tester, before);
      walletAnswers.add(timeout());
      await book(tester, before);
      await tester.runAsync(before.close);

      final after = newCubit(launchStore());
      await prepare(tester, after);
      statusAnswers.add(_booked());
      await book(tester, after);

      expect(walletKeys(), ['booking-key-1']);
      expect(after.state.updateOrCreateAppointmentState.hasSuccess, isTrue);
      expect(after.state.fetchAppointmentState.data?.amount, 300);
      expect(await storedOn(tester, '7'), isEmpty);
    });

    testWidgets(
        'reconciliation without an answer sends nothing (never a new key) '
        'and keeps the attempt; the next try reconciles again',
        (tester) async {
      final before = newCubit(launchStore());
      await prepare(tester, before);
      walletAnswers.add(timeout());
      await book(tester, before);

      final after = newCubit(launchStore());
      await prepare(tester, after);
      statusAnswers.add(
        const ApiResult.failure(error: RemoteException.noInternetError()),
      );
      await book(tester, after);

      expect(walletKeys(), ['booking-key-1']);
      expect(after.state.updateOrCreateAppointmentState.hasError, isTrue);
      expect(keysMade, 1);
      expect(
        (await storedOn(tester, '7')).map((a) => a.idempotencyKey),
        ['booking-key-1'],
      );

      // A 5xx from the reconciliation is no answer either.
      statusAnswers.add(ApiResult.failure(error: RemoteException.httpError(503)));
      await book(tester, after);
      expect(walletKeys(), ['booking-key-1']);

      // Back online: none -> the SAME key is sent.
      walletAnswers.add(ApiResult.success(data: CustomerAppointment(id: 9)));
      await book(tester, after);
      expect(walletKeys(), ['booking-key-1', 'booking-key-1']);
      expect(after.state.updateOrCreateAppointmentState.hasSuccess, isTrue);
    });

    testWidgets('in_progress: asks again (bounded), sends nothing, keeps it',
        (tester) async {
      final before = newCubit(launchStore());
      await prepare(tester, before);
      walletAnswers.add(timeout());
      await book(tester, before);

      final after = newCubit(launchStore());
      await prepare(tester, after);
      statusAnswers.addAll(List.filled(
        UpdateCreateAppointmentCubit.bookingInProgressRetries + 1,
        _inProgress,
      ));
      await book(tester, after);

      expect(walletKeys(), ['booking-key-1']);
      expect(
        statusKeys(),
        List.filled(
          UpdateCreateAppointmentCubit.bookingInProgressRetries + 1,
          'booking-key-1',
        ),
      );
      expect(
        BookingAttempt.codeOf(after.state.updateOrCreateAppointmentState.error),
        BookingAttempt.inProgressCode,
      );
      expect(await storedOn(tester, '7'), hasLength(1));

      // ... then booked: success, still nothing sent.
      statusAnswers.addAll([_inProgress, _booked()]);
      await book(tester, after);
      expect(walletKeys(), ['booking-key-1']);
      expect(after.state.updateOrCreateAppointmentState.hasSuccess, isTrue);
    });

    testWidgets(
        'a non-retryable refusal after reconciling ends the attempt; the next '
        'booking gets a new key', (tester) async {
      final cubit = newCubit(launchStore());
      await prepare(tester, cubit);
      walletAnswers.addAll([
        timeout(),
        ApiResult.failure(error: _refusal(400)), // e.g. balance
        timeout(),
      ]);

      await book(tester, cubit); // timeout
      await book(tester, cubit); // reconciled none -> same key -> 400
      await book(tester, cubit); // a new attempt

      expect(walletKeys(), ['booking-key-1', 'booking-key-1', 'booking-key-2']);
      expect(statusKeys(), ['booking-key-1']);
    });

    testWidgets('a genuinely new booking after a success gets a new key',
        (tester) async {
      final cubit = newCubit(launchStore());
      await prepare(tester, cubit);
      walletAnswers.addAll([
        ApiResult.success(data: CustomerAppointment(id: 9)),
        ApiResult.success(data: CustomerAppointment(id: 10)),
      ]);

      await book(tester, cubit);
      await tester.runAsync(cubit.close);
      final again = newCubit(launchStore());
      await prepare(tester, again);
      await book(tester, again);

      expect(walletKeys(), ['booking-key-1', 'booking-key-2']);
      expect(statusKeys(), isEmpty);
    });

    testWidgets('an older backend without the endpoint (404): same key sent',
        (tester) async {
      final before = newCubit(launchStore());
      await prepare(tester, before);
      walletAnswers.add(timeout());
      await book(tester, before);

      final after = newCubit(launchStore());
      await prepare(tester, after);
      statusAnswers.add(ApiResult.failure(error: RemoteException.httpError(404)));
      walletAnswers.add(ApiResult.success(data: CustomerAppointment(id: 9)));
      await book(tester, after);

      expect(walletKeys(), ['booking-key-1', 'booking-key-1']);
      expect(keysMade, 1);
    });

    testWidgets(
        'card: booked and paid -> success without a request; booked but '
        'unpaid -> the same key replays its checkout', (tester) async {
      final before = newCubit(launchStore());
      await prepare(tester, before, method: 'card');
      cardAnswers.addAll([
        const ApiResult.failure(error: RemoteException.timeoutError()),
      ]);
      await book(tester, before);
      await tester.runAsync(before.close);

      final unpaid = newCubit(launchStore());
      await prepare(tester, unpaid, method: 'card');
      statusAnswers.add(
        _booked(method: 'card', pending: true, status: 'processing'),
      );
      cardAnswers.add(const ApiResult.success(data: _checkout)); // replay
      await book(tester, unpaid);
      expect(cardKeys(), ['booking-key-1', 'booking-key-1']);
      expect(unpaid.state.activeCardCheckout?.checkoutId, 'chk-original');
      expect(await storedOn(tester, '7'), isEmpty);
    });

    testWidgets('card: a booking the server shows paid opens no checkout',
        (tester) async {
      final before = newCubit(launchStore());
      await prepare(tester, before, method: 'card');
      cardAnswers.add(
        const ApiResult.failure(error: RemoteException.timeoutError()),
      );
      await book(tester, before);
      await tester.runAsync(before.close);

      final after = newCubit(launchStore());
      await prepare(tester, after, method: 'card');
      statusAnswers.add(_booked(method: 'card'));
      await book(tester, after);

      expect(cardKeys(), ['booking-key-1']);
      expect(after.state.cardPaymentPhase, CardPaymentPhase.successful);
      expect(after.state.activeCardCheckout, isNull);
      expect(await storedOn(tester, '7'), isEmpty);
    });

    testWidgets(
        'start-up / sign-in reconciler: booked resolved, unpaid card and '
        'none kept, other users untouched', (tester) async {
      final session = _Session();
      final cubit = newCubit(launchStore(), session: session);
      await prepare(tester, cubit);
      walletAnswers.add(timeout());
      await book(tester, cubit); // key-1, 10:00
      cubit.onSelectTime(const TimeOfDay(hour: 11, minute: 0));
      walletAnswers.add(timeout());
      await book(tester, cubit); // key-2, 11:00
      cubit.onSelectTime(const TimeOfDay(hour: 12, minute: 0));
      walletAnswers.add(timeout());
      await book(tester, cubit); // key-3, 12:00
      session
        ..logout()
        ..login('8');
      final other = newCubit(launchStore(), session: session);
      await prepare(tester, other);
      walletAnswers.add(timeout());
      await book(tester, other); // key-4, user 8

      // App restart, user 7 signs in.
      statusAnswers.addAll([
        _booked(),
        _booked(method: 'card', pending: true, status: 'processing'),
        _none,
      ]);
      // Store made in the real zone (as at launch), not in fake time.
      final summary = await tester.runAsync(
        () => BookingAttemptReconciler(repo, store: launchStore())
            .reconcile('7'),
      );

      expect(summary!.unresolved, 3);
      expect(summary.booked, 1);
      expect(statusKeys(), ['booking-key-1', 'booking-key-2', 'booking-key-3']);
      expect(
        (await storedOn(tester, '7')).map((a) => a.idempotencyKey),
        ['booking-key-2', 'booking-key-3'],
      );
      expect(
        (await storedOn(tester, '8')).map((a) => a.idempotencyKey),
        ['booking-key-4'],
      );
      // Nothing was sent by the reconciliation: only the four bookings.
      expect(walletKeys(), [
        'booking-key-1',
        'booking-key-2',
        'booking-key-3',
        'booking-key-4',
      ]);
    });

    testWidgets(
        'reconciler: every check completes and a later check asks the '
        'server again (no self-awaiting future)', (tester) async {
      final cubit = newCubit(launchStore());
      await prepare(tester, cubit);
      walletAnswers.add(timeout());
      await book(tester, cubit);
      queried.clear();

      final reconciler = BookingAttemptReconciler(repo, store: launchStore());
      // Bounded: a self-awaiting future would hang here forever.
      final first = await tester.runAsync(
        () => reconciler.reconcile('7').timeout(const Duration(seconds: 5)),
      );
      final second = await tester.runAsync(
        () => reconciler.reconcile('7').timeout(const Duration(seconds: 5)),
      );

      expect(first!.unresolved, 1);
      expect(second!.unresolved, 1);
      // `none` keeps the attempt, so the second check is a real new query.
      expect(queried, hasLength(2));
    });

    testWidgets('reconciler: signed out meanwhile -> nothing resolved',
        (tester) async {
      final cubit = newCubit(launchStore());
      await prepare(tester, cubit);
      walletAnswers.add(timeout());
      await book(tester, cubit);

      var signedIn = true;
      when(() => repo.bookingAttemptStatus(any())).thenAnswer((_) async {
        signedIn = false; // sign-out while the check is in flight
        return _booked();
      });
      final summary = await tester.runAsync(
        () => BookingAttemptReconciler(repo, store: launchStore())
            .reconcile('7', stillCurrent: () => signedIn),
      );

      expect(summary!.booked, 0);
      expect(await storedOn(tester, '7'), hasLength(1));
    });

    testWidgets("another user's attempts expire after 24 h too",
        (tester) async {
      final session = _Session();
      final cubit = newCubit(launchStore(), session: session);
      await prepare(tester, cubit);
      walletAnswers.add(timeout());
      await book(tester, cubit);

      now = now.add(BookingAttemptStore.maxAge);
      session
        ..logout()
        ..login('8');
      final other = newCubit(launchStore(), session: session);
      await prepare(tester, other);
      walletAnswers.add(timeout());
      await book(tester, other);

      final raw = jsonDecode(device.values[BookingAttemptStore.secureKey]!)
          as Map<String, dynamic>;
      expect((raw['users'] as Map).keys, ['8']);
    });
  });

  group('BookingAttemptStore', () {
    const request = BookingRequest(
      portfolioId: '3',
      date: '2026-12-20',
      time: '10:00 AM',
      paymentMethod: 'wallet',
      address: '1 Main Road',
      note: 'Bring towels',
    );

    test('the fingerprint covers every booking detail', () {
      final base = BookingAttemptStore.fingerprintOf('7', request);
      expect(BookingAttemptStore.fingerprintOf('7', request), base);
      for (final changed in const [
        BookingRequest(
          portfolioId: '4',
          date: '2026-12-20',
          time: '10:00 AM',
          paymentMethod: 'wallet',
          address: '1 Main Road',
          note: 'Bring towels',
        ),
        BookingRequest(
          portfolioId: '3',
          date: '2026-12-21',
          time: '10:00 AM',
          paymentMethod: 'wallet',
          address: '1 Main Road',
          note: 'Bring towels',
        ),
        BookingRequest(
          portfolioId: '3',
          date: '2026-12-20',
          time: '11:00 AM',
          paymentMethod: 'wallet',
          address: '1 Main Road',
          note: 'Bring towels',
        ),
        BookingRequest(
          portfolioId: '3',
          date: '2026-12-20',
          time: '10:00 AM',
          paymentMethod: 'card',
          address: '1 Main Road',
          note: 'Bring towels',
        ),
        BookingRequest(
          portfolioId: '3',
          date: '2026-12-20',
          time: '10:00 AM',
          paymentMethod: 'wallet',
          address: '2 Main Road',
          note: 'Bring towels',
        ),
        BookingRequest(
          portfolioId: '3',
          date: '2026-12-20',
          time: '10:00 AM',
          paymentMethod: 'wallet',
          address: '1 Main Road',
        ),
      ]) {
        expect(BookingAttemptStore.fingerprintOf('7', changed), isNot(base));
      }
    });

    test('corrupt or foreign entries are ignored, never thrown', () async {
      final secure = InMemorySecureValueStore(
        {BookingAttemptStore.secureKey: '{not json'},
      );
      final store = BookingAttemptStore(secure: secure);
      expect(await store.keyFor('7', request), isNull);
      expect(await store.hasUnresolved('7'), isFalse);
    });

    test('the fingerprint includes the customer id', () {
      expect(
        BookingAttemptStore.fingerprintOf('7', request),
        isNot(BookingAttemptStore.fingerprintOf('8', request)),
      );
    });

    test('a v1 entry (one owner, fingerprint without id) is migrated and '
        'still matched for its owner only', () async {
      final secure = InMemorySecureValueStore({
        BookingAttemptStore.secureKey: jsonEncode({
          'v': 1,
          'owner_id': '7',
          'attempts': [
            {
              'key': 'legacy-key-1',
              'portfolio_id': '3',
              'fingerprint': BookingAttemptStore.legacyFingerprintOf(request),
              'created_at': DateTime.now().toUtc().toIso8601String(),
            },
          ],
        }),
      });
      final store = BookingAttemptStore(secure: secure);
      expect(await store.keyFor('8', request), isNull);
      expect(await store.keyFor('7', request), 'legacy-key-1');
      // Rewritten as v2 on the next write, still matched.
      await store.remember(
        '7',
        const BookingAttempt(
          idempotencyKey: 'booking-key-x',
          request: BookingRequest(
            portfolioId: '4',
            date: '2026-12-20',
            time: '9:00 AM',
            paymentMethod: 'wallet',
          ),
        ),
      );
      expect(secure.values[BookingAttemptStore.secureKey], contains('"v":2'));
      final reread = BookingAttemptStore(secure: secure);
      expect(await reread.keyFor('7', request), 'legacy-key-1');
    });

    test('keeps at most maxUsers customers', () async {
      final store = BookingAttemptStore(secure: InMemorySecureValueStore());
      for (var i = 0; i < BookingAttemptStore.maxUsers + 2; i++) {
        await store.remember(
          'user-$i',
          BookingAttempt(idempotencyKey: 'booking-key-$i', request: request),
        );
      }
      expect(store.ownersInMemory, hasLength(BookingAttemptStore.maxUsers));
      expect(store.ownersInMemory, contains('user-${BookingAttemptStore.maxUsers + 1}'));
    });

    test('keeps at most maxAttempts, oldest dropped', () async {
      final store = BookingAttemptStore(secure: InMemorySecureValueStore());
      for (var i = 0; i < BookingAttemptStore.maxAttempts + 2; i++) {
        await store.remember(
          '7',
          BookingAttempt(
            idempotencyKey: 'booking-key-$i',
            request: BookingRequest(
              portfolioId: '3',
              date: '2026-12-20',
              time: '$i:00 AM',
              paymentMethod: 'wallet',
            ),
          ),
        );
      }
      final keys = store.attemptsInMemoryOf('7').map((a) => a.idempotencyKey);
      expect(keys.length, BookingAttemptStore.maxAttempts);
      expect(keys.first, 'booking-key-2');
    });
  });
}
