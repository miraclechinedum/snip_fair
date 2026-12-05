import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:flutter/material.dart';
import 'package:equatable/equatable.dart';
import 'package:injectable/injectable.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/location_service.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/core/utils/base/process_state.dart';
import 'package:snip_fair/core/utils/peach_payment_log.dart';
import 'package:snip_fair/core/services/peach_deposit_reconciler.dart';
import 'package:snip_fair/core/domain/entities/tip/tip_response.dart';
import 'package:snip_fair/core/utils/idempotency_key.dart';
import 'package:snip_fair/features/appointments/lifecycle/cubit/appointment_lifecycle_cubit.dart'
    show formatRescheduleDate, formatRescheduleTime;
import 'package:snip_fair/features/appointments/update_create_appointment/data/booking_attempt.dart';
import 'package:snip_fair/features/appointments/update_create_appointment/data/booking_attempt_store.dart';
import 'package:snip_fair/features/appointments/update_create_appointment/data/card_tip_attempt_store.dart';
import 'package:snip_fair/features/appointments/update_create_appointment/data/card_tip_recovery.dart';
import 'package:snip_fair/core/data/models/server_error.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/utils/app_extensions.dart';
import 'package:snip_fair/core/domain/entities/geo_place.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/domain/entities/checkout_payment/checkout_payment_data.dart';
import 'package:snip_fair/core/domain/entities/checkout_payment/payment_reconciliation.dart';
import 'package:snip_fair/core/domain/entities/seller_details/seller_details.dart';
import 'package:snip_fair/core/domain/entities/seller_portfolio_list/seller_portfolio.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/customer_appointment.dart';

part 'update_create_appointment_state.dart';

@Injectable()
class UpdateCreateAppointmentCubit extends Cubit<UpdateCreateAppointmentState> {
  UpdateCreateAppointmentCubit(
    this._appointmentRepository, {
    CardTipRecovery? tipRecovery,
    @ignoreParam Future<LocationRefreshResult> Function()? refreshLocation,
    AppRefreshBus? refreshBus,
    @ignoreParam IdempotencyKeyGenerator? newIdempotencyKey,
    @ignoreParam BookingAttemptStore? bookingAttempts,
    @ignoreParam String? Function()? currentUserId,
    @ignoreParam Object? Function()? currentSession,
  })  : _refreshLocation = refreshLocation ?? _refreshDeviceLocation,
        _newIdempotencyKey = newIdempotencyKey ?? generateUuidV4,
        _bookingAttempts = bookingAttempts ?? BookingAttemptStore.shared,
        _currentUserId =
            currentUserId ?? (() => registeredSessionStatus?.userId),
        _currentSession =
            currentSession ?? (() => registeredSessionStatus?.sessionEpoch),
        _bus = refreshBus ?? registeredRefreshBus,
        _tipRecovery = tipRecovery ??
            CardTipRecovery(
              _appointmentRepository,
              store: MemoryCardTipAttemptStore(),
            ),
        super(UpdateCreateAppointmentState.initial()) {
    _tipEvents = _tipRecovery.events.listen(_onTipRecoveryEvent);
    // Route-scoped: while a booking is open, a push about it (status,
    // safety, dispute) refreshes its status in place.
    _refreshSub = _bus?.stream.listen((topic) {
      final id = state.fetchAppointmentState.data?.id?.toString();
      if (!isClosed && topic.concernsAppointment(id)) {
        _statusRefresh.request();
      }
    });
    _statusRefresh = CoalescedRefresh(() async {
      final id = state.fetchAppointmentState.data?.id?.toString();
      if (isClosed || id == null) return;
      await refreshAppointmentStatus(id);
    });
  }

  final AppointmentRepository _appointmentRepository;
  final AppRefreshBus? _bus;
  final IdempotencyKeyGenerator _newIdempotencyKey;

  /// The booking the customer confirmed and its `Idempotency-Key`: reused
  /// for resends of the same details, replaced when they change, dropped
  /// after a definitive answer. See [BookingAttempt].
  BookingAttempt? _bookingAttempt;

  /// The signed-in customer's unresolved bookings, kept across app
  /// restarts (secure storage), so a resend after a restart reuses the
  /// key. Skipped when no user is signed in.
  final BookingAttemptStore _bookingAttempts;
  final String? Function() _currentUserId;

  /// The sign-in session (changes on sign-out / sign-in / switch): an
  /// answer that arrives under another session never settles an attempt.
  final Object? Function() _currentSession;

  /// The current booking attempt's key (tests).
  @visibleForTesting
  String? get bookingIdempotencyKey => _bookingAttempt?.idempotencyKey;
  StreamSubscription<RefreshTopic>? _refreshSub;
  late final CoalescedRefresh _statusRefresh;

  /// Sends the customer's current position, so the stylist's distance is
  /// measured from where they are now.
  final Future<LocationRefreshResult> Function() _refreshLocation;

  static Future<LocationRefreshResult> _refreshDeviceLocation() =>
      getIt.isRegistered<LocationService>()
          ? getIt<LocationService>().refreshLocation()
          : Future.value(LocationRefreshResult.unavailable);

  /// The app-wide record of unresolved card tips (persisted, shared with
  /// start-up recovery). Provided by DI; a private one only in tests.
  final CardTipRecovery _tipRecovery;
  late final StreamSubscription<CardTipCheck> _tipEvents;

  /// Identifies this cubit's own checks among [CardTipRecovery.events].
  final Object _tipSource = Object();

  @override
  Future<void> close() async {
    await _tipEvents.cancel();
    await _refreshSub?.cancel();
    _statusRefresh.dispose();
    return super.close();
  }

  late BuildContext context;

  void initialize(
    BuildContext context, {
    String? portfolioId,
    String? appointmentId,
  }) {
    this.context = context;
    if (portfolioId != null) {
      fetchPortfolioById(portfolioId);
      unawaited(_refreshDistance());
      unawaited(_refreshIfBookingUnresolved(portfolioId));
    } else if (appointmentId != null) {
      fetchAppointmentById(appointmentId);
    }
  }

  /// A booking of [portfolioId] sent before (maybe before an app restart)
  /// whose answer never arrived may exist: the customer's appointments are
  /// refreshed so it shows. Booking the same details again reuses its key
  /// (see [_bookingAttemptFor]), so the server replays it.
  Future<void> _refreshIfBookingUnresolved(String portfolioId) async {
    final owner = _currentUserId();
    if (owner == null) return;
    final unresolved = await _bookingAttempts.hasUnresolved(
      owner,
      portfolioId: portfolioId,
    );
    if (unresolved && !isClosed) {
      _bus?.publish(const RefreshTopic.appointments());
    }
  }

  Future<void> fetchPortfolioById(
    String portfolioId, {
    bool silent = false,
  }) async {
    if (!silent) {
      emit(state.copyWith(fetchPortfolioState: const ProcessState.loading()));
    }
    final response = await _appointmentRepository.customerFetchPortfolioById(
      id: portfolioId,
    );
    if (isClosed) return;
    response.when(
      success: (data) {
        emit(state.copyWith(fetchPortfolioState: ProcessState.success(data)));
        _fetchStylistDetailsById(data.userId.toString());
      },
      failure: (error) {
        if (!silent) {
          emit(state.copyWith(fetchPortfolioState: ProcessState.error(error)));
        }
      },
    );
  }

