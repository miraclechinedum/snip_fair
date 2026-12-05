import 'dart:async';

import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:injectable/injectable.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/utils/base/process_state.dart';
import 'package:snip_fair/core/domain/entities/apointment/appointment.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';

part 'seller_appointment_details_state.dart';

@Injectable()
class SellerAppointmentDetailsCubit extends Cubit<SellerAppointmentDetailsState> {
  SellerAppointmentDetailsCubit(
    this._appointmentRepository, {
    AppRefreshBus? refreshBus,
  })  : _bus = refreshBus ?? registeredRefreshBus,
        super(const SellerAppointmentDetailsState.initial()) {
    // Route-scoped: while this screen is open, a push (or any producer)
    // about this appointment refreshes it in place.
    _refresh = CoalescedRefresh(() async {
      final id = _appointmentId;
      if (isClosed || id == null) return;
      await getAppointmentDetails(id, silent: true);
    });
    _refreshSub = _bus?.stream.listen((topic) {
      if (topic.concernsAppointment(_appointmentId)) _refresh.request();
    });
  }

  final AppointmentRepository _appointmentRepository;
  final AppRefreshBus? _bus;
  late final CoalescedRefresh _refresh;
  StreamSubscription<RefreshTopic>? _refreshSub;

  /// The appointment this screen shows (set by [getAppointmentDetails]).
  String? _appointmentId;

  /// Bumped per fetch; an older response never overwrites a newer one.
  int _fetchGeneration = 0;

  @override
  Future<void> close() async {
    await _refreshSub?.cancel();
    _refresh.dispose();
    return super.close();
  }

  Future<void> getAppointmentDetails(
    String appointmentId, {
    bool silent = false,
  }) async {
    _appointmentId = appointmentId;
    final generation = ++_fetchGeneration;
    if (!silent) {
      emit(
        state.copyWith(
          fetchAppointmentDetailsState: const ProcessState.loading(),
        ),
      );
    }

    final response = await _appointmentRepository.getStylistAppointmentById(appointmentId);
    if (isClosed || generation != _fetchGeneration) return;

    response.when(
      success: (data) {
        emit(
          state.copyWith(
            fetchAppointmentDetailsState: ProcessState.success(data),
          ),
        );
      },
      failure: (error) {
        // A failed background refresh keeps what is on screen.
        if (silent && state.fetchAppointmentDetailsState.hasSuccess) return;
        emit(
          state.copyWith(
            fetchAppointmentDetailsState: ProcessState.error(error),
          ),
        );
      },
    );
  }

  /// Accept / reject decision in progress (dialog open or request running).
  /// Guards against a double tap opening two dialogs or sending twice.
  bool _decisionInProgress = false;

  bool get isDecisionInProgress =>
      _decisionInProgress || state.updateAppointmentState.isLoading;

  /// Claims the decision slot; false when a decision is already under way.
  bool beginDecision() {
    if (isDecisionInProgress) return false;
    _decisionInProgress = true;
    return true;
  }

  void endDecision() => _decisionInProgress = false;

  /// A verdict changed the appointment: the lists, the dashboard stats and
  /// the escrow/earnings figures are stale. (This screen refetches itself.)
  void _publishAfterVerdict() => _bus?.publishAll(const [
        RefreshTopic.appointments(),
        RefreshTopic.dashboard(),
        RefreshTopic.earnings(),
      ]);

  Future<void> acceptAppointment() async {
    if (state.updateAppointmentState.isLoading) return;
    emit(
      state.copyWith(
        updateAppointmentState: const ProcessState.loading(),
      ),
    );

    final appointmentId = state.fetchAppointmentDetailsState.data?.id.toString() ?? '';

    final response =
        await _appointmentRepository.updateStylistAppointment(appointmentId, verdict: 'approve');

    // The screen may be gone: no state to update, but the lists still
    // refresh after a recorded verdict.
    if (isClosed) {
      if (response is Success) _publishAfterVerdict();
      return;
    }
    response.when(
      success: (data) {
        emit(
          state.copyWith(
            updateAppointmentState: const ProcessState.success(true),
          ),
        );
        getAppointmentDetails(appointmentId);
        _publishAfterVerdict();
      },
      failure: (error) {
        emit(
          state.copyWith(
            updateAppointmentState: ProcessState.error(error),
          ),
        );
        // SLOT_UNAVAILABLE / a stale state: show the booking as it is now.
        if (DomainError.from(error).shouldRefresh) {
          getAppointmentDetails(appointmentId, silent: true);
        }
      },
    );
  }

