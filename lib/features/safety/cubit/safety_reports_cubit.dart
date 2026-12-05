import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/utils/base/process_state.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';
import 'package:snip_fair/features/safety/data/safety_repository.dart';

/// The reporter's own reports (`GET /safety/reports`). Refreshes on
/// `safety_case` pushes (any [RefreshKind.safety] topic).
class SafetyReportsCubit
    extends Cubit<ProcessState<List<SafetyReportSummary>>> {
  SafetyReportsCubit(this._repository, {AppRefreshBus? refreshBus})
      : super(const ProcessState.init(null)) {
    _refresh = CoalescedRefresh(() => load(silent: true));
    _sub = (refreshBus ?? registeredRefreshBus)
        ?.on({RefreshKind.safety}).listen((_) => _refresh.request());
  }

  final SafetyRepository _repository;
  late final CoalescedRefresh _refresh;
  StreamSubscription<RefreshTopic>? _sub;

  Future<void> load({bool silent = false}) async {
    if (!silent || state.data == null) emit(ProcessState.loading(state.data));
    final result = await _repository.getReports();
    if (isClosed) return;
    result.when(
      success: (reports) => emit(ProcessState.success(reports)),
      failure: (error) => emit(ProcessState.error(error, state.data)),
    );
  }

  @override
  Future<void> close() async {
    _refresh.dispose();
    await _sub?.cancel();
    return super.close();
  }
}

/// One report (`GET /safety/reports/{reference}`).
class SafetyReportDetailCubit extends Cubit<ProcessState<SafetyReportDetail>> {
  SafetyReportDetailCubit(
    this._repository, {
    required this.reference,
    AppRefreshBus? refreshBus,
  }) : super(const ProcessState.init(null)) {
    _refresh = CoalescedRefresh(() => load(silent: true));
    _sub = (refreshBus ?? registeredRefreshBus)
        ?.on({RefreshKind.safety}).listen((_) => _refresh.request());
  }

  final SafetyRepository _repository;
  final String reference;
  late final CoalescedRefresh _refresh;
  StreamSubscription<RefreshTopic>? _sub;

  Future<void> load({bool silent = false}) async {
    if (!silent || state.data == null) emit(ProcessState.loading(state.data));
    final result = await _repository.getReport(reference);
    if (isClosed) return;
    result.when(
      success: (report) => emit(ProcessState.success(report)),
      failure: (error) => emit(ProcessState.error(error, state.data)),
    );
  }

  @override
  Future<void> close() async {
    _refresh.dispose();
    await _sub?.cancel();
    return super.close();
  }
}