  /// Re-reads the open booking without touching what the customer is
  /// editing (date, time, notes): only the appointment itself is replaced.
  /// A failure keeps what is on screen.
  Future<void> refreshAppointmentStatus(String appointmentId) async {
    final response =
        await _appointmentRepository.getCustomerAppointmentById(appointmentId);
    if (isClosed) return;
    response.when(
      success: (data) {
        if (state.fetchAppointmentState.data?.id?.toString() != appointmentId) {
          return;
        }
        emit(state.copyWith(fetchAppointmentState: ProcessState.success(data)));
      },
      failure: (_) {},
    );
  }

  Future<void> fetchAppointmentById(
    String appointmentId, {
    bool silent = false,
  }) async {
    if (!silent) {
      emit(
        state.copyWith(
          fetchAppointmentState: const ProcessState.loading(),
        ),
      );
    }
    final response =
        await _appointmentRepository.getCustomerAppointmentById(appointmentId);
    if (isClosed) return;
    response.when(
      success: (data) {
        emit(
          state.copyWith(
            fetchAppointmentState: ProcessState.success(data),
          ),
        );
        _applyBookedDateTime(data);
        onNotesChanged(data.extra?.toString() ?? '');
        fetchPortfolioById(
          data.portfolioId.toString(),
        );
        _resumeTipAttempt(appointmentId);
      },
      failure: (error) {
        if (!silent) {
          emit(
            state.copyWith(
              fetchAppointmentState: ProcessState.error(error),
            ),
          );
        }
      },
    );
  }

  /// Before booking: refresh the customer's location (bounded, never
  /// prompting, never blocking the booking) and, when a new position was
  /// sent, the stylist's distance from it.
  Future<void> _refreshDistance() async {
    LocationRefreshResult result;
    try {
      result = await _refreshLocation();
    } catch (_) {
      return;
    }
    if (isClosed || result != LocationRefreshResult.sent) return;
    final stylistId = state.fetchPortfolioState.data?.userId;
    if (stylistId == null || !state.fetchSellerDetailsState.hasSuccess) {
      // The stylist is still loading and will be measured from the new
      // position.
      return;
    }
    await _fetchStylistDetailsById(stylistId.toString(), silent: true);
  }

  Future<void> _fetchStylistDetailsById(
    String stylistId, {
    bool silent = false,
  }) async {
    if (!silent) {
      emit(
        state.copyWith(
          fetchSellerDetailsState: const ProcessState.loading(),
        ),
      );
    }
    final response =
        await _appointmentRepository.customerFetchStylistById(stylistId);
    if (isClosed) return;
    response.when(
      success: (data) {
        emit(
          state.copyWith(
            fetchSellerDetailsState: ProcessState.success(data),
          ),
        );
      },
      failure: (error) {
        if (!silent) {
          emit(
            state.copyWith(
              fetchSellerDetailsState: ProcessState.error(error),
            ),
          );
        }
      },
    );
  }

  /// Shows the booking's own date/time (after loading it, or when a
  /// reschedule is abandoned).
  void _applyBookedDateTime(CustomerAppointment data) {
    if (data.createdAt != null) {
      emit(state.copyWith(selectedDate: data.appointmentDateTime));
    }
    final time = parseAppointmentTime(data.appointmentTime);
    if (time != null) emit(state.copyWith(selectedTime: time));
  }

  void onSelectDate(DateTime date) {
    if (state.fetchAppointmentState.hasSuccess && !state.isRescheduling) {
      return;
    }
    // A different day has different slots: pick the time again.
    emit(
      state.isRescheduling
          ? state.copyWith(
              clearDateTime: true,
              selectedDate: date,
            )
          : state.copyWith(selectedDate: date),
    );
  }

  void onSelectTime(TimeOfDay time) {
    if (state.fetchAppointmentState.hasSuccess && !state.isRescheduling) {
      return;
    }

    emit(state.copyWith(selectedTime: time));
  }

  /// Lifecycle `reschedule`: the customer picks a new date and time with the
  /// booking pickers.
  void startReschedule() {
    if (!state.fetchAppointmentState.hasSuccess || state.isRescheduling) {
      return;
    }
    emit(state.copyWith(isRescheduling: true, clearDateTime: true));
  }

  /// Leaves reschedule mode, showing the booking's date/time again.
  void endReschedule() {
    if (!state.isRescheduling) return;
    emit(state.copyWith(isRescheduling: false));
    final booking = state.fetchAppointmentState.data;
    if (booking != null) _applyBookedDateTime(booking);
  }

  void onAddressChanged(String address) {
    emit(state.copyWith(address: address));
  }

  /// The address field's selection: a picked suggestion keeps its
  /// coordinates; an address typed by hand has none (null coordinates); a
  /// cleared field clears the address.
  void onPlaceSelected(GeoPlace? place) {
    if (place == null) {
      emit(state.copyWith(clearAddress: true));
      return;
    }
    emit(
      state.copyWith(
        address: place.address,
        addressPlace: place.hasValidCoordinates ? place : null,
      ),
    );
  }

  void onNotesChanged(String notes) {
    emit(state.copyWith(notes: notes));
  }

  void setPaymentMethod(String method) {
    if (method != 'wallet' && method != 'card') return;
    emit(state.copyWith(paymentMethod: method));
  }

  Future<void> createAppointment() async {
    if (state.paymentMethod == 'card') {
      return initializeCardPayment();
    }
    // One booking per tap: a second tap while the first is in flight would
    // create (and pay for) a duplicate appointment.
    if (state.updateOrCreateAppointmentState.isLoading) return;
    emit(
      state.copyWith(
        updateOrCreateAppointmentState: const ProcessState.loading(),
      ),
    );
    // A replay of the same key and details answers 201 with the original
    // appointment (header `Idempotent-Replayed: true`): handled as success.
    final outcome = await _sendBooking(
      'wallet',
      (attempt) => _appointmentRepository.createAppointment(
        portfolioId: attempt.request.portfolioId,
        date: attempt.request.date,
        time: attempt.request.time,
        note: attempt.request.note,
        address: attempt.request.address,
        idempotencyKey: attempt.idempotencyKey,
      ),
    );
    if (isClosed) return;
    final booked = outcome.booked;
    if (booked != null) {
      // The server already made this booking (its answer was lost): shown
      // as made, nothing sent again.
      final appointment = await _fullAppointment(booked.appointment!);
      if (isClosed) return;
      emit(
        state.copyWith(
          updateOrCreateAppointmentState: const ProcessState.success(true),
          fetchAppointmentState: ProcessState.success(appointment),
        ),
      );
      _bus?.publishAll(const [
        RefreshTopic.appointments(),
        RefreshTopic.wallet(),
      ]);
      return;
    }
    outcome.result!.when(
      success: (data) {
        emit(
          state.copyWith(
            updateOrCreateAppointmentState: const ProcessState.success(true),
            fetchAppointmentState: ProcessState.success(data),
          ),
        );
        // A wallet booking moved money into escrow and added a booking.
        _bus?.publishAll(const [
          RefreshTopic.appointments(),
          RefreshTopic.wallet(),
        ]);
      },
      failure: (error) {
        emit(
          state.copyWith(
            updateOrCreateAppointmentState: ProcessState.error(error),
            clearTime: isSlotRefusal(error),
          ),
        );
      },
    );
  }

