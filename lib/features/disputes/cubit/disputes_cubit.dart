import 'package:snip_fair/core/errors/domain_error.dart';
import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:injectable/injectable.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/dispute_list/dispute.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';

part 'disputes_state.dart';

/// Route-scoped (the disputes screen). While it is open, a dispute push
/// (FCM or realtime) refetches the list in the background, coalesced.
@Injectable()
class DisputesCubit extends Cubit<DisputesState> {
  DisputesCubit(
    this._profileRepository, {
    AppRefreshBus? refreshBus,
  }) : super(const DisputesState.initial()) {
    _refresh = CoalescedRefresh(() => fetchDisputes(silent: true));
    _refreshSub = (refreshBus ?? registeredRefreshBus)
        ?.on(const {RefreshKind.disputes})
        .listen((_) => _refresh.request());
  }

  final ProfileRepository _profileRepository;
  late final CoalescedRefresh _refresh;
  StreamSubscription<RefreshTopic>? _refreshSub;

  /// Bumped by every fetch; an older response is dropped.
  int _generation = 0;

  /// [silent]: a background refresh keeps the list on screen (no spinner)
  /// and keeps it as it was if the refresh fails.
  Future<void> fetchDisputes({bool silent = false}) async {
    final generation = ++_generation;
    if (!silent) emit(state.copyWith(isLoading: true));
    final result = await _profileRepository.getDisputes();
    if (isClosed || generation != _generation) return;
    result.when(
      success: (data) {
        emit(
          state.copyWith(
            disputes: data.data ?? [],
            isLoading: false,
            clearError: true,
          ),
        );
      },
      failure: (error) {
        if (silent) return;
        emit(
          state.copyWith(
            isLoading: false,
            errorMessage:
                DomainError.from(error, fallback: 'An unknown error occurred').message,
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
