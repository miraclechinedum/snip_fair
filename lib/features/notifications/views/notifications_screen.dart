import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:snip_fair/core/utils/utils.dart';
import 'package:snip_fair/core/routing/routes.gr.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/presentation/widgets/app_text.dart';
import 'package:very_good_infinite_list/very_good_infinite_list.dart';
import 'package:snip_fair/core/presentation/widgets/custom_appbar.dart';
import 'package:snip_fair/core/presentation/widgets/list_load_error.dart';
import 'package:snip_fair/core/presentation/widgets/buttons/custom_button.dart';
import 'package:snip_fair/core/presentation/widgets/support_webview_widget.dart';
import 'package:snip_fair/features/conversations/cubit/conversations_cubit.dart';
import 'package:snip_fair/features/notifications/notification_destination.dart';
import 'package:snip_fair/features/notifications/cubit/notifications_cubit.dart';
import 'package:snip_fair/core/domain/entities/notifications_list/notification_datum.dart';
import 'package:snip_fair/core/domain/entities/chat_conversations_list/chat_conversation.dart';

@RoutePage()
class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: CustomAppBar(
        title: 'Notifications',
        actions: [
          BlocBuilder<NotificationsCubit, NotificationsState>(
            buildWhen: (p, c) => p.unreadCount != c.unreadCount,
            builder: (context, _) {
              final cubit = context.read<NotificationsCubit>();
              if (cubit.unreadCount == 0) return const SizedBox.shrink();
              return TextButton(
                key: const ValueKey('notifications-mark-all-read'),
                onPressed: () async {
                  final ok = await cubit.markAllAsRead();
                  if (!ok && context.mounted) {
                    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                      const SnackBar(
                        content: Text("Couldn't mark them as read. Try again."),
                      ),
                    );
                  }
                },
                child: const Text('Mark all as read'),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            final cubit = context.read<NotificationsCubit>();
            await Future.wait([
              cubit.fetchNotifications(isInitial: true),
              cubit.fetchUnreadCount(),
            ]);
          },
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height -
                    AppBar().preferredSize.height -
                    MediaQuery.of(context).padding.top, // E
              ),
              child: BlocBuilder<NotificationsCubit, NotificationsState>(
                builder: (context, state) {
                  // A refresh keeps the list on screen (no blank spinner,
                  // no lost scroll position); the spinner is for a first load.
                  if (state.notificationsListState.isLoading &&
                      state.notificationsListState.data == null) {
                    return const SizedBox(
                      height: 400,
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  final listState = state.notificationsListState;
                  final notifications = listState.data ?? [];
                  // A failed first load is not "no notifications": say so
                  // and offer a retry (pull-to-refresh also works).
                  if (listState.hasError && notifications.isEmpty) {
                    return ListLoadError(
                      key: const Key('notifications_load_error'),
                      title: "Couldn't load your notifications",
                      error: listState.error,
                      // The screen's own scroll view carries the refresh.
                      scrollable: false,
                      onRetry: () {
                        final cubit = context.read<NotificationsCubit>();
                        cubit
                          ..fetchNotifications(isInitial: true)
                          ..fetchUnreadCount();
                      },
                    );
                  }
                  if (notifications.isEmpty) {
                    return const Center(child: Text('No Notifications Items'));
                  }

                  return SafeArea(
                    child: InfiniteList(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.only(
                        left: 16,
                        right: 16,
                        top: 12,
                        bottom: 100,
                      ),
                      onFetchData: () async {
                        await context
                            .read<NotificationsCubit>()
                            .fetchNotifications();
                      },
                      isLoading: state.paginationData.isLoadingMore,
                      shrinkWrap: true,
                      hasReachedMax: state.paginationData.hasReachedMax,
                      itemBuilder: (context, index) {
                        final notification = notifications[index];
                        return NotificationTile(
                          key: ValueKey('notification-${notification.id}'),
                          notification: notification,
                        );
                      },
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemCount: notifications.length,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class NotificationTile extends StatefulWidget {
  const NotificationTile({
    required this.notification,
    super.key,
  });

  final NotificationDatum notification;

  @override
  State<NotificationTile> createState() => _NotificationTileState();
}

class _NotificationTileState extends State<NotificationTile> {
  /// From the cubit's list (updated at once by markNotificationAsRead), so
  /// the tile, the list and the badge never disagree.
  bool get _isRead => widget.notification.isRead ?? false;

  void _markAsRead() {
    final id = widget.notification.id;
    if (!_isRead && id != null) {
      context.read<NotificationsCubit>().markNotificationAsRead(id);
    }
  }

  void _showNotificationDialog() {
    _markAsRead();
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12.r),
        ),
        title: AppText(
          text: widget.notification.title ?? 'Notification',
          fontSize: 16.sp,
          fontWeight: FontWeight.w600,
        ),
        content: AppText(
          text: widget.notification.description ?? 'No details available',
          fontSize: 14.sp,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const AppText(
              text: 'Cancel',
            ),
          ),
          CustomButton(
            onPressed: () {
              Navigator.of(context).pop();
              _navigateToNotificationDestination();
            },
            title: 'View',
          ),
        ],
      ),
    );
  }

  /// Routes into a specific chat thread.
  ///
  /// Enriches the route with the conversation's `recipient` / `initiator`
  /// when the conversations cubit already has that row cached, so the chat
  /// screen renders the other party's name (and, for a stylist, the Request
  /// Payment action) instead of a bare "Chat" header.
  void _openConversation(String conversationId) {
    final currentUserId = context.read<AppCubit>().state.user.id?.toString();
    if (currentUserId == null) {
      context.router.push(ConversationListRoute());
      return;
    }

    final conversationsCubit = context.read<ConversationsCubit>();
    ChatConversation? match;
    for (final c in conversationsCubit.state.conversationsState.data ??
        const <ChatConversation>[]) {
      if (c.id?.toString() == conversationId) {
        match = c;
        break;
      }
    }

    // The chat screen starts (and stops) its own message polling.
    context.router.push(
      ConvesationChatRoute(
        conversationId: conversationId,
        currentUserId: currentUserId,
        recipient: match?.recipient,
        initiator: match?.initiator,
      ),
    );
  }

  void _navigateToNotificationDestination() {
    final isStylist = context.read<AppCubit>().state.isStylist;
    final destination = resolveNotificationDestination(
      type: widget.notification.type,
      typeIdentifier: widget.notification.typeIdentifier,
    );

    switch (destination.kind) {
      case NotificationDestinationKind.profile:
        context.router.push(
          isStylist
              ? const SellerProfileManagementRoute()
              : const CustomerProfileMgtRoute(),
        );

      case NotificationDestinationKind.appointment:
        final appointmentId = destination.id!;
        context.router.push(
          isStylist
              ? SellerAppointmentDetailsRoute(appointmentId: appointmentId)
              : UpdateCreateAppointmentRoute(appointmentId: appointmentId),
        );

      case NotificationDestinationKind.wallet:
        context.router.push(
          isStylist ? const SellerEarningRoute() : const CustomerWalletRoute(),
        );

      case NotificationDestinationKind.conversation:
        _openConversation(destination.conversationId!);

      case NotificationDestinationKind.conversationList:
        context.router.push(ConversationListRoute());

      case NotificationDestinationKind.dispute:
        context.router.pushWidget(
          const SupportWebViewWidget(title: 'Disputes', webPath: 'disputes'),
        );

      case NotificationDestinationKind.none:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      tileColor: Colors.white,
      onTap: _showNotificationDialog,
      title: AppText(
        text: widget.notification.title ?? 'No Title',
        fontSize: 14.sp,
        fontWeight: FontWeight.w600,
      ),
      subtitle: AppText(
        text: widget.notification.description ?? 'No Message',
        maxLines: 2,
        color: Colors.grey,
      ),
      trailing: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          AppText(
            text: widget.notification.createdAt.toTimeAgo(),
            fontSize: 12,
            color: Colors.grey,
          ),
          8.verticalSpace,
          if (!_isRead)
            const CircleAvatar(
              radius: 5,
              backgroundColor: Colors.red,
            ),
        ],
      ),
    );
  }
}