  /// How long to wait before resending a booking whose first request (same
  /// key) is still being processed (409 `IDEMPOTENCY_REQUEST_IN_PROGRESS`).
  @visibleForTesting
  static Duration bookingInProgressRetryGap = const Duration(milliseconds: 1500);

  /// Resends after `IDEMPOTENCY_REQUEST_IN_PROGRESS`, at most.
  static const bookingInProgressRetries = 3;

  /// Sends the booking on screen with its attempt's key.
  ///
  /// An attempt sent before whose answer was never seen (this screen, an
  /// app restart, or before a sign-out) is first reconciled with the server
  /// ([_reconcileBeforeSend]); only `none` (or an in-flight card checkout
  /// to resume) sends it again — with the SAME key. Then:
  /// - `IDEMPOTENCY_REQUEST_IN_PROGRESS`: waits and resends with the SAME
  ///   key (bounded), so the original request's answer is replayed;
  /// - `IDEMPOTENCY_KEY_INVALID`: resends once with a new key (nothing was
  ///   recorded);
  /// then keeps or ends the attempt (see [_settleBookingAttempt]). An
  /// answer that arrives after the session changed (sign-out, another
  /// sign-in) settles nothing: the attempt stays stored for its customer
  /// and is reconciled on their next sign-in.
  Future<_BookingOutcome<T>> _sendBooking<T>(
    String paymentMethod,
    Future<ApiResult<T>> Function(BookingAttempt attempt) send,
  ) async {
    final owner = _currentUserId();
    final session = _currentSession();
    bool sessionGone() =>
        _currentUserId() != owner || _currentSession() != session;
    final (:attempt, :sentBefore) =
        await _bookingAttemptFor(paymentMethod, owner);
    if (sentBefore && owner != null) {
      final reconciled = await _reconcileBeforeSend(attempt, sessionGone);
      if (reconciled.blocked != null) {
        return _BookingOutcome.result(
          ApiResult<T>.failure(error: reconciled.blocked!),
        );
      }
      final booked = reconciled.booked;
      if (booked != null) {
        if (!(paymentMethod == 'card' && booked.paymentPending)) {
          // Booked (and, for a card, paid): the attempt is over.
          if (identical(_bookingAttempt, attempt)) _bookingAttempt = null;
          await _bookingAttempts.resolve(owner, attempt.idempotencyKey);
          return _BookingOutcome.booked(booked);
        }
        // An unpaid card booking: the same key replays its checkout below.
      }
    }
    var current = attempt;
    var result = await send(current);
    var waits = 0;
    var renewedKey = false;
    while (!isClosed && !sessionGone() && result is Failure<T>) {
      final code = BookingAttempt.codeOf(result.error);
      if (code == BookingAttempt.inProgressCode &&
          waits < bookingInProgressRetries) {
        waits++;
        await Future<void>.delayed(bookingInProgressRetryGap);
        if (isClosed || sessionGone()) break;
        result = await send(current);
      } else if (code == BookingAttempt.keyInvalidCode && !renewedKey) {
        renewedKey = true;
        _bookingAttempt = null;
        if (owner != null) {
          await _bookingAttempts.resolve(owner, current.idempotencyKey);
        }
        current = (await _bookingAttemptFor(paymentMethod, owner)).attempt;
        result = await send(current);
      } else {
        break;
      }
    }
    if (sessionGone()) {
      // Not this session's answer to act on: the attempt stays stored for
      // [owner] (saved before it was sent) and is reconciled when they sign
      // in again.
      if (identical(_bookingAttempt, current)) _bookingAttempt = null;
      return const _BookingOutcome.result(
        ApiResult.failure(error: RemoteException.cancellationError()),
      );
    }
    await _settleBookingAttempt(current, result, owner);
    return _BookingOutcome.result(result);
  }

  /// What the server knows of [attempt] (sent before, answer never seen):
  /// - `booked` → that booking ([_Reconciled.booked]); nothing is sent;
  /// - `in_progress` → asks again after [bookingInProgressRetryGap]
  ///   (bounded), then stops with the attempt kept;
  /// - `none` → the server holds no live booking for the key: the SAME key
  ///   is sent (it books, once);
  /// - no answer / any other failure → nothing is sent and the attempt is
  ///   kept, so a later try reconciles again (never a new key). Only an
  ///   older backend without the endpoint (404/405, no code) lets the same
  ///   key be sent: the server's idempotency still replays it.
  Future<_Reconciled> _reconcileBeforeSend(
    BookingAttempt attempt,
    bool Function() sessionGone,
  ) async {
    for (var asked = 0;; asked++) {
      final status = await _appointmentRepository
          .bookingAttemptStatus(attempt.idempotencyKey);
      if (isClosed || sessionGone()) {
        return const _Reconciled.blocked(RemoteException.cancellationError());
      }
      final next = status.when<_Reconciled?>(
        success: (s) => switch (s.state) {
          BookingAttemptState.none => const _Reconciled.send(),
          BookingAttemptState.booked => _Reconciled.booked(s),
          BookingAttemptState.inProgress => null,
        },
        failure: (error) => BookingAttemptStatus.endpointMissing(error)
            ? const _Reconciled.send()
            : _Reconciled.blocked(error),
      );
      if (next != null) return next;
      if (asked >= bookingInProgressRetries) {
        return const _Reconciled.blocked(_stillInProgress);
      }
      await Future<void>.delayed(bookingInProgressRetryGap);
      if (isClosed || sessionGone()) {
        return const _Reconciled.blocked(RemoteException.cancellationError());
      }
    }
  }

  static const _stillInProgress = RemoteException.serverError(
    409,
    ServerError(
      message: 'Your booking is still being set up. Please check your '
          'appointments before trying again.',
    ),
    code: BookingAttempt.inProgressCode,
    responseBody: {'code': BookingAttempt.inProgressCode},
  );

  /// The full booking for a reconciled [minimal] one (stylist, portfolio),
  /// or [minimal] itself when it cannot be fetched now.
  Future<CustomerAppointment> _fullAppointment(
    CustomerAppointment minimal,
  ) async {
    final full = await _appointmentRepository
        .getCustomerAppointmentById(minimal.id.toString());
    return full.when(success: (a) => a, failure: (_) => minimal);
  }

  /// The booking attempt for the details on screen: the current one (same
  /// key) when nothing changed since the last send; else [owner]'s stored
  /// unresolved attempt for the same details (sent before an app restart or
  /// a sign-out, not older than [BookingAttemptStore.maxAge]); else a new
  /// one. `sentBefore`: it was sent before without a definitive answer (so
  /// it is reconciled before being sent again). It is stored BEFORE it is
  /// sent, so a crash, a sign-out or a lost answer mid-request still leaves
  /// its key. Date and time in the backend's formats (`Y-m-d`, `g:i A`),
  /// independent of the device locale.
  Future<({BookingAttempt attempt, bool sentBefore})> _bookingAttemptFor(
    String paymentMethod,
    String? owner,
  ) async {
    final request = BookingRequest(
      portfolioId: state.fetchPortfolioState.data!.id!.toString(),
      date: formatRescheduleDate(state.selectedDate!),
      time: formatRescheduleTime(state.selectedTime!),
      paymentMethod: paymentMethod,
      note: state.notes,
      address: state.address,
    );
    final current = _bookingAttempt;
    if (current != null && current.request == request) {
      return (attempt: current, sentBefore: true);
    }
    final storedKey =
        owner == null ? null : await _bookingAttempts.keyFor(owner, request);
    final attempt = _bookingAttempt = BookingAttempt.forRequest(
      null,
      request,
      newKey: () => storedKey ?? _newIdempotencyKey(),
    );
    if (owner != null) await _bookingAttempts.remember(owner, attempt);
    return (attempt: attempt, sentBefore: storedKey != null);
  }

