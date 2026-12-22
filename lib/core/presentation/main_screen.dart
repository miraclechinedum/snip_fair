import 'dart:async';
import 'dart:developer';
import 'package:flutter_svg/svg.dart';
import 'package:iconsax/iconsax.dart';
import 'package:flutter/material.dart';
import 'package:auto_route/auto_route.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/core/services/stylist_activity_reporter.dart';
import 'package:snip_fair/gen/assets.gen.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/routing/routes.dart';
import 'package:snip_fair/core/utils/app_helper.dart';
import 'package:snip_fair/core/routing/routes.gr.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:snip_fair/core/services/analytics_service.dart';
import 'package:snip_fair/core/services/location_service.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/presentation/theme/app_colors.dart';
import 'package:snip_fair/core/presentation/widgets/app_text.dart';
import 'package:snip_fair/core/services/notification_service.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/app_refresh_coordinator.dart';
import 'package:snip_fair/core/services/push_contract.dart';
import 'package:snip_fair/core/domain/entities/chat_conversations_list/chat_conversation.dart';
import 'package:snip_fair/features/appointments/customer_appointments/cubit/customer_appointments_cubit.dart';
import 'package:snip_fair/features/appointments/stylist_appointments/cubit/seller_appoint_mgt_cubit.dart';
import 'package:snip_fair/core/presentation/theme/app_textstyle.dart';
import 'package:snip_fair/core/presentation/widgets/buttons/buttons.dart';
import 'package:snip_fair/features/conversations/cubit/conversations_cubit.dart';
import 'package:snip_fair/features/appointments/update_create_appointment/data/booking_attempt_reconciler.dart';
import 'package:snip_fair/features/appointments/update_create_appointment/data/card_tip_recovery.dart';
import 'package:snip_fair/features/appointments/update_create_appointment/widgets/tip_payment.dart';
import 'package:snip_fair/features/account/seller/profile_management/cubit/seller_profile_mgt_cubit.dart';
import 'package:snip_fair/features/notifications/cubit/notifications_cubit.dart';
import 'package:snip_fair/features/safety/views/safety_reports_screen.dart';

@RoutePage()
class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> with WidgetsBindingObserver {
  final locationService = getIt<LocationService>();
  final notificationService = NotificationService.instance;
  StreamSubscription<Map<String, dynamic>>? _chatNotifSub;
  StreamSubscription<CardTipCheck>? _tipRecoverySub;
  StreamSubscription<void>? _sessionExpirySub;

  /// The app-wide cubit, captured so `dispose` never reads the context (and
  /// never builds a throwaway instance with `getIt`).
  late final ConversationsCubit _conversationsCubit;

