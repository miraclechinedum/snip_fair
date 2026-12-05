import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:injectable/injectable.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/utils/pagination_data.dart';
import 'package:snip_fair/core/utils/base/process_state.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/notifications_list/notification_datum.dart';

part 'notifications_state.dart';

@Injectable()
class NotificationsCubit extends Cubit<NotificationsState> {
  NotificationsCubit(
    this._profileRepository, {
    AppRefreshBus? refreshBus,
    SessionStatusHolder? sessionStatus,
  }) : super(NotificationsState.initial()) {
    // Every push publishes the notifications topic (push contract §5), as do
    // login and resume.
    _refresh = CoalescedRefresh(() async {
      if (isClosed) return;
      final session = sessionStatus ?? registeredSessionStatus;
      if (session != null && !session.isAuthenticated) return;
      await Future.wait([
        fetchNotifications(isInitial: true),
        fetchUnreadCount(),
      ]);
    });
    _refreshSub = (refreshBus ?? registeredRefreshBus)
        ?.on(const {RefreshKind.notifications})
        .listen((_) => _refresh.request());
  }

  final ProfileRepository _profileRepository;
  late final CoalescedRefresh _refresh;
  StreamSubscription<RefreshTopic>? _refreshSub;

  /// Bumped by every first-page fetch so an older response (or a load-more
  /// overtaken by a refresh) never overwrites newer data.
  int _generation = 0;

  @override
  Future<void> close() async {
    await _refreshSub?.cancel();
    _refresh.dispose();
    return super.close();
  }

  /// Bumped by sign-out and every count fetch, so a late answer is dropped.
  int _countGeneration = 0;

  /// The bell badge: the server's count once known, else the loaded list's.
  int get unreadCount =>
      state.unreadCount ??
      (state.notificationsListState.data ?? const <NotificationDatum>[])
          .where((n) => n.isRead == false)
          .length;

  /// Asks for a refresh (coalesced with any other in flight).
  void refresh() => _refresh.request();

  /// The authoritative unread count. A failure keeps the last value.
  Future<void> fetchUnreadCount() async {
    final generation = ++_countGeneration;
    final result = await _profileRepository.getUnreadNotificationsCount();
    if (isClosed || generation != _countGeneration) return;
    result.when(
      success: (count) => emit(state.copyWith(unreadCount: count)),
      failure: (_) {},
    );
  }

  Future<void> fetchNotifications({bool isInitial = false}) async {
    if (isInitial) {
      _generation++;
      // Keep the previous list while refreshing so the bell badge (and the
      // list) never blanks during a refresh.
      emit(
        state.copyWith(
          notificationsListState:
              ProcessState.loading(state.notificationsListState.data),
        ),
      );
    } else {
      emit(
        state.copyWith(
          paginationData: PaginationData(
            isLoadingMore: true,
            nextPageCursor: state.paginationData.nextPageCursor,
            prevPageCursor: state.paginationData.prevPageCursor,
          ),
        ),
      );
    }
    final generation = _generation;

    final result = await _profileRepository.getNotifications(
      page: isInitial ? null : state.paginationData.nextPageCursor,
      perPage: 15,
    );
    if (isClosed || generation != _generation) return;

    result.when(
      success: (data) {
        final notifications = data.data ?? [];
        final updatedList = isInitial
            ? notifications
            : [
                ...?state.notificationsListState.data,
                ...notifications,
              ];

        final updatedPaginationData = PaginationData(
          nextPageCursor: data.nextCursor,
          prevPageCursor: data.prevCursor,
          hasReachedMax: data.nextCursor == null,
        );

        emit(
          state.copyWith(
            notificationsListState: ProcessState.success(updatedList),
            paginationData: updatedPaginationData,
          ),
        );
      },
      failure: (error) {
        emit(
          state.copyWith(
            notificationsListState:
                ProcessState.error(error, state.notificationsListState.data),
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

  void onLogout() {
    _generation++;
    _countGeneration++;
    emit(NotificationsState.initial());
  }

  List<NotificationDatum> _withRead(
    List<NotificationDatum> items,
    bool Function(NotificationDatum) match,
  ) =>
      [
        for (final n in items)
          match(n) && n.isRead != true
              ? (NotificationDatum.fromJson(n.toJson())..isRead = true)
              : n,
      ];

  /// Marks [id] read: the list and the badge update at once, the server
  /// confirms, and the count is re-read so it never drifts. A failure puts
  /// the item back to unread.
  Future<void> markNotificationAsRead(int id) async {
    final before = state;
    final items = before.notificationsListState.data;
    final target = items?.where((n) => n.id == id).firstOrNull;
    if (target?.isRead ?? false) return;
    if (items != null) {
      emit(
        before.copyWith(
          notificationsListState: before.notificationsListState.isLoading
              ? ProcessState.loading(_withRead(items, (n) => n.id == id))
              : ProcessState.success(_withRead(items, (n) => n.id == id)),
          unreadCount: before.unreadCount == null
              ? null
              : (before.unreadCount! - 1).clamp(0, 1 << 31),
        ),
      );
    }
    final response =
        await _profileRepository.markNotificationAsRead(id.toString());
    if (isClosed) return;
    await response.when(
      success: (_) => fetchUnreadCount(),
      failure: (_) async {
        if (state.notificationsListState.data != null && items != null) {
          emit(
            state.copyWith(
              notificationsListState: ProcessState.success(items),
              unreadCount: before.unreadCount,
            ),
          );
        }
      },
    );
  }

  /// Marks every notification read. Returns whether the server accepted it.
  Future<bool> markAllAsRead() async {
    final before = state;
    final items = before.notificationsListState.data;
    if (items != null) {
      emit(
        before.copyWith(
          notificationsListState: ProcessState.success(_withRead(items, (_) => true)),
          unreadCount: 0,
        ),
      );
    }
    final response = await _profileRepository.markAllNotificationsAsRead();
    if (isClosed) return false;
    return response.when(
      success: (_) {
        unawaited(fetchUnreadCount());
        return true;
      },
      failure: (_) {
        emit(before);
        return false;
      },
    );
  }
}