  Future<void> rejectAppointment() async {
    // Never send a second verdict while one is in flight.
    if (state.updateAppointmentState.isLoading) return;
    emit(
      state.copyWith(
        updateAppointmentState: const ProcessState.loading(),
      ),
    );

    final appointmentId = state.fetchAppointmentDetailsState.data?.id.toString() ?? '';

    final response =
        await _appointmentRepository.updateStylistAppointment(appointmentId, verdict: 'reject');

    // The screen may be gone: no state to update, but the lists still
    // refresh after a recorded verdict.
    if (isClosed) {
      if (response is Success) _publishAfterVerdict();
      return;
    }
    response.when(
      success: (data) {
        emit(
          state.copyWith(
            updateAppointmentState: const ProcessState.success(true),
          ),
        );
        getAppointmentDetails(appointmentId);
        _publishAfterVerdict();
      },
      failure: (error) {
        emit(
          state.copyWith(
            updateAppointmentState: ProcessState.error(error),
          ),
        );
        // SLOT_UNAVAILABLE / a stale state: show the booking as it is now.
        if (DomainError.from(error).shouldRefresh) {
          getAppointmentDetails(appointmentId, silent: true);
        }
      },
    );
  }

  Future<void> confirmAppointment(String confirmCode) async {
    emit(
      state.copyWith(
        updateAppointmentState: const ProcessState.loading(),
      ),
    );

    final appointmentId = state.fetchAppointmentDetailsState.data?.id.toString() ?? '';

    final response = await _appointmentRepository.updateStylistAppointment(
      appointmentId,
      verdict: 'confirm',
      code: 'SF-$confirmCode',
    );

    // The screen may be gone: no state to update, but the lists still
    // refresh after a recorded verdict.
    if (isClosed) {
      if (response is Success) _publishAfterVerdict();
      return;
    }
    response.when(
      success: (data) {
        emit(
          state.copyWith(
            updateAppointmentState: const ProcessState.success(true),
          ),
        );

        getAppointmentDetails(appointmentId);
        _publishAfterVerdict();
      },
      failure: (error) {
        emit(
          state.copyWith(
            updateAppointmentState: ProcessState.error(error),
          ),
        );
        // SLOT_UNAVAILABLE / a stale state: show the booking as it is now.
        if (DomainError.from(error).shouldRefresh) {
          getAppointmentDetails(appointmentId, silent: true);
        }
      },
    );
  }

  Future<void> completeAppointment(String completeCode) async {
    emit(
      state.copyWith(
        updateAppointmentState: const ProcessState.loading(),
      ),
    );

    final appointmentId = state.fetchAppointmentDetailsState.data?.id.toString() ?? '';

    final response = await _appointmentRepository.updateStylistAppointment(
      appointmentId,
      verdict: 'complete',
      code: 'CP-$completeCode',
    );

    // The screen may be gone: no state to update, but the lists still
    // refresh after a recorded verdict.
    if (isClosed) {
      if (response is Success) _publishAfterVerdict();
      return;
    }
    response.when(
      success: (data) {
        emit(
          state.copyWith(
            updateAppointmentState: const ProcessState.success(true),
          ),
        );

        getAppointmentDetails(appointmentId);
        _publishAfterVerdict();
      },
      failure: (error) {
        emit(
          state.copyWith(
            updateAppointmentState: ProcessState.error(error),
          ),
        );
        // SLOT_UNAVAILABLE / a stale state: show the booking as it is now.
        if (DomainError.from(error).shouldRefresh) {
          getAppointmentDetails(appointmentId, silent: true);
        }
      },
    );
  }

  Future<void> submitDispute({
    required List<String> images,
    required String comment,
  }) async {
    final appointmentId = state.fetchAppointmentDetailsState.data?.id.toString() ?? '';

    final response = await _appointmentRepository.disputeStylistAppointment(
      appointmentId,
      comment: comment,
      images: images,
    );

    // The screen may be gone: no state to update, but the lists still
    // refresh after a recorded verdict.
    if (isClosed) {
      if (response is Success) _publishAfterVerdict();
      return;
    }
    await response.when(
      success: (data) {
        Fluttertoast.showToast(msg: 'Dispute submitted successfully');
        emit(
          state.copyWith(
            updateAppointmentState: const ProcessState.success(true),
          ),
        );
        getAppointmentDetails(appointmentId);
        _publishAfterVerdict();
      },
      failure: (error) {
        Fluttertoast.showToast(
          msg: DomainError.from(error, fallback: 'Failed to submit dispute')
              .message,
        );
        emit(
          state.copyWith(
            updateAppointmentState: ProcessState.error(error),
          ),
        );
      },
    );
  }

  Future<void> submitAppointmentProof({
    required List<String> images,
    required String comment,
  }) async {
    final appointmentId = state.fetchAppointmentDetailsState.data?.id.toString() ?? '';

    final response = await _appointmentRepository.submitAppointmentProof(
      appointmentId,
      comment: comment,
      images: images,
    );

    // The screen may be gone: no state to update, but the caller still
    // learns about a refusal.
    if (isClosed) {
      if (response is Failure) throw (response as Failure).error;
      return;
    }
    await response.when(
      success: (data) {
        Fluttertoast.showToast(msg: 'Proof submitted successfully');
        emit(
          state.copyWith(
            updateAppointmentState: const ProcessState.success(true),
          ),
        );
        // getAppointmentDetails(appointmentId);
      },
      failure: (error) {
        Fluttertoast.showToast(msg: 'Failed to submit proof');
        emit(
          state.copyWith(
            updateAppointmentState: ProcessState.error(error),
          ),
        );
        throw error;
      },
    );
  }
}