  /// Keeps the key only while the outcome of [attempt] is unknown (so a
  /// resend, even after a restart or a sign-out, reconciles and replays
  /// it); a definitive answer (a booking, a replay of it, a refusal that
  /// recorded nothing) ends the attempt, in memory and on the device.
  Future<void> _settleBookingAttempt(
    BookingAttempt attempt,
    ApiResult<Object?> result,
    String? owner,
  ) async {
    final keep = result.when(
      success: (_) => false,
      failure: BookingAttempt.keepKeyAfter,
    );
    if (keep) return;
    if (identical(_bookingAttempt, attempt)) _bookingAttempt = null;
    if (owner != null) {
      await _bookingAttempts.resolve(owner, attempt.idempotencyKey);
    }
  }

  /// The server refused the chosen time: `SLOT_UNAVAILABLE` (422, reason
  /// `in_past` / `outside_schedule` / `conflict`), a validation error on
  /// the date/time, or a code-less 409. The time is cleared so the customer
  /// picks another; the server's message is shown.
  @visibleForTesting
  static bool isSlotRefusal(RemoteException error) {
    final code = BookingAttempt.codeOf(error);
    if (code == 'SLOT_UNAVAILABLE') return true;
    final status = error.statusCode;
    if (status == 409) return code == null;
    if (status != 422 || code != null) return false;
    final errors = error.responseBody?['errors'];
    return errors is Map &&
        (errors.containsKey('selected_time') ||
            errors.containsKey('selected_date'));
  }

  Future<void> initializeCardPayment() async {
    if (state.isCardPaymentBusy || state.activeCardCheckout != null) return;
    peachLog('Card payment initialization started');
    emit(
      state.copyWith(
        cardPaymentPhase: CardPaymentPhase.initializing,
        cardCheckoutState: const ProcessState.loading(),
      ),
    );
    final retryId = state.retryAppointmentId;
    if (retryId != null) {
      peachLog('Retrying card payment for appointment=$retryId');
    }
    // A replay of the same key and details returns the original checkout
    // (same redirectUrl / checkoutId), so it is opened as usual.
    final isNewBooking = retryId == null;
    final outcome = isNewBooking
        ? await _sendBooking(
            'card',
            (attempt) => _appointmentRepository.createAppointmentWithCard(
              portfolioId: attempt.request.portfolioId,
              date: attempt.request.date,
              time: attempt.request.time,
              note: attempt.request.note,
              address: attempt.request.address,
              idempotencyKey: attempt.idempotencyKey,
            ),
          )
        : _BookingOutcome<CheckoutPaymentData>.result(
            await _appointmentRepository.retryAppointmentCardPayment(retryId),
          );
    if (isClosed) return;
    final booked = outcome.booked;
    if (booked != null) {
      // The server already made (and was paid for) this booking; its answer
      // was lost. Nothing is sent again.
      peachLog('Booking reconciled: appointment=${booked.appointment!.id}');
      emit(
        state.copyWith(
          cardPaymentPhase: CardPaymentPhase.successful,
          cardCheckoutState: const ProcessState.init(null),
        ),
      );
      await fetchAppointmentById(
        booked.appointment!.id.toString(),
        silent: true,
      );
      _bus?.publishAll(const [
        RefreshTopic.appointments(),
        RefreshTopic.wallet(),
      ]);
      return;
    }
    outcome.result!.when(
      success: (paymentData) {
        if (!paymentData.canOpenCheckout) {
          peachLog(
            'Checkout not openable: '
            'deposit=${paymentData.depositId ?? 'none'} '
            'initialized=${paymentData.isInitialized ?? false}',
          );
          emit(state.copyWith(
            cardPaymentPhase: CardPaymentPhase.failed,
            cardCheckoutState: const ProcessState.error(
              'Unable to start payment. Please try again.',
            ),
          ));
          return;
        }
        peachLog(
          'Checkout created: deposit=${paymentData.depositId} '
          'appointment=${paymentData.appointmentId ?? 'pending'} '
          'checkout=${paymentData.checkoutId ?? 'none'}',
        );
        peachLog(
          'Redirect URL: ${redactedCheckoutUrl(paymentData.redirectUrl)}',
        );
        emit(
          state.copyWith(
            cardPaymentPhase: CardPaymentPhase.checkoutOpen,
            cardCheckoutState: ProcessState.success(paymentData),
          ),
        );
      },
      failure: (error) {
        peachLog('Card payment initialization failed');
        // A retry refused because the booking is paid, expired or not payable
        // by card can never succeed: stop retrying that booking.
        final code = error.responseBody?['code'];
        final bookingClosed = retryId != null &&
            const [
              'APPOINTMENT_ALREADY_PAID',
              'APPOINTMENT_EXPIRED',
              'APPOINTMENT_NOT_PAYABLE',
            ].contains(code);
        emit(
          state.copyWith(
            cardPaymentPhase: CardPaymentPhase.failed,
            cardCheckoutState: ProcessState.error(error),
            clearRetryAppointmentId: bookingClosed,
            clearTime: isNewBooking && isSlotRefusal(error),
          ),
        );
      },
    );
  }

  /// Entry point for "the hosted checkout is no longer in front of the user".
  ///
  /// Closing checkout is never payment proof, so this only ever starts a
  /// Laravel reconciliation. Every branch either starts that reconciliation or
  /// moves the phase out of [CardPaymentPhase.checkoutOpen], so the booking
  /// button can never stay in its loading state after checkout returns.
  Future<void> onCardCheckoutClosed() async {
    final checkout = state.activeCardCheckout;
    if (checkout?.depositId == null) {
      peachLog('Checkout close ignored: no deposit to reconcile');
      _failOutOfCheckoutOpen('no deposit id available');
      return;
    }
    if (state.cardPaymentPhase == CardPaymentPhase.verifying) {
      peachLog('Checkout close ignored: reconciliation already running');
      return;
    }
    if (state.cardPaymentPhase.isTerminal) {
      peachLog(
        'Checkout close ignored: already settled as '
        '${state.cardPaymentPhase.name}',
      );
      return;
    }
    peachLog('Hosted checkout closed, starting reconciliation');
    await reconcileCardPayment();
  }

  /// Last-resort transition so a stuck [CardPaymentPhase.checkoutOpen] can
  /// never keep the booking button spinning. The deposit is deliberately left
  /// on state — `unknown` is retryable via "Check Payment Status".
  void _failOutOfCheckoutOpen(String reason) {
    if (isClosed) return;
    if (state.cardPaymentPhase != CardPaymentPhase.checkoutOpen &&
        state.cardPaymentPhase != CardPaymentPhase.initializing) {
      return;
    }
    peachLog('Phase -> unknown ($reason)');
    emit(
      state.copyWith(
        cardPaymentPhase: CardPaymentPhase.unknown,
        cardVerificationState: const ProcessState.error(
          paymentUnconfirmedMessage,
        ),
      ),
    );
  }

