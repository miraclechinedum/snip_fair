import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:injectable/injectable.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/utils/pagination_data.dart';
import 'package:snip_fair/core/utils/base/process_state.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/customer_appointment.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/customer_appointment_list.dart';

part 'customer_appointments_state.dart';

@Injectable()
class CustomerAppointmentsCubit extends Cubit<CustomerAppointmentsState> {
  CustomerAppointmentsCubit(
    this._appointmentRepository, {
    AppRefreshBus? refreshBus,
    SessionStatusHolder? sessionStatus,
  }) : super(const CustomerAppointmentsState.initial()) {
    _refresh = CoalescedRefresh(() async {
      final session = sessionStatus ?? registeredSessionStatus;
      // Customer lists only: the stylist and guest never call this endpoint.
      if (isClosed || (session != null && !session.isCustomer)) return;
      // The list, and the calendar too while it is on screen (silently:
      // the month stays put while the new entries load).
      await Future.wait([
        getAppointments(),
        if (_calendarViewers > 0) getCalendarAppointment(silent: true),
      ]);
    });
    _refreshSub = (refreshBus ?? registeredRefreshBus)
        ?.on(const {RefreshKind.appointments, RefreshKind.appointmentDetail})
        .listen((_) => _refresh.request());
  }

  late final CoalescedRefresh _refresh;
  StreamSubscription<RefreshTopic>? _refreshSub;

  final AppointmentRepository _appointmentRepository;

  /// Bumped by every first-page fetch; a response from an older fetch (or a
  /// load-more that a refresh overtook) is dropped.
  int _listGeneration = 0;

  Future<void> getAppointments({bool loadMore = false}) async {
    if (!loadMore) {
      _listGeneration++;
      // Keep the rows on screen while refreshing; a failed refresh then
      // shows an error over the old rows instead of blanking the list.
      emit(
        state.copyWith(
          appointments: ProcessState.loading(state.appointments.data),
        ),
      );
    } else {
      emit(
        state.copyWith(
          paginationData: PaginationData(
            isLoadingMore: true,
            nextPageCursor: state.paginationData.nextPageCursor,
            prevPageCursor: state.paginationData.prevPageCursor,
            hasReachedMax: state.paginationData.hasReachedMax,
          ),
        ),
      );
    }
    final generation = _listGeneration;
    final response = await _appointmentRepository.getCustomerAppointments(
      page: loadMore ? state.paginationData.nextPageCursor : null,
      perPage: '5',
    );
    if (isClosed) return;
    if (generation != _listGeneration) {
      if (loadMore) {
        emit(
          state.copyWith(
            paginationData: PaginationData(
              nextPageCursor: state.paginationData.nextPageCursor,
              prevPageCursor: state.paginationData.prevPageCursor,
              hasReachedMax: state.paginationData.hasReachedMax,
            ),
          ),
        );
      }
      return;
    }
    response.when(
      success: (data) {
        if (loadMore) {
          final currentAppointments = state.appointments.data ?? [];
          final updatedAppointments = [...currentAppointments, ...?data.data];
          emit(
            state.copyWith(
              appointments: ProcessState.success(updatedAppointments),
              paginationData: PaginationData(
                nextPageCursor: data.nextCursor,
                prevPageCursor: data.prevCursor,
                hasReachedMax: data.nextCursor == null,
              ),
            ),
          );
          return;
        }
        emit(
          state.copyWith(
            appointments: ProcessState.success(data.data ?? []),
            paginationData: PaginationData(
              nextPageCursor: data.nextCursor,
              prevPageCursor: data.prevCursor,
              hasReachedMax: data.nextCursor == null,
            ),
          ),
        );
      },
      failure: (error) {
        emit(
          state.copyWith(
            appointments: ProcessState.error(error, state.appointments.data),
            paginationData: PaginationData(
              nextPageCursor: state.paginationData.nextPageCursor,
              prevPageCursor: state.paginationData.prevPageCursor,
              hasReachedMax: state.paginationData.hasReachedMax,
            ),
          ),
        );
      },
    );
  }

  /// Calendar screens currently showing this cubit's calendar.
  int _calendarViewers = 0;

  /// Bumped by every calendar fetch; an older response is dropped.
  int _calendarGeneration = 0;

  /// The calendar screen is showing: appointment changes refresh it too.
  void calendarShown() => _calendarViewers++;

  void calendarHidden() {
    if (_calendarViewers > 0) _calendarViewers--;
  }

  /// [silent]: a background refresh keeps the calendar as it is (no
  /// progress bar) until the new entries arrive.
  Future<void> getCalendarAppointment({bool silent = false}) async {
    final generation = ++_calendarGeneration;
    if (!silent) {
      emit(
        state.copyWith(
          calendarAppointments:
              ProcessState.loading(state.calendarAppointments.data),
        ),
      );
    }
    final response = await _appointmentRepository.getCustomerAppointments(perPage: '50');
    if (isClosed || generation != _calendarGeneration) return;
    response.when(
      success: (data) {
        emit(
          state.copyWith(
            calendarAppointments: ProcessState.success(data.data ?? []),
          ),
        );
      },
      failure: (error) {
        // A failed background refresh keeps the calendar as it was.
        if (silent && state.calendarAppointments.data != null) return;
        emit(
          state.copyWith(
            calendarAppointments:
                ProcessState.error(error, state.calendarAppointments.data),
          ),
        );
      },
    );
  }

  @override
  Future<void> close() async {
    await _refreshSub?.cancel();
    _refresh.dispose();
    return super.close();
  }

  void onLogout() {
    _listGeneration++;
    _calendarGeneration++;
    emit(const CustomerAppointmentsState.initial());
  }
}