  @override
  void initState() {
    super.initState();
    _conversationsCubit = context.read<ConversationsCubit>();
    WidgetsBinding.instance.addObserver(this);
    _checkLocationPermission();
    // After the first frame, so a replayed cold-start tap navigates on top
    // of a built MainScreen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      NotificationService.instance.setTapHandler(_handleNotificationTap);
      _reportForegroundActivity();
    });
    _setupInAppChatToast();
    _requestPushPermissionWhenSignedIn();
    _maybeRequestTrackingConsentPostOnboarding();
    // A 401 anywhere: the same full sign-out as the Log out button.
    _sessionExpirySub = registeredSessionStatus?.expired.listen((_) {
      if (mounted) unawaited(context.read<AppCubit>().onLogout());
    });
    // Start polling the conversations list so the unread badge on the message
    // icon updates in real time without needing a push. Works on simulator.
    // Pauses/resumes on lifecycle transitions in didChangeAppLifecycleState.
    _startChatBadgePollingIfAuthed();
    // Card tips recovered at start-up or on resume (the app may have been
    // closed during checkout) are announced here; a booking screen that ran
    // its own check announces it itself.
    _tipRecoverySub = getIt<CardTipRecovery>().events.listen((check) {
      if (!mounted || check.source != null) return;
      final phase = TipOutcomePresenter.phaseFor(check.verdict);
      if (phase == null) return;
      TipOutcomePresenter.present(
        context,
        phase: phase,
        message: check.message,
      );
    });
  }

  void _startChatBadgePollingIfAuthed() {
    if (!mounted) return;
    final authed =
        context.read<AppCubit>().state.status == AuthStatus.authenticated;
    if (!authed) return;
    context.read<ConversationsCubit>().startPollingConversations();
    _resumePaymentAttempts();
  }

  /// Restores (first time) or re-checks the signed-in customer's unresolved
  /// payment request card payments. Never starts a checkout.
  void _resumePaymentAttempts() {
    final appState = context.read<AppCubit>().state;
    final userId = appState.user.id;
    if (appState.status != AuthStatus.authenticated || userId == null) return;
    unawaited(
      context
          .read<ConversationsCubit>()
          .restorePaymentAttempts(ownerId: userId.toString()),
    );
    // The customer's unresolved card tips: loaded once, checked once per
    // start-up / resume. Never starts a checkout.
    if (appState.isCustomer) {
      unawaited(getIt<CardTipRecovery>().restore(ownerId: userId.toString()));
      // A booking sent before the app was closed may have been made without
      // the app seeing the answer: refresh the list so it shows.
      unawaited(_refreshIfBookingUnresolved(userId.toString()));
    }
  }

  /// Reconciles the customer's unresolved bookings with the server (never
  /// books): a confirmed one is resolved and the lists refreshed so it
  /// shows. Stops without resolving anything if they sign out meanwhile.
  Future<void> _refreshIfBookingUnresolved(String userId) async {
    final session = registeredSessionStatus?.sessionEpoch;
    final summary = await _bookingReconciler.reconcile(
      userId,
      stillCurrent: () =>
          registeredSessionStatus?.userId == userId &&
          registeredSessionStatus?.sessionEpoch == session,
    );
    if (summary.unresolved == 0) return;
    publishRefresh([
      const RefreshTopic.appointments(),
      if (summary.booked > 0) const RefreshTopic.wallet(),
    ]);
  }

  static final _bookingReconciler =
      BookingAttemptReconciler(getIt<AppointmentRepository>());

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycleState) {
    super.didChangeAppLifecycleState(lifecycleState);
    if (!mounted) return;
    final authed =
        context.read<AppCubit>().state.status == AuthStatus.authenticated;
    if (!authed) return;

    if (lifecycleState == AppLifecycleState.resumed) {
      // Appointments, notifications (bell badge) and wallet/earnings — at
      // most once per 30 s however often the app is backgrounded.
      getIt<AppRefreshCoordinator>().onResume();
      // Chat badge: resume polling. startPollingConversations does an
      // immediate silent fetch, so the badge refreshes right away and then
      // continues ticking every 15 s while foregrounded. An open chat
      // restarts its own message poll.
      context.read<ConversationsCubit>()
        ..startPollingConversations()
        ..resumeMessagePolling();
      // A card payment left pending/unknown (e.g. the app was backgrounded
      // during checkout) is checked again — never charged again.
      _resumePaymentAttempts();
      // Distances are measured from where the user is now: send the current
      // position (bounded, throttled, never prompting).
      unawaited(locationService.refreshLocation());
      // Stylists: pick up activation changes (e.g. approval) on return.
      if (context.read<AppCubit>().state.isStylist) {
        context.read<SellerProfileMgtCubit>().getProfileDetails(true);
      }
      _reportForegroundActivity();
    } else {
      // Any non-resumed state (paused / inactive / hidden / detached) —
      // pause the polling loop to save battery / data. If a push arrives
      // while backgrounded, the OS still wakes the app for its handler.
      context.read<ConversationsCubit>()
        ..stopPollingConversations()
        ..pauseMessagePolling()
        ..pausePaymentStatusPolling();
    }
  }

  /// Stylists: genuine foreground use for the 30-day inactivity rule (only
  /// while resumed, at most hourly; see [StylistActivityReporter]).
  void _reportForegroundActivity() {
    final appState = context.read<AppCubit>().state;
    unawaited(
      StylistActivityReporter.shared().onForeground(
        isStylist:
            appState.status == AuthStatus.authenticated && appState.isStylist,
        lifecycle: WidgetsBinding.instance.lifecycleState,
        userKey: '${appState.user.id ?? appState.user.email ?? 'stylist'}',
      ),
    );
  }

  /// The push permission prompt (iOS; Android 13+): asked here, once a
  /// signed-in user reaches the main screen — never at start-up or for
  /// guests. Once granted, the FCM token is registered for this user.
  void _requestPushPermissionWhenSignedIn() {
    final done = Completer<void>();
    _pushPermissionAsked = done.future;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (!mounted) return;
        final appCubit = context.read<AppCubit>();
        if (appCubit.state.status != AuthStatus.authenticated) return;
        await appCubit.enablePushNotifications();
      } finally {
        done.complete();
      }
    });
  }

  /// Completes once the push permission prompt is answered (or skipped),
  /// so the ATT prompt never collides with it.
  Future<void> _pushPermissionAsked = Future<void>.value();

  /// Fires the iOS ATT prompt only for users who have completed onboarding
  /// (i.e. are authenticated), and only after a short delay so they see
  /// actual app value (Explore content, stylist cards) before the system
  /// prompt appears — this improves opt-in rate meaningfully.
  ///
  /// Guests are skipped. iOS handles idempotency: after the first answer,
  /// subsequent calls become no-ops for the prompt itself, but the wrapper
  /// still syncs the advertiser-id flag with the current authorization
  /// status. Android is a no-op.
  void _maybeRequestTrackingConsentPostOnboarding() {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final appState = context.read<AppCubit>().state;
      if (appState.status != AuthStatus.authenticated) return;
      await _pushPermissionAsked;
      await Future<void>.delayed(const Duration(seconds: 3));
      if (!mounted) return;
      await AnalyticsService.instance.requestTrackingConsentIfNeeded();
    });
  }

  /// Navigation for a tapped push. Returns false — keeping the tap pending
  /// in NotificationService — while the session is not authenticated or
  /// this screen is gone.
  bool _handleNotificationTap(Map<String, dynamic> data) {
    if (!mounted) return false;
    final state = context.read<AppCubit>().state;
    if (state.status != AuthStatus.authenticated) {
      log('Notification tap kept until the session is authenticated');
      return false;
    }
    final appRouter = getIt<AppRouter>();
    final currentUserId = state.user.id?.toString();
    final destination = resolvePushDestination(data);
    log('Notification tapped: ${destination.kind.name}');

    switch (destination.kind) {
      case PushDestinationKind.conversation:
        if (currentUserId == null) {
          appRouter.push(ConversationListRoute());
          return true;
        }
        final conversationId = destination.id!;
        ChatConversation? match;
        for (final c in context
                .read<ConversationsCubit>()
                .state
                .conversationsState
                .data ??
            const <ChatConversation>[]) {
          if (c.id?.toString() == conversationId) {
            match = c;
            break;
          }
        }
        appRouter.push(
          ConvesationChatRoute(
            conversationId: conversationId,
            currentUserId: currentUserId,
            recipient: match?.recipient,
            initiator: match?.initiator,
          ),
        );
      case PushDestinationKind.conversationList:
        appRouter.push(ConversationListRoute());
      case PushDestinationKind.appointment:
        final appointmentId = destination.id!;
        appRouter.push(
          state.isStylist
              ? SellerAppointmentDetailsRoute(appointmentId: appointmentId)
              : UpdateCreateAppointmentRoute(appointmentId: appointmentId),
        );
      case PushDestinationKind.appointmentList:
        if (state.isStylist) {
          context.read<SellerAppointMgtCubit>().getCalendarAppointment();
          appRouter.push(const SellerAppointmentsCalendarRoute());
        } else {
          context.read<CustomerAppointmentsCubit>().getCalendarAppointment();
          appRouter.push(const CustomerAppointmentsCalendarRoute());
        }
      case PushDestinationKind.wallet:
        appRouter.push(
          state.isCustomer
              ? const CustomerWalletRoute()
              : const SellerEarningRoute(),
        );
      case PushDestinationKind.dispute:
        // Native list; details open on the website (one-time session code).
        appRouter.push(const DisputesRoute());
      case PushDestinationKind.profile:
        appRouter.push(
          state.isStylist
              ? const SellerProfileManagementRoute()
              : const CustomerProfileMgtRoute(),
        );
      case PushDestinationKind.home:
        // Stylist approval: the profile refresh already ran (profile
        // topic); land the stylist on the main app.
        if (state.isStylist) appRouter.replaceAll([const MainRoute()]);
      case PushDestinationKind.notifications:
        appRouter.push(const NotificationsRoute());
      case PushDestinationKind.safetyReport:
        appRouter.pushWidget(
          SafetyReportDetailScreen(reference: destination.id!),
        );
      case PushDestinationKind.safetyReports:
        appRouter.pushWidget(const SafetyReportsScreen());
    }
    return true;
  }

  Future<void> _checkLocationPermission() async {
    final appCubit = context.read<AppCubit>();
    final hasPermission = await locationService.checkLocationPermission();
    if (!hasPermission && mounted) {
      var consentGiven = await LocationPermissionBottomSheet.show(
        context,
        subtitle: appCubit.state.isStylist
            ? 'Allow the app to access your device location so we can recommend you to nearby clients.'
            : 'Allow the app to access your device location so we can show nearby stylists and appointments.',
      );
      consentGiven ??= false;
      locationService.sendConsentToUseLocation(consentGiven);
      if (consentGiven) {
        final permissionGranted =
            await locationService.requestLocationPermission();

        if (permissionGranted) {
          locationService.sendLocationUpdateRequest();
        } else {
          unawaited(
            Fluttertoast.showToast(
              msg: 'Location permission is required to show nearby results.',
            ),
          );
        }
      } else {
        unawaited(
          Fluttertoast.showToast(
            msg: 'To get the best experience, please enable location sharing.',
          ),
        );
      }
    } else {
      locationService.sendLocationUpdateRequest();
    }
  }

  /// Shows an in-app SnackBar when a chat-related push arrives while the user
  /// is on any screen other than the chat list / the chat itself (which
  /// already display the new message inline). This is the in-app counterpart
  /// to OS push notifications — needed because OS banners don't show when the
  /// app is in the foreground.
  /// Foreground push types this screen presents in-app (below); the
  /// notification service shows no system banner for them.
  static const _inAppPushTypes = {
    'stylist_approved',
    'safety_checkin',
    'appointment',
    'chat',
    'message',
    'conversation',
  };

  void _setupInAppChatToast() {
    NotificationService.instance.presentsInApp =
        (data) => mounted && _inAppPushTypes.contains(data['type']?.toString());
    _chatNotifSub = NotificationService.instance.updates.listen((data) {
      final type = data['type'] as String?;
      if (!mounted) return;
      // Data-only pushes only refresh; they never interrupt the user.
      if (isSilentPush(data)) return;

      // Stylist approval — celebrate it in-app. The SellerProfileMgtCubit
      // handles the state refresh independently via its own listener, so
      // this is purely UX.
      if (type == 'stylist_approved') {
        if (context.read<AppCubit>().state.isStylist) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(
              content: Text(
                "🎉 You're approved! Your profile is now live for clients.",
                style: TextStyle(color: Colors.white),
              ),
              backgroundColor: AppColors.primaryColor,
              behavior: SnackBarBehavior.floating,
              duration: Duration(seconds: 5),
            ),
          );
        }
        return;
      }

      // New appointment push — show an in-app toast with a "View" action.
      // Skip when the user is already on an appointment screen (they'll see
      // it inline once the list refreshes).
      // A check-in while the appointment is not on screen: a discreet
      // prompt that opens the appointment (its safety panel shows the
      // check-in). The panel itself refreshes from the safety topic.
      if (type == 'safety_checkin') {
        final appointmentId = data['appointment_id']?.toString();
        final router = getIt<AppRouter>();
        final current = router.current.name;
        if (appointmentId == null ||
            appointmentId.isEmpty ||
            current == SellerAppointmentDetailsRoute.name ||
            current == UpdateCreateAppointmentRoute.name) {
          return;
        }
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: const Text(
              'Quick check-in from Snipfair',
              style: TextStyle(color: Colors.white),
            ),
            backgroundColor: AppColors.primaryColor,
            behavior: SnackBarBehavior.floating,
            action: SnackBarAction(
              label: 'Open',
              textColor: Colors.white,
              onPressed: () => _handleNotificationTap(data),
            ),
            duration: const Duration(seconds: 8),
          ),
        );
        return;
      }

      if (type == 'appointment') {
        final appRouterForAppt = getIt<AppRouter>();
        final currentRouteName = appRouterForAppt.current.name;
        if (currentRouteName == AppointementsMainRoute.name ||
            currentRouteName == SellerAppointmentsMainRoute.name ||
            currentRouteName == SellerAppointmentDetailsRoute.name ||
            currentRouteName == UpdateCreateAppointmentRoute.name) {
          return;
        }
        final title = (data['title'] as String?) ?? 'New appointment';
        final body =
            (data['body'] as String?) ?? (data['description'] as String?) ?? '';
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(
              body.isEmpty ? title : '$title: $body',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white),
            ),
            backgroundColor: AppColors.primaryColor,
            behavior: SnackBarBehavior.floating,
            action: SnackBarAction(
              label: 'View',
              textColor: Colors.white,
              onPressed: () {
                appRouterForAppt.push(const NotificationsRoute());
              },
            ),
            duration: const Duration(seconds: 4),
          ),
        );
        return;
      }

      if (type != 'chat' && type != 'message' && type != 'conversation') {
        return;
      }

      final appRouter = getIt<AppRouter>();
      final currentRouteName = appRouter.current.name;
      if (currentRouteName == ConvesationChatRoute.name ||
          currentRouteName == ConversationListRoute.name) {
        return;
      }

      final senderName = (data['title'] as String?) ??
          (data['sender_name'] as String?) ??
          'New message';
      final body = (data['body'] as String?) ?? (data['text'] as String?) ?? '';

      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            body.isEmpty ? senderName : '$senderName: $body',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white),
          ),
          backgroundColor: AppColors.primaryColor,
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'Open',
            textColor: Colors.white,
            onPressed: () {
              if (!mounted) return;
              context.read<ConversationsCubit>().fetchConversations();
              // Prefer routing directly into the specific conversation
              // (type_identifier = conversation id per backend contract).
              // Fall back to the list if the push payload omits it.
              final conversationId = data['type_identifier']?.toString();
              if (conversationId != null && conversationId.isNotEmpty) {
                appRouter.push(
                  ConvesationChatRoute(
                    conversationId: conversationId,
                    currentUserId:
                        context.read<AppCubit>().state.user.id.toString(),
                  ),
                );
              } else {
                appRouter.push(ConversationListRoute());
              }
            },
          ),
          duration: const Duration(seconds: 4),
        ),
      );
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    NotificationService.instance.clearTapHandler(_handleNotificationTap);
    NotificationService.instance.presentsInApp = null;
    _chatNotifSub?.cancel();
    _tipRecoverySub?.cancel();
    _sessionExpirySub?.cancel();
    // Defensive: cubit's onLogout also stops this, but if MainScreen ever
    // unmounts for any other reason, don't leave a timer running.
    _conversationsCubit.stopPollingConversations();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.read<AppCubit>().state;
    return AutoTabsScaffold(
      appBarBuilder: (context, tabsRouter) {
        if (appState.isStylist) {
          if (tabsRouter.activeIndex == 2) {
            return PreferredSize(
              preferredSize: const Size.fromHeight(0),
              child: Container(),
            );
          }
        } else {
          if (tabsRouter.activeIndex == 3) {
            return PreferredSize(
              preferredSize: const Size.fromHeight(0),
              child: Container(),
            );
          }

          if (tabsRouter.activeIndex == 1) {
            return PreferredSize(
              preferredSize: const Size.fromHeight(0),
              child: Container(),
            );
          }
        }

        return AppBar(
          automaticallyImplyLeading: false,
          forceMaterialTransparency: true,
          title: SvgPicture.asset(
            Assets.images.logoText,
            width: 120,
          ),
          centerTitle: false,
          actions: [
            BlocBuilder<ConversationsCubit, ConversationsState>(
              buildWhen: (prev, curr) =>
                  prev.conversationsState != curr.conversationsState ||
                  prev.unreadConversationsCount !=
                      curr.unreadConversationsCount,
              builder: (context, convState) {
                final currentUserId =
                    context.read<AppCubit>().state.user.id?.toString();
                final convs = convState.conversationsState.data ?? const [];
                // Prefer the polled scalar from /conversations/unread-count
                // (updated every 4s while foregrounded). Fall back to
                // deriving from the conversation list for the tiny window
                // before the first poll response arrives.
                final polledCount = convState.unreadConversationsCount;
                final unreadCount = polledCount ??
                    (convs.any((c) => c.unreadCount != null)
                        ? convs.fold<int>(
                            0, (sum, c) => sum + (c.unreadCount ?? 0))
                        : convs.where((c) {
                            final m = c.messages;
                            if (m == null || m.isEmpty) return false;
                            final last = m.first;
                            return last.isRead == false &&
                                last.senderId != currentUserId;
                          }).length);
                return Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    IconButton(
                      onPressed: () {
                        final isAuthenticated =
                            context.read<AppCubit>().state.status ==
                                AuthStatus.authenticated;
                        if (!isAuthenticated) {
                          AppHelper.showAuthenticationRequired(context);
                          return;
                        }
                        context.read<ConversationsCubit>().fetchConversations();
                        context.router.push(ConversationListRoute());
                      },
                      icon: const Icon(
                        Iconsax.message,
                        color: AppColors.primaryColor,
                      ),
                    ),
                    if (unreadCount > 0)
                      Positioned(
                        right: 4,
                        top: 4,
                        child: IgnorePointer(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.red,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: Colors.white,
                                width: 1.5,
                              ),
                            ),
                            constraints: const BoxConstraints(
                              minWidth: 16,
                              minHeight: 16,
                            ),
                            child: Center(
                              child: Text(
                                unreadCount > 99 ? '99+' : '$unreadCount',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  height: 1,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            BlocBuilder<NotificationsCubit, NotificationsState>(
              buildWhen: (prev, curr) =>
                  prev.unreadCount != curr.unreadCount ||
                  prev.notificationsListState != curr.notificationsListState,
              builder: (context, notifState) {
                // The server's count (one source for the badge everywhere).
                final unreadCount =
                    context.read<NotificationsCubit>().unreadCount;
                return Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    IconButton(
                      onPressed: () {
                        final isAuthenticated =
                            context.read<AppCubit>().state.status ==
                                AuthStatus.authenticated;
                        if (!isAuthenticated) {
                          AppHelper.showAuthenticationRequired(context);
                          return;
                        }
                        context.read<NotificationsCubit>().refresh();
                        context.router.push(const NotificationsRoute());
                      },
                      icon: const Icon(
                        Iconsax.notification,
                        color: AppColors.primaryColor,
                      ),
                    ),
                    if (unreadCount > 0)
                      Positioned(
                        right: 4,
                        top: 4,
                        child: IgnorePointer(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.red,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: Colors.white,
                                width: 1.5,
                              ),
                            ),
                            constraints: const BoxConstraints(
                              minWidth: 16,
                              minHeight: 16,
                            ),
                            child: Center(
                              child: Text(
                                unreadCount > 99 ? '99+' : '$unreadCount',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  height: 1,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            12.horizontalSpace,
          ],
        );
      },
      routes: appState.isStylist
          ? const [
              SellerDashboardMainRoute(),
              SellerAppointmentsMainRoute(),
              AccountMainRoute(),
            ]
          : const [
              ExploreMainRoute(),
              SearchMainRoute(),
              AppointementsMainRoute(),
              AccountMainRoute(),
            ],
      bottomNavigationBuilder: (context, tabsRouter) {
        final items = appState.isStylist
            ? [
                const BottomNavigationBarItem(
                  icon: Icon(Iconsax.menu_board),
                  label: 'Dashboard',
                ),
                const BottomNavigationBarItem(
                  icon: Icon(Iconsax.calendar),
                  label: 'Appointments',
                ),
                const BottomNavigationBarItem(
                  icon: Icon(Iconsax.setting_44),
                  label: 'Menu',
                ),
              ]
            : [
                const BottomNavigationBarItem(
                  icon: Icon(Iconsax.home),
                  label: 'Explore',
                ),
                const BottomNavigationBarItem(
                  icon: Icon(Iconsax.search_normal),
                  label: 'Search',
                ),
                const BottomNavigationBarItem(
                  icon: Icon(Iconsax.calendar),
                  label: 'Appointments',
                ),
                const BottomNavigationBarItem(
                  icon: Icon(Iconsax.setting_44),
                  label: 'Menu',
                ),
              ];
        return BottomNavigationBar(
          items: items,
          selectedLabelStyle: AppTextStyle.caption.copyWith(
            fontWeight: FontWeight.w600,
          ),
          unselectedLabelStyle: AppTextStyle.caption.copyWith(
            fontWeight: FontWeight.w600,
          ),
          currentIndex: tabsRouter.activeIndex,
          type: BottomNavigationBarType.fixed,
          selectedItemColor: AppColors.primaryColor,
          backgroundColor: AppColors.white,
          onTap: (index) {
            final isAuthenticated = context.read<AppCubit>().state.status ==
                AuthStatus.authenticated;
            if (appState.isCustomer) {
              if (index == 2) {
                if (!isAuthenticated) {
                  AppHelper.showAuthenticationRequired(context);
                  return;
                }
              }
            }
            // Refresh the tab's data when it is older than 60 s.
            final tab = appTabAt(index, isStylist: appState.isStylist);
            if (isAuthenticated && tab != null) {
              getIt<AppRefreshCoordinator>().onTabSelected(tab);
            }
            tabsRouter.setActiveIndex(index);
          },
        );
      },
    );
  }
}

class CustomBarItem extends StatelessWidget {
  const CustomBarItem({
    required this.label,
    required this.iconPath,
    required this.isActive,
    super.key,
    this.onTap,
  });

  final void Function()? onTap;
  final String label;
  final String iconPath;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: AnimatedContainer(
        duration: kThemeAnimationDuration,
        decoration: BoxDecoration(
          color: isActive ? AppColors.darkGrey100 : null,
          borderRadius: BorderRadius.circular(16).r,
        ),
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SvgPicture.asset(
              iconPath,
              colorFilter: ColorFilter.mode(
                isActive ? AppColors.primaryColor : AppColors.darkGrey700,
                BlendMode.srcIn,
              ),
            ),
            6.verticalSpace,
            AppText(
              text: label,
              fontSize: 12,
              color: isActive ? AppColors.primaryColor : AppColors.darkGrey700,
            ),
          ],
        ),
      ),
    );
  }
}

// class AuthenticationRequiredBottomSheet extends StatelessWidget {
//   const AuthenticationRequiredBottomSheet({
//     super.key,
//     this.title = 'Sign in to continue',
//     this.subtitle = 'Create an account or sign in to access this feature.',
//     this.onLoginTap,
//     this.onSignUpTap,
//   });

//   final String title;
//   final String subtitle;
//   final VoidCallback? onLoginTap;
//   final VoidCallback? onSignUpTap;

//   /// Convenience helper to display the sheet
//   static void show(
//     BuildContext context, {
//     String? title,
//     String? subtitle,
//     VoidCallback? onLoginTap,
//     VoidCallback? onSignUpTap,
//   }) {
//     showModalBottomSheet<void>(
//       context: context,
//       isScrollControlled: true,
//       backgroundColor: Colors.transparent,
//       builder: (c) => AuthenticationRequiredBottomSheet(
//         title: title ?? 'Sign in to continue',
//         subtitle:
//             subtitle ?? 'Create an account or sign in to access this feature.',
//         onLoginTap: onLoginTap,
//         onSignUpTap: onSignUpTap,
//       ),
//     );
//   }

//   @override
//   Widget build(BuildContext context) {
//     return Container(
//       decoration: BoxDecoration(
//         color: AppColors.white,
//         borderRadius: BorderRadius.vertical(top: const Radius.circular(16).r),
//       ),
//       padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 24.h),
//       child: SafeArea(
//         top: false,
//         child: Column(
//           mainAxisSize: MainAxisSize.min,
//           children: [
//             // drag handle
//             Container(
//               width: 40.w,
//               height: 4.h,
//               decoration: BoxDecoration(
//                 color: AppColors.darkGrey100,
//                 borderRadius: BorderRadius.circular(2.r),
//               ),
//             ),
//             16.verticalSpace,
//             Icon(
//               Icons.lock_outline,
//               size: 56.r,
//               color: AppColors.primaryColor,
//             ),
//             12.verticalSpace,
//             Text(
//               title,
//               textAlign: TextAlign.center,
//               style:
//                   AppTextStyle.headline4.copyWith(fontWeight: FontWeight.w700),
//             ),
//             8.verticalSpace,
//             Text(
//               subtitle,
//               textAlign: TextAlign.center,
//               style: AppTextStyle.subTitle2.copyWith(
//                 color: AppColors.darkGrey700,
//               ),
//             ),
//             20.verticalSpace,
//             CustomButton(
//               title: 'Sign In',
//               onPressed: () {
//                 Navigator.of(context).pop();
//                 context.router.push(LoginRoute());
//                 onLoginTap?.call();
//               },
//             ),
//             8.verticalSpace,
//             SizedBox(
//               width: double.infinity,
//               child: CustomButton(
//                 title: 'Sign Up',
//                 background: AppColors.white,
//                 textColor: AppColors.primaryColor,
//                 borderColor: AppColors.primaryColor,
//                 isOutline: true,
//                 onPressed: () {
//                   Navigator.of(context).pop();
//                   context.router.push(SignupRoute());
//                   onSignUpTap?.call();
//                 },
//               ),
//             ),
//             8.verticalSpace,
//             SizedBox(
//               width: double.infinity,
//               child: TextButton(
//                 onPressed: () {
//                   Navigator.of(context).pop();
//                 },
//                 style: TextButton.styleFrom(
//                   padding: EdgeInsets.symmetric(vertical: 14.h),
//                   shape: RoundedRectangleBorder(
//                     borderRadius: BorderRadius.circular(12.r),
//                     side: const BorderSide(color: AppColors.darkGrey100),
//                   ),
//                 ),
//                 child: Text(
//                   'Dismiss',
//                   style: AppTextStyle.subTitle2.copyWith(
//                     color: AppColors.darkGrey700,
//                     fontWeight: FontWeight.w600,
//                     fontSize: 16.sp,
//                   ),
//                 ),
//               ),
//             ),
//           ],
//         ),
//       ),
//     );
//   }
// }

class AuthenticationRequiredBottomSheet extends StatelessWidget {
  const AuthenticationRequiredBottomSheet({
    super.key,
    this.onLogin,
    this.onSignup,
    this.title = 'Sign in to continue',
    this.subtitle =
        'Create an account or log in to access this feature and get started.',
    this.icon = Icons.lock_outline,
  });

  final VoidCallback? onLogin;
  final VoidCallback? onSignup;
  final String title;
  final String subtitle;
  final IconData icon;

  /// Convenience helper to display the sheet and receive a result:
  /// 'login' = login selected, 'signup' = signup selected, null = dismissed.
  static Future<String?> show(
    BuildContext context, {
    VoidCallback? onLogin,
    VoidCallback? onSignup,
    String? title,
    String? subtitle,
    IconData? icon,
  }) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (c) => AuthenticationRequiredBottomSheet(
        onLogin: onLogin,
        onSignup: onSignup,
        title: title ?? 'Sign in to continue',
        subtitle: subtitle ??
            'Create an account or log in to access this feature and get started.',
        icon: icon ?? Icons.lock_outline,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.vertical(top: const Radius.circular(16).r),
      ),
      padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 24.h),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // drag handle
            Container(
              width: 40.w,
              height: 4.h,
              decoration: BoxDecoration(
                color: AppColors.darkGrey100,
                borderRadius: BorderRadius.circular(2.r),
              ),
            ),
            16.verticalSpace,
            Icon(
              icon,
              size: 56.r,
              color: AppColors.primaryColor,
            ),
            12.verticalSpace,
            Text(
              title,
              textAlign: TextAlign.center,
              style:
                  AppTextStyle.headline4.copyWith(fontWeight: FontWeight.w700),
            ),
            8.verticalSpace,
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: AppTextStyle.subTitle2.copyWith(
                color: AppColors.darkGrey700,
              ),
            ),
            20.verticalSpace,
            CustomButton(
              title: 'Sign up',
              onPressed: () {
                if (onSignup != null) {
                  Navigator.of(context).pop('signup');
                  onSignup?.call();
                } else {
                  context.router.root.push(SignupRoute());
                }
              },
            ),
            8.verticalSpace,
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () {
                  if (onLogin != null) {
                    Navigator.of(context).pop('login');
                    onLogin?.call();
                  } else {
                    context.router.root.push(LoginRoute());
                  }
                },
                style: TextButton.styleFrom(
                  padding: EdgeInsets.symmetric(vertical: 14.h),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12.r),
                    side: const BorderSide(color: AppColors.darkGrey100),
                  ),
                ),
                child: Text(
                  'Already have an account? Log in',
                  style: AppTextStyle.subTitle2.copyWith(
                    color: AppColors.darkGrey700,
                    fontWeight: FontWeight.w600,
                    fontSize: 16.sp,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class LocationPermissionBottomSheet extends StatelessWidget {
  const LocationPermissionBottomSheet({
    super.key,
    this.onAllow,
    this.onDeny,
    this.title = 'Enable location sharing',
    this.subtitle =
        'Allow the app to access your device location so we can show nearby results and appointments.',
  });

  final VoidCallback? onAllow;
  final VoidCallback? onDeny;
  final String title;
  final String subtitle;

  /// Convenience helper to display the sheet and receive a bool result:
  /// true = allowed, false = denied, null = dismissed.
  static Future<bool?> show(
    BuildContext context, {
    VoidCallback? onAllow,
    VoidCallback? onDeny,
    String? title,
    String? subtitle,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (c) => LocationPermissionBottomSheet(
        onAllow: onAllow,
        onDeny: onDeny,
        title: title ?? 'Enable location sharing',
        subtitle: subtitle ??
            'Allow the app to access your device location so we can show nearby results and appointments.',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.vertical(top: const Radius.circular(16).r),
      ),
      padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 24.h),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // drag handle
            Container(
              width: 40.w,
              height: 4.h,
              decoration: BoxDecoration(
                color: AppColors.darkGrey100,
                borderRadius: BorderRadius.circular(2.r),
              ),
            ),
            16.verticalSpace,
            Icon(
              Icons.location_on,
              size: 56.r,
              color: AppColors.primaryColor,
            ),
            12.verticalSpace,
            Text(
              title,
              textAlign: TextAlign.center,
              style:
                  AppTextStyle.headline4.copyWith(fontWeight: FontWeight.w700),
            ),
            8.verticalSpace,
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: AppTextStyle.subTitle2.copyWith(
                color: AppColors.darkGrey700,
              ),
            ),
            20.verticalSpace,
            CustomButton(
              title: 'Continue',
              onPressed: () {
                Navigator.of(context).pop(true);
                onAllow?.call();
              },
            ),
            // 8.verticalSpace,
            // SizedBox(
            //   width: double.infinity,
            //   child: TextButton(
            //     onPressed: () {
            //       Navigator.of(context).pop(false);
            //       onDeny?.call();
            //     },
            //     style: TextButton.styleFrom(
            //       padding: EdgeInsets.symmetric(vertical: 14.h),
            //       shape: RoundedRectangleBorder(
            //         borderRadius: BorderRadius.circular(12.r),
            //         side: const BorderSide(color: AppColors.darkGrey100),
            //       ),
            //     ),
            //     child: Text(
            //       'Not now',
            //       style: AppTextStyle.subTitle2.copyWith(
            //         color: AppColors.darkGrey700,
            //         fontWeight: FontWeight.w600,
            //         fontSize: 16.sp,
            //       ),
            //     ),
            //   ),
            // ),
          ],
        ),
      ),
    );
  }
}
