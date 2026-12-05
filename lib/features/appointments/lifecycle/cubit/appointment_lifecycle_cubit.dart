import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart' show DayPeriod, TimeOfDay;
import 'package:injectable/injectable.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/domain/entities/appointment_lifecycle/appointment_lifecycle.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';

part 'appointment_lifecycle_state.dart';

/// The lifecycle v2 actions of one appointment (SAFETY_ARCHITECTURE.md §2,
/// §4), for either role. Route-scoped: provided by an appointment detail
/// screen next to the cubit that loads the appointment.
///
/// - Every action is guarded against double taps: while one runs, any other
///   call returns `false` without a request.
/// - After every success it publishes the [RefreshTopic]s the action made
///   stale (the detail screen refetches itself through them).
/// - The customer's meet-up code lives only in memory: it is cleared when it
///   expires and when the cubit closes, and is never logged.
@Injectable()
class AppointmentLifecycleCubit extends Cubit<AppointmentLifecycleState> {
  AppointmentLifecycleCubit(
    this._repository, {
    AppRefreshBus? refreshBus,
    @ignoreParam DateTime Function()? clock,
  })  : _bus = refreshBus ?? registeredRefreshBus,
        _clock = clock ?? DateTime.now,
        super(const AppointmentLifecycleState());

  final AppointmentRepository _repository;
  final AppRefreshBus? _bus;
  final DateTime Function() _clock;
  Timer? _codeExpiry;

  /// True while an action request is in flight.
  bool get isBusy => state.busyAction != null;

  @override
  Future<void> close() {
    _codeExpiry?.cancel();
    return super.close();
  }

  // ---------------------------------------------------------------------------
  // Customer
  // ---------------------------------------------------------------------------

  /// Issues a new meet-up code (the previous one is invalidated server-side)
  /// and keeps it in memory until it expires.
  Future<bool> issueMeetupCode(String appointmentId) => _run(
        AppointmentAction.issueMeetupCode,
        appointmentId,
        () => _repository.issueMeetupCode(appointmentId),
        onSuccess: (MeetupCode code) {
          _showCode(code);
          // The appointment's `meetup.state` is now `code_issued`.
          _publish(appointmentId);
        },
      );

  /// Forgets the meet-up code (expired, or the screen closed).
  void clearMeetupCode() {
    _codeExpiry?.cancel();
    _codeExpiry = null;
    if (isClosed || state.meetupCode == null) return;
    emit(state.copyWith(clearMeetupCode: true));
  }

  Future<bool> confirmMeetup(String appointmentId) => _run(
        AppointmentAction.confirmMeetup,
        appointmentId,
        () => _repository.confirmMeetup(appointmentId),
        onSuccess: (_) {
          // The code was consumed; it must not stay on screen.
          clearMeetupCode();
          _publish(appointmentId, extra: const [RefreshTopic.safety()]);
        },
      );

  /// Confirms the service was completed; payment is released to the stylist
  /// after the normal review window.
  Future<bool> confirmCompletion(String appointmentId) => _run(
        AppointmentAction.confirmCompletion,
        appointmentId,
        () => _repository.confirmCompletion(appointmentId),
        onSuccess: (_) => _publish(appointmentId, money: true),
      );

  /// [type] is [IssueType.serviceIssue] or [IssueType.safetyConcern].
  Future<bool> reportIssue(
    String appointmentId, {
    required String type,
    required String description,
  }) =>
      _run(
        AppointmentAction.reportIssue,
        appointmentId,
        () => _repository.reportCompletionIssue(
          appointmentId,
          type: type,
          description: description.trim(),
        ),
        onSuccess: (IssueReportResult result) {
          emit(state.copyWith(lastIssueReport: result));
          _publish(
            appointmentId,
            money: true,
            extra: [RefreshTopic.safety(appointmentId)],
          );
        },
      );

  /// Proposes a new date and time for the booking.
  Future<bool> requestReschedule(
    String appointmentId, {
    required DateTime date,
    required TimeOfDay time,
  }) =>
      _run(
        AppointmentAction.reschedule,
        appointmentId,
        () => _repository.requestReschedule(
          appointmentId,
          newDate: formatRescheduleDate(date),
          newTime: formatRescheduleTime(time),
        ),
        onSuccess: (_) => _publish(appointmentId),
      );

  // ---------------------------------------------------------------------------
  // Stylist
  // ---------------------------------------------------------------------------

