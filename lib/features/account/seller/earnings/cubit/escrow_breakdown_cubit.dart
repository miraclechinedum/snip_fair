import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/stylist_escrow/escrow_breakdown.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/utils/base/process_state.dart';

part 'escrow_breakdown_state.dart';

/// Not @Injectable — the DI container is build_runner-generated and we avoid
/// regenerating it. The screen constructs this directly via
/// `EscrowBreakdownCubit(getIt<ProfileRepository>())`.
///
/// While the screen is open, a change that moves escrow money refetches it in
/// the background, coalesced: earnings (completed / cancelled / paid /
/// expired bookings, wallet events), dashboard (an approval creates the
/// escrow) and disputes (a resolution releases or refunds it).
class EscrowBreakdownCubit extends Cubit<EscrowBreakdownState> {
  EscrowBreakdownCubit(
    this._profileRepository, {
    AppRefreshBus? refreshBus,
  }) : super(EscrowBreakdownState.initial()) {
    _refresh = CoalescedRefresh(() => fetch(silent: true));
    _refreshSub = (refreshBus ?? registeredRefreshBus)
        ?.on(refreshKinds)
        .listen((_) => _refresh.request());
  }

  static const refreshKinds = {
    RefreshKind.earnings,
    RefreshKind.dashboard,
    RefreshKind.disputes,
  };

  final ProfileRepository _profileRepository;
  late final CoalescedRefresh _refresh;
  StreamSubscription<RefreshTopic>? _refreshSub;

  /// Bumped by every fetch; an older response is dropped.
  int _generation = 0;

  /// [silent]: a background refresh keeps the breakdown on screen and keeps
  /// it as it was if the refresh fails.
  Future<void> fetch({bool silent = false}) async {
    final generation = ++_generation;
    final previous = state.escrowState.data;
    if (!silent || previous == null) {
      emit(
        state.copyWith(
          escrowState: ProcessState<EscrowBreakdown>.loading(previous),
        ),
      );
    }
    final result = await _profileRepository.getStylistEscrowBreakdown();
    if (isClosed || generation != _generation) return;
    result.when(
      success: (data) =>
          emit(state.copyWith(escrowState: ProcessState.success(data))),
      failure: (error) {
        if (silent && previous != null) return;
        emit(
          state.copyWith(
            escrowState: ProcessState<EscrowBreakdown>.error(error, previous),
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
}
