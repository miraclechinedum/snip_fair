import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:injectable/injectable.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/dispute_list/dispute.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';

part 'disputes_state.dart';

/// Route-scoped (the disputes screen). While it is open, a dispute push
/// (FCM or realtime) refetches the list in the background, coalesced.
///
/// The list is small per user, so every page is loaded: search and the
/// status / priority filters then work over all of the user's disputes
/// (the API itself takes no filter parameters).
@Injectable()
class DisputesCubit extends Cubit<DisputesState> {
  DisputesCubit(
    this._profileRepository, {
    AppRefreshBus? refreshBus,
  }) : super(const DisputesState.initial()) {
    _refresh = CoalescedRefresh(() => fetchDisputes(silent: true));
    _refreshSub = (refreshBus ?? registeredRefreshBus)
        ?.on(const {RefreshKind.disputes}).listen((_) => _refresh.request());
  }

  /// The server's maximum page size.
  static const pageSize = 50;

  /// Safety bound on pages per fetch (a broken cursor never loops forever).
  static const maxPages = 20;

  final ProfileRepository _profileRepository;
  late final CoalescedRefresh _refresh;
  StreamSubscription<RefreshTopic>? _refreshSub;

  /// Bumped by every fetch; an older response is dropped.
  int _generation = 0;

  /// [silent]: a background refresh keeps the list on screen (no spinner)
  /// and keeps it as it was if the refresh fails.
  Future<void> fetchDisputes({bool silent = false}) async {
    final generation = ++_generation;
    if (!silent) emit(state.copyWith(isLoading: true, clearError: true));

    final disputes = <Dispute>[];
    String? cursor;
    for (var page = 0; page < maxPages; page++) {
      final result = await _profileRepository.getDisputes(
        cursor: cursor,
        perPage: pageSize,
      );
      if (isClosed || generation != _generation) return;
      switch (result) {
        case Success(:final data):
          disputes.addAll(data.data ?? const <Dispute>[]);
          final next = data.nextCursor?.toString();
          cursor =
              (next == null || next.isEmpty || next == cursor) ? null : next;
        case Failure(:final error):
          if (silent) return;
          emit(
            state.copyWith(
              isLoading: false,
              hasLoaded: true,
              errorMessage: DomainError.from(
                error,
                fallback: "We couldn't load your disputes. Please check your "
                    'connection and try again.',
              ).message,
            ),
          );
          return;
      }
      if (cursor == null) break;
    }

    emit(
      state.copyWith(
        disputes: disputes,
        isLoading: false,
        hasLoaded: true,
        clearError: true,
      ),
    );
  }

  void search(String query) => emit(state.copyWith(query: query));

  /// [status] null = all statuses.
  void filterStatus(String? status) =>
      emit(state.copyWith(status: status, clearStatus: status == null));

  /// [priority] null = all priorities.
  void filterPriority(String? priority) => emit(
        state.copyWith(priority: priority, clearPriority: priority == null),
      );

  void clearFilters() => emit(
        state.copyWith(query: '', clearStatus: true, clearPriority: true),
      );

  @override
  Future<void> close() async {
    await _refreshSub?.cancel();
    _refresh.dispose();
    return super.close();
  }
}