  /// Reconciles the current attempt against
  /// `GET /customer/payment/peach/{depositId}/status`.
  ///
  /// Guaranteed to leave [CardPaymentPhase.verifying] on every path — including
  /// a thrown exception — so the booking button always stops spinning.
  Future<void> reconcileCardPayment({
    bool automatic = true,
    CheckoutPaymentData? attempt,
  }) async {
    final checkout = attempt ?? state.activeCardCheckout;
    if (checkout?.depositId == null) {
      peachLog('Reconciliation skipped: attempt has no deposit id');
      _failOutOfCheckoutOpen('reconciliation had no deposit id');
      return;
    }
    if (state.cardPaymentPhase == CardPaymentPhase.verifying) {
      peachLog('Reconciliation skipped: a verification is already running');
      return;
    }
    emit(
      state.copyWith(
        cardPaymentPhase: CardPaymentPhase.verifying,
        cardVerificationState: const ProcessState.loading(),
      ),
    );
    try {
      await _verifyCardDeposit(checkout!, automatic: automatic);
    } catch (e) {
      peachLog('Reconciliation threw: ${e.runtimeType}');
    } finally {
      if (!isClosed && state.cardPaymentPhase == CardPaymentPhase.verifying) {
        peachLog('Phase -> unknown (reconciliation ended without a verdict)');
        emit(
          state.copyWith(
            cardPaymentPhase: CardPaymentPhase.unknown,
            cardVerificationState: const ProcessState.error(
              paymentUnconfirmedMessage,
            ),
          ),
        );
      }
      if (!isClosed) {
        peachLog('Final card payment phase=${state.cardPaymentPhase.name}');
      }
    }
  }

  /// Shown whenever Laravel could not tell whether the payment went through.
  static const paymentUnconfirmedMessage =
      "We couldn't confirm your payment status yet. Your payment has not been "
      'confirmed. Please check again shortly.';

  /// Spacing between automatic verification attempts.
  @visibleForTesting
  static Duration cardReconcileRetryGap = const Duration(seconds: 2);

  /// Polling body for [reconcileCardPayment]. Never called directly so the
  /// phase bookkeeping in [reconcileCardPayment] always applies.
  ///
  /// Booking keeps its own success rule (`successful` *and* `settled`); the
  /// shared [PeachDepositReconciler] only does the polling.
  Future<void> _verifyCardDeposit(
    CheckoutPaymentData checkout, {
    required bool automatic,
  }) async {
    final check = await PeachDepositReconciler(
      _appointmentRepository.reconcilePeachPayment,
    ).reconcile(
      checkout.depositId!,
      isVerified: (payment) => payment.isSuccessful,
      retryDelays: automatic
          ? [cardReconcileRetryGap, cardReconcileRetryGap]
          : const [],
      shouldStop: () => isClosed,
      logLabel: 'deposit',
    );
    if (isClosed) {
      peachLog('Reconciliation stopped: booking screen already disposed');
      return;
    }

    final lastSeen = check.payment;
    if (check.verdict == PeachDepositVerdict.verified) {
      peachLog('Appointment payment confirmed');
      emit(state.copyWith(
        cardPaymentPhase: CardPaymentPhase.successful,
        cardVerificationState: ProcessState.success(lastSeen!),
        clearRetryAppointmentId: true,
      ));
      final appointmentId = lastSeen.appointmentId ?? checkout.appointmentId;
      if (appointmentId != null) {
        peachLog('Refreshing appointment=$appointmentId');
        await fetchAppointmentById(appointmentId, silent: true);
      }
      _refreshWalletAfterCardSettlement();
      return;
    }

    if (lastSeen != null) {
      final phase = check.verdict == PeachDepositVerdict.failed
          ? CardPaymentPhase.failed
          : check.verdict == PeachDepositVerdict.cancelled
              ? CardPaymentPhase.cancelled
              : CardPaymentPhase.pending;
      peachLog('Appointment payment not settled: result=${phase.name}');
      emit(
        state.copyWith(
          cardPaymentPhase: phase,
          cardVerificationState: ProcessState.success(lastSeen),
          // Laravel says the SAME booking may be paid again: booking by card
          // now retries it instead of creating a second booking. An older
          // server that does not say keeps the previous behaviour.
          retryAppointmentId: phase != CardPaymentPhase.pending &&
                  lastSeen.canRetry == true
              ? lastSeen.appointmentId ?? checkout.appointmentId
              : null,
          clearRetryAppointmentId:
              phase == CardPaymentPhase.pending || lastSeen.canRetry != true,
          // A definitive failure or cancellation ends this attempt: release
          // the checkout so the customer can retry. Pending keeps it, so an
          // unconfirmed charge is never followed by a second checkout.
          cardCheckoutState: phase == CardPaymentPhase.pending
              ? null
              : const ProcessState.init(null),
        ),
      );
      // An opened booking shows its card payment state: refresh it.
      final appointmentId = lastSeen.appointmentId ?? checkout.appointmentId;
      if (state.fetchAppointmentState.hasSuccess && appointmentId != null) {
        await fetchAppointmentById(appointmentId, silent: true);
      }
    } else {
      peachLog('Appointment payment status unavailable: result=unknown');
      emit(
        state.copyWith(
          cardPaymentPhase: CardPaymentPhase.unknown,
          cardVerificationState:
              const ProcessState.error(paymentUnconfirmedMessage),
        ),
      );
    }
  }

  /// Re-pulls the customer's wallet and transaction history once a card
  /// booking settles.
  ///
  /// The wallet-top-up path already did this; the card-booking path did not,
  /// which is why a freshly paid card booking showed neither the new escrow
  /// balance nor the payment row until the app was relaunched.
  ///
  /// Read-only: both calls are plain GETs. Nothing here computes or
  /// synthesises a balance — Laravel stays authoritative, and this does not
  /// touch Peach settlement.
  void _refreshWalletAfterCardSettlement() {
    peachLog('Refreshing customer wallet + transactions after settlement');
    // Published to the live (app-wide) CustomerProfileMgtCubit;
    // `getIt<CustomerProfileMgtCubit>()` would refresh a throwaway copy.
    _bus?.publishAll(const [
      RefreshTopic.wallet(),
      RefreshTopic.appointments(),
    ]);
  }

  /// What the customer is told after a card payment check.
  static String cardPaymentMessage(
    CardPaymentPhase phase, {
    bool canRetry = false,
  }) =>
      switch (phase) {
        CardPaymentPhase.successful =>
          'Payment verified. Awaiting stylist approval.',
        CardPaymentPhase.pending =>
          'Peach has not confirmed your payment yet. Please check again '
              'shortly.',
        CardPaymentPhase.cancelled => canRetry
            ? 'Payment was cancelled. Your appointment has not been paid. '
                'You can retry the payment.'
            : 'Payment was cancelled. Your appointment has not been paid.',
        CardPaymentPhase.failed => canRetry
            ? 'Payment failed. Your appointment has not been paid. '
                'You can retry the payment.'
            : 'Payment failed. Your appointment has not been paid.',
        _ => paymentUnconfirmedMessage,
      };