  /// Checks the customer's 6-digit code.
  Future<bool> verifyMeetupCode(String appointmentId, String code) {
    final digits = code.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(digits)) return Future.value(false);
    return _run(
      AppointmentAction.verifyMeetupCode,
      appointmentId,
      () => _repository.verifyMeetupCode(appointmentId, code: digits),
      onSuccess: (_) {
        emit(state.copyWith(meetupVerified: true, clearAttempts: true));
        _publish(appointmentId);
      },
      onError: (error) {
        emit(
          state.copyWith(
            attemptsRemaining: error.attemptsRemaining,
            clearAttempts: error.attemptsRemaining == null,
            lockedUntil: error.lockedUntil,
            clearLockedUntil: error.kind != DomainErrorKind.meetupLocked,
          ),
        );
      },
    );
  }

  Future<bool> requestCompletion(String appointmentId) => _run(
        AppointmentAction.requestCompletion,
        appointmentId,
        () => _repository.requestCompletion(appointmentId),
        onSuccess: (_) => _publish(
          appointmentId,
          extra: const [RefreshTopic.dashboard()],
        ),
      );

  Future<bool> respondReschedule(
    String appointmentId, {
    required bool accept,
  }) =>
      _run(
        AppointmentAction.respondReschedule,
        appointmentId,
        () => _repository.respondReschedule(appointmentId, accept: accept),
        onSuccess: (_) => _publish(
          appointmentId,
          extra: const [RefreshTopic.dashboard()],
        ),
      );

  /// Records an error from an action run elsewhere (e.g. cancel), so this
  /// screen shows the same mapped message.
  void reportError(DomainError error) {
    if (isClosed) return;
    emit(
      state.copyWith(
        error: error,
        errorRevision: state.errorRevision + 1,
      ),
    );
  }

  // ---------------------------------------------------------------------------

  Future<bool> _run<T>(
    String action,
    String appointmentId,
    Future<ApiResult<T>> Function() request, {
    void Function(T data)? onSuccess,
    void Function(DomainError error)? onError,
  }) async {
    if (isClosed || isBusy || appointmentId.isEmpty) return false;
    emit(state.copyWith(busyAction: action));
    final ApiResult<T> result;
    try {
      result = await request();
    } catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            clearBusy: true,
            error: DomainError.from(e),
            failedAction: action,
            errorRevision: state.errorRevision + 1,
          ),
        );
      }
      return false;
    }
    if (isClosed) return result is Success<T>;
    switch (result) {
      case Success<T>(:final data):
        emit(
          state.copyWith(
            clearBusy: true,
            clearError: true,
            lastSuccess: action,
            successRevision: state.successRevision + 1,
          ),
        );
        onSuccess?.call(data);
        return true;
      case Failure<T>(:final error):
        final mapped = DomainError.from(error);
        emit(
          state.copyWith(
            clearBusy: true,
            error: mapped,
            failedAction: action,
            errorRevision: state.errorRevision + 1,
          ),
        );
        onError?.call(mapped);
        // The appointment moved on (or is on hold): show its real state.
        if (mapped.shouldRefresh) _publish(appointmentId);
        return false;
    }
  }

  void _showCode(MeetupCode code) {
    _codeExpiry?.cancel();
    final expiresAt = code.expiresAt;
    if (expiresAt != null) {
      final left = expiresAt.difference(_clock());
      if (left <= Duration.zero) {
        clearMeetupCode();
        return;
      }
      _codeExpiry = Timer(left, clearMeetupCode);
    }
    emit(state.copyWith(meetupCode: code));
  }

  void _publish(
    String appointmentId, {
    bool money = false,
    List<RefreshTopic> extra = const [],
  }) {
    _bus?.publishAll([
      RefreshTopic.appointments(appointmentId),
      RefreshTopic.appointmentDetail(appointmentId),
      if (money) ...const [
        RefreshTopic.wallet(),
        RefreshTopic.earnings(),
        RefreshTopic.dashboard(),
      ],
      ...extra,
    ]);
  }
}

/// `report-issue` types.
abstract final class IssueType {
  static const serviceIssue = 'service_issue';
  static const safetyConcern = 'safety_concern';
}

/// `new_date` for a reschedule: `Y-m-d`.
String formatRescheduleDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

/// `new_time` for a reschedule: PHP `g:i A`, e.g. `9:05 AM`, `2:30 PM`
/// (independent of the device locale).
String formatRescheduleTime(TimeOfDay time) {
  final hour12 = time.hourOfPeriod == 0 ? 12 : time.hourOfPeriod;
  final minute = time.minute.toString().padLeft(2, '0');
  final period = time.period == DayPeriod.am ? 'AM' : 'PM';
  return '$hour12:$minute $period';
}
