part of 'notifications_cubit.dart';

class NotificationsState extends Equatable {
  factory NotificationsState.initial() {
    return const NotificationsState._(
      notificationsListState: ProcessState.init(null),
      paginationData: PaginationData(),
    );
  }

  const NotificationsState._({
    required this.notificationsListState,
    required this.paginationData,
    this.unreadCount,
  });

  final ProcessState<List<NotificationDatum>> notificationsListState;
  final PaginationData paginationData;

  /// The server's unread count (GET /user/notifications/unread-count): the
  /// one source for the bell badge. Null until first loaded.
  final int? unreadCount;

  @override
  List<Object?> get props => [
        notificationsListState,
        paginationData,
        unreadCount,
      ];

  NotificationsState copyWith({
    ProcessState<List<NotificationDatum>>? notificationsListState,
    PaginationData? paginationData,
    int? unreadCount,
  }) {
    return NotificationsState._(
      notificationsListState:
          notificationsListState ?? this.notificationsListState,
      paginationData: paginationData ?? this.paginationData,
      unreadCount: unreadCount ?? this.unreadCount,
    );
  }
}