  /// "Retry Payment" on an unpaid booking whose last card payment Peach
  /// confirmed cancelled or failed: a new attempt for THIS booking. Refused
  /// by Laravel (and never started here) while an attempt may still be paid.
  Future<void> retryAppointmentPayment(String appointmentId) async {
    if (state.isCardPaymentBusy || state.hasUnresolvedCardPayment) return;
    emit(
      state.copyWith(
        retryAppointmentId: appointmentId,
        cardCheckoutState: const ProcessState.init(null),
      ),
    );
    await initializeCardPayment();
  }

  /// "Check Payment Status" on an opened booking whose latest card payment
  /// Peach has not confirmed yet. Read-only: never starts a payment.
  Future<void> checkAppointmentPayment({
    required String appointmentId,
    required String depositId,
  }) =>
      reconcileCardPayment(
        automatic: false,
        attempt: CheckoutPaymentData(
          appointmentId: appointmentId,
          depositId: depositId,
        ),
      );

  void clearCardPaymentAttempt() {
    if (!state.cardPaymentPhase.isTerminal) return;
    emit(
      state.copyWith(
        cardPaymentPhase: CardPaymentPhase.idle,
        cardCheckoutState: const ProcessState.init(null),
        cardVerificationState: const ProcessState.init(null),
      ),
    );
  }

  Future<void> cancelAppointment() async {
    if (state.cancelBookingState.isLoading) return;
    final booking = state.fetchAppointmentState.data;
    if (booking?.id == null) return;
    emit(state.copyWith(cancelBookingState: const ProcessState.loading()));
    final response = await _appointmentRepository.updateCustomerAppointment(
      state.fetchAppointmentState.data!.id!.toString(),
      verdict: 'cancel',
    );

    response.when(
      success: (data) {
        // The screen may be gone; the refresh below still runs.
        if (!isClosed) {
          emit(
            state.copyWith(
              cancelBookingState: const ProcessState.success(true),
            ),
          );
        }
        // A cancellation may refund the wallet and changes the lists.
        _bus?.publishAll([
          const RefreshTopic.wallet(),
          RefreshTopic.appointments(booking!.id.toString()),
          const RefreshTopic.dashboard(),
        ]);
      },
      failure: (error) {
        if (isClosed) return;
        emit(state.copyWith(cancelBookingState: ProcessState.error(error)));
        // APPOINTMENT_STARTED / SAFETY_HOLD / a stale state: show the
        // booking as it really is now.
        if (DomainError.from(error).shouldRefresh) {
          refreshAppointmentStatus(booking!.id.toString());
        }
      },
    );
  }

  /// This appointment changed (by this user): its lists, its detail and,
  /// when asked, the dashboard refetch. The open screen refreshes itself.
  void _publishAppointmentChanged({bool dashboard = false}) {
    final id = state.fetchAppointmentState.data?.id?.toString();
    _bus?.publishAll([
      RefreshTopic.appointments(id),
      if (dashboard) const RefreshTopic.dashboard(),
    ]);
  }

  Future<void> rescheduleAppointment() async {
    if (state.rescheduleBookingState.isLoading) return;
    emit(state.copyWith(rescheduleBookingState: const ProcessState.loading()));
    final response = await _appointmentRepository.updateCustomerAppointment(
      state.fetchAppointmentState.data!.id!.toString(),
      verdict: 'reschedule',
    );

    response.when(
      success: (data) {
        if (!isClosed) {
          emit(
            state.copyWith(
              rescheduleBookingState: const ProcessState.success(true),
            ),
          );
        }
        _publishAppointmentChanged();
      },
      failure: (error) {
        if (isClosed) return;
        emit(state.copyWith(rescheduleBookingState: ProcessState.error(error)));
      },
    );
  }

  Future<void> reviewAppointment({required int rating, String? comment}) async {
    Fluttertoast.showToast(msg: 'Submitting review...');
    final response = await _appointmentRepository.reviewCustomerAppointment(
      state.fetchAppointmentState.data!.id!.toString(),
      rating: rating,
      comment: comment,
    );

    response.when(
      success: (data) {
        Fluttertoast.showToast(msg: 'Review submitted');
      },
      failure: (error) {
        Fluttertoast.showToast(
          msg: DomainError.from(error, fallback: 'Failed to submit review')
              .message,
        );
      },
    );
  }

  Future<void> submitDispute(
      {required String comment, required List<String> images}) async {
    Fluttertoast.showToast(msg: 'Initiating dispute...');
    final response = await _appointmentRepository.disputeCustomerAppointment(
      state.fetchAppointmentState.data!.id!.toString(),
      images: images,
      comment: comment,
    );

    response.when(
      success: (data) {
        Fluttertoast.showToast(msg: 'Dispute submitted');
        // The booking is now under dispute (escalated): lists and dashboard.
        _publishAppointmentChanged(dashboard: true);
      },
      failure: (error) {
        Fluttertoast.showToast(
          msg: DomainError.from(error, fallback: 'Failed to submit dispute')
              .message,
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Tipping the stylist — wallet or card
  //
  // `POST /customer/appointment/{id}/tip` with `payment_method`:
  //   wallet → the tip is sent at once (`code: tipped`);
  //   card   → a Peach checkout (the booking's hosted checkout), then
  //            `GET /customer/payment/peach/{deposit}/status`, whose
  //            `tip.status` alone decides the outcome.
  // Balances are never computed here: wallet and booking are re-fetched.
  // ---------------------------------------------------------------------------

  /// Starts a tip of [amount] by [paymentMethod] (`wallet` or `card`).
  /// Refused while another tip is in progress or a card tip is unresolved.
  Future<TipStartResult> startTip(
    double amount, {
    required String paymentMethod,
  }) async {
    final current = state.tipPayment;
    if (current.phase.isBusy) return TipStartResult.busy;
    // A card tip saved earlier (even before an app restart) that is not yet
    // decided blocks a new tip: it is checked, never paid again.
    final bookingId = state.fetchAppointmentState.data?.id?.toString();
    final saved =
        bookingId == null ? null : _tipRecovery.unresolvedFor(bookingId);
    if (saved != null && !current.phase.isUnresolved) {
      _setTip(
        TipPaymentPhase.pending,
        checkout: _checkoutFor(saved),
        amount: saved.amount,
        paymentMethod: 'card',
        message: tipUnresolvedMessage,
      );
      unawaited(verifyTipPayment(automatic: false));
      return TipStartResult.unresolved;
    }
    if (current.phase.isUnresolved) {
      _setTip(
        current.phase,
        checkout: current.checkout,
        amount: current.amount,
        paymentMethod: current.paymentMethod,
        message: tipUnresolvedMessage,
      );
      return TipStartResult.unresolved;
    }
    final appointmentId = state.fetchAppointmentState.data?.id?.toString();
    if (appointmentId == null) {
      _setTip(TipPaymentPhase.failed, message: tipFailedMessage);
      return TipStartResult.failed;
    }

    emit(
      state.copyWith(
        tipAppointmentState: const ProcessState.loading(),
        tipPayment: _tipProgress(
          TipPaymentPhase.submitting,
          amount: amount,
          paymentMethod: paymentMethod,
        ),
      ),
    );
    final response = await _appointmentRepository.tipCustomerAppointment(
      appointmentId,
      amount: amount,
      paymentMethod: paymentMethod,
    );
    if (isClosed) return TipStartResult.failed;

    return response.when(
      success: (tip) async {
        if (paymentMethod == 'wallet' && tip.isTipped) {
          emit(
            state.copyWith(
              tipAppointmentState: ProcessState.success(tip),
              tipPayment: _tipProgress(
                TipPaymentPhase.tipped,
                amount: tip.tipAmount,
                paymentMethod: paymentMethod,
                message: tip.message.isNotEmpty ? tip.message : tipSentMessage,
              ),
            ),
          );
          _refreshAfterTip(appointmentId);
          return TipStartResult.tipped;
        }
        if (paymentMethod == 'card' && tip.isCheckoutStarted) {
          peachLog('Tip checkout created deposit=${tip.checkout!.depositId}');
          // Saved before the checkout opens: if the app is closed or killed
          // during checkout, start-up recovery still asks Laravel.
          await _tipRecovery.record(
            CardTipAttempt(
              appointmentId: appointmentId,
              depositId: tip.checkout!.depositId!,
              checkoutId: tip.checkout!.checkoutId,
              amount: amount,
              createdAt: CardTipRecovery.clock(),
            ),
          );
          _setTip(
            TipPaymentPhase.checkoutOpen,
            checkout: tip.checkout,
            amount: amount,
            paymentMethod: paymentMethod,
          );
          return TipStartResult.checkoutStarted;
        }
        // A 2xx that is neither a sent tip nor an openable checkout.
        peachLog('Tip response unusable: code=${tip.code ?? 'none'}');
        _setTip(
          TipPaymentPhase.failed,
          amount: amount,
          paymentMethod: paymentMethod,
          message: tipFailedMessage,
        );
        return TipStartResult.failed;
      },
      failure: (error) {
        emit(state.copyWith(tipAppointmentState: ProcessState.error(error)));
        final (result, message) = _tipRefusal(error);
        _setTip(
          TipPaymentPhase.failed,
          amount: amount,
          paymentMethod: paymentMethod,
          message: message,
        );
        if (error.code == 'already_tipped') _refreshAfterTip(appointmentId);
        return result;
      },
    );
  }

  /// Each documented refusal, as Laravel means it. Nothing was paid.
  static (TipStartResult, String) _tipRefusal(RemoteException error) {
    final backend = (error.errorResponse?.message ?? '').trim();
    String orBackend(String fallback) =>
        error.kind == RemoteExceptionKind.server && backend.isNotEmpty
            ? backend
            : fallback;
    switch (error.code) {
      case 'payment_method_unavailable':
        return (TipStartResult.cardUnavailable, tipCardUnavailableMessage);
      case 'insufficient_wallet_balance':
        final balance = error.numberField('wallet_balance');
        return (
          TipStartResult.insufficientBalance,
          balance == null
              ? 'Your wallet balance is too low for this tip. '
                  'You can pay by card instead.'
              : 'Your wallet balance (${balance.toDouble().formatAmount()}) '
                  'is too low for this tip. You can pay by card instead.',
        );
      case 'already_tipped':
        return (
          TipStartResult.failed,
          orBackend('You have already tipped for this appointment.'),
        );
      case 'checkout_initialization_failed':
        return (
          TipStartResult.failed,
          orBackend('Card payment could not be started. '
              'You have not been charged.'),
        );
    }
    final status = error.statusCode;
    if (error.kind == RemoteExceptionKind.server &&
        status != null &&
        status >= 400 &&
        status < 500 &&
        status != 401 &&
        status != 404 &&
        backend.isNotEmpty) {
      // `not_tippable`, validation errors (422) and other refusals.
      return (TipStartResult.failed, backend);
    }
    return (TipStartResult.failed, tipFailedMessage);
  }

  /// The card tip's checkout is no longer in front of the customer. Closing
  /// it is never proof of payment: only Laravel's `tip.status` decides.
  Future<void> onTipCheckoutClosed() async {
    final phase = state.tipPayment.phase;
    if (phase != TipPaymentPhase.checkoutOpen && !phase.isUnresolved) return;
    await verifyTipPayment();
  }

  /// Spacing between automatic tip verification attempts.
  @visibleForTesting
  static Duration tipReconcileRetryGap = const Duration(seconds: 2);

  /// Checks the card tip with Laravel (after checkout, or Check Payment
  /// Status). Always leaves [TipPaymentPhase.verifying].
  Future<void> verifyTipPayment({bool automatic = true}) async {
    final current = state.tipPayment;
    final depositId = current.checkout?.depositId;
    if (depositId == null ||
        current.phase == TipPaymentPhase.verifying ||
        !(current.phase == TipPaymentPhase.checkoutOpen ||
            current.phase.isUnresolved)) {
      return;
    }
    final appointmentId =
        state.fetchAppointmentState.data?.id?.toString() ??
            _tipRecovery.unresolved
                .where((a) => a.depositId == depositId)
                .firstOrNull
                ?.appointmentId;
    if (appointmentId == null) return;
    _setTip(
      TipPaymentPhase.verifying,
      checkout: current.checkout,
      amount: current.amount,
      paymentMethod: current.paymentMethod,
    );
    try {
      final result = await _tipRecovery.check(
        appointmentId,
        retryDelays: automatic
            ? [tipReconcileRetryGap, tipReconcileRetryGap]
            : const [],
        source: _tipSource,
      );
      if (isClosed) return;
      _applyTipVerdict(result, current);
    } catch (e) {
      peachLog('Tip verification threw: ${e.runtimeType}');
    } finally {
      if (!isClosed && state.tipPayment.phase == TipPaymentPhase.verifying) {
        _setTip(
          TipPaymentPhase.unknown,
          checkout: current.checkout,
          amount: current.amount,
          paymentMethod: current.paymentMethod,
          message: tipUnconfirmedMessage,
        );
      }
    }
  }

  /// Turns Laravel's verdict into the booking's tip state. Only `tipped`
  /// says the stylist was tipped.
  void _applyTipVerdict(
    CardTipCheck result,
    TipPaymentProgress attempt, {
    bool announced = false,
  }) {
    final amount = result.amount ?? attempt.amount;
    switch (result.verdict) {
      case CardTipVerdict.tipped:
        _setTip(
          TipPaymentPhase.tipped,
          amount: amount,
          paymentMethod: 'card',
          message: result.message ?? tipSentMessage,
          announced: announced,
        );
        _refreshAfterTip(result.appointmentId);
      case CardTipVerdict.creditedToWallet:
        _setTip(
          TipPaymentPhase.creditedToWallet,
          amount: amount,
          paymentMethod: 'card',
          message: tipCreditedToWalletMessage,
          announced: announced,
        );
        _refreshAfterTip(result.appointmentId);
      case CardTipVerdict.notPaid:
        _setTip(
          TipPaymentPhase.notPaid,
          amount: amount,
          paymentMethod: 'card',
          message: result.message ?? tipNotPaidMessage,
          announced: announced,
        );
      case CardTipVerdict.pending:
        _setTip(
          TipPaymentPhase.pending,
          checkout: attempt.checkout,
          amount: amount,
          paymentMethod: 'card',
          message: tipPendingMessage,
          announced: announced,
        );
      case CardTipVerdict.unknown:
        _setTip(
          TipPaymentPhase.unknown,
          checkout: attempt.checkout,
          amount: amount,
          paymentMethod: 'card',
          message: tipUnconfirmedMessage,
          announced: announced,
        );
      case CardTipVerdict.unverifiable:
        _setTip(
          TipPaymentPhase.failed,
          amount: amount,
          paymentMethod: 'card',
          message: "We couldn't verify this card payment. If you were "
              'charged, please contact Snipfair support.',
          announced: announced,
        );
    }
  }

  /// A check of this booking's card tip run elsewhere (start-up or resume
  /// recovery, or another screen): reflect it without announcing it again.
  void _onTipRecoveryEvent(CardTipCheck event) {
    if (isClosed || identical(event.source, _tipSource)) return;
    final bookingId = state.fetchAppointmentState.data?.id?.toString();
    if (bookingId == null || event.appointmentId != bookingId) return;
    final current = state.tipPayment;
    // While the checkout is still open, only a final outcome is applied;
    // closing it then checks again.
    if (current.phase == TipPaymentPhase.checkoutOpen &&
        !event.verdict.isTerminal) {
      return;
    }
    if (current.phase == TipPaymentPhase.verifying) return;
    _applyTipVerdict(event, current, announced: true);
  }

  /// Opening a booking with an unresolved card tip shows it as pending and
  /// asks Laravel once (sharing any check already running).
  void _resumeTipAttempt(String appointmentId) {
    final saved = _tipRecovery.unresolvedFor(appointmentId);
    final phase = state.tipPayment.phase;
    if (saved == null || phase.isBusy || phase.isUnresolved) return;
    _setTip(
      TipPaymentPhase.pending,
      checkout: _checkoutFor(saved),
      amount: saved.amount,
      paymentMethod: 'card',
      message: tipPendingMessage,
      announced: true,
    );
    unawaited(verifyTipPayment(automatic: false));
  }

  static CheckoutPaymentData _checkoutFor(CardTipAttempt attempt) =>
      CheckoutPaymentData(
        isInitialized: true,
        processor: 'peachpayment',
        depositId: attempt.depositId,
        checkoutId: attempt.checkoutId,
      );

  /// Check Payment Status for this booking's undecided card tip, whether it
  /// started in this session or was saved by an earlier one.
  Future<void> checkUnresolvedTip() async {
    if (state.tipPayment.phase.isUnresolved) {
      return verifyTipPayment(automatic: false);
    }
    final bookingId = state.fetchAppointmentState.data?.id?.toString();
    if (bookingId != null) _resumeTipAttempt(bookingId);
  }

  /// Whether this booking has a card tip whose outcome is not yet known —
  /// in this session or saved from an earlier one.
  bool get hasUnresolvedCardTip {
    if (state.tipPayment.phase.isUnresolved) return true;
    final bookingId = state.fetchAppointmentState.data?.id?.toString();
    return bookingId != null && _tipRecovery.unresolvedFor(bookingId) != null;
  }

  /// Re-fetches the booking (its tip) from the server. The wallet and
  /// transactions are refreshed by the screen through the app's own
  /// `CustomerProfileMgtCubit` (see `TipOutcomePresenter`).
  void _refreshAfterTip(String appointmentId) {
    fetchAppointmentById(appointmentId, silent: true);
  }

  TipPaymentProgress _tipProgress(
    TipPaymentPhase phase, {
    CheckoutPaymentData? checkout,
    double? amount,
    String? paymentMethod,
    String? message,
    bool announced = false,
  }) =>
      TipPaymentProgress(
        phase: phase,
        checkout: checkout,
        amount: amount,
        paymentMethod: paymentMethod,
        message: message,
        revision: state.tipPayment.revision + 1,
        announced: announced,
      );

  void _setTip(
    TipPaymentPhase phase, {
    CheckoutPaymentData? checkout,
    double? amount,
    String? paymentMethod,
    String? message,
    bool announced = false,
  }) {
    if (isClosed) return;
    emit(
      state.copyWith(
        tipPayment: _tipProgress(
          phase,
          checkout: checkout,
          amount: amount,
          paymentMethod: paymentMethod,
          message: message,
          announced: announced,
        ),
      ),
    );
  }

  static const tipSentMessage =
      'Tip sent successfully. Thank you for appreciating your stylist!';
  static const tipFailedMessage =
      "We couldn't send your tip. Please try again.";
  static const tipCardUnavailableMessage =
      "Card tipping isn't available yet. Nothing was charged. "
      'You can tip from your wallet instead.';
  static const tipPendingMessage =
      'Your card payment has not been confirmed yet, so your tip has not '
      'been sent. Please check again shortly.';
  static const tipUnconfirmedMessage =
      "We couldn't confirm your card payment yet. Your tip has not been "
      'confirmed. Please check again shortly.';
  static const tipUnresolvedMessage =
      'Your previous card tip is still being confirmed. '
      'Check its status before trying again.';
  static const tipNotPaidMessage =
      'The card payment was not completed. No tip was sent.';
  static const tipCreditedToWalletMessage =
      'Your card payment was received, but this booking had already been '
      'tipped through another payment, so your stylist did not receive this '
      'tip. The amount has been added to your Snipfair wallet instead.';
}

/// What starting a tip did.
enum TipStartResult {
  /// Wallet tip sent.
  tipped,

  /// Card checkout ready to open (nothing paid yet).
  checkoutStarted,

  /// Card tipping is switched off on the server; nothing was charged.
  cardUnavailable,
  insufficientBalance,

  /// An earlier card tip must be checked first.
  unresolved,
  busy,
  failed,
}

/// `appointment_time` as a [TimeOfDay]: "14:30", "14:30:00" or "2:30 PM".
/// Null when it cannot be read (never throws).
TimeOfDay? parseAppointmentTime(String? raw) {
  final value = raw?.trim() ?? '';
  final match = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(value);
  if (match == null) return null;
  var hour = int.parse(match.group(1)!);
  final minute = int.parse(match.group(2)!);
  final upper = value.toUpperCase();
  if (upper.endsWith('PM') && hour < 12) hour += 12;
  if (upper.endsWith('AM') && hour == 12) hour = 0;
  if (hour > 23 || minute > 59) return null;
  return TimeOfDay(hour: hour, minute: minute);
}

/// What [UpdateCreateAppointmentCubit._sendBooking] ended with: the answer
/// to the booking request, or (reconciled before sending) the booking the
/// server had already made for the attempt's key.
class _BookingOutcome<T> {
  const _BookingOutcome.result(ApiResult<T> this.result) : booked = null;
  const _BookingOutcome.booked(BookingAttemptStatus this.booked)
      : result = null;

  final ApiResult<T>? result;
  final BookingAttemptStatus? booked;
}

/// The reconciliation of an attempt before it is sent again.
class _Reconciled {
  const _Reconciled.send()
      : booked = null,
        blocked = null;
  const _Reconciled.booked(BookingAttemptStatus this.booked) : blocked = null;
  const _Reconciled.blocked(RemoteException this.blocked) : booked = null;

  final BookingAttemptStatus? booked;
  final RemoteException? blocked;
}
