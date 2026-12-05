
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:snip_fair/core/services/realtime/realtime_registration.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:calendar_view/calendar_view.dart';
import 'package:snip_fair/core/routing/routes.dart';
import 'package:snip_fair/core/routing/routes.gr.dart';
import 'package:snip_fair/l10n/arb/app_localizations.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:snip_fair/core/presentation/theme/theme.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/presentation/widgets/global_domain_error_listener.dart';
import 'package:snip_fair/core/presentation/widgets/startup_connection_error.dart';
import 'package:snip_fair/core/domain/entities/stylist_profile/stylist_profile.dart';
import 'package:snip_fair/core/services/app_refresh_coordinator.dart';
import 'package:snip_fair/core/services/notification_service.dart';
import 'package:snip_fair/features/onboarding/views/splash_screen.dart';
import 'package:snip_fair/features/conversations/cubit/conversations_cubit.dart';
import 'package:snip_fair/features/appointments/update_create_appointment/data/card_tip_recovery.dart';
import 'package:snip_fair/features/notifications/cubit/notifications_cubit.dart';
import 'package:snip_fair/features/account/seller/profile_management/cubit/seller_profile_mgt_cubit.dart';
import 'package:snip_fair/features/appointments/stylist_appointments/cubit/seller_appoint_mgt_cubit.dart';
import 'package:snip_fair/features/account/customer/profile_management/cubit/customer_profile_mgt_cubit.dart';
import 'package:snip_fair/features/appointments/customer_appointments/cubit/customer_appointments_cubit.dart';

class App extends StatefulWidget {
  const App({super.key});

  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> {
  late final AppRouter _appRouter;

  @override
  void initState() {
    super.initState();
    _appRouter = getIt<AppRouter>();
    // Foreground realtime (Pusher): follows the session and app lifecycle by
    // itself; off when no Pusher key is configured.
    registeredRealtime?.attach();
    // Push taps are handled by MainScreen (it registers with
    // NotificationService once it is mounted, and a cold-start tap is
    // replayed then). Nothing here reads the session through
    // `getIt<AppCubit>()`, which would build a new, always-`unknown` cubit.
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      // These are the app's only live instances of these cubits. Their data
      // is fetched once the session is known (see the authenticated branch
      // below) and kept fresh through the AppRefreshBus.
      create: (context) => getIt<AppCubit>()..onAppStarted(),
      child: BlocProvider(
        create: (context) => getIt<SellerProfileMgtCubit>(),
        child: BlocProvider(
          create: (context) => getIt<CustomerProfileMgtCubit>(),
          child: BlocProvider(
            create: (context) => getIt<ConversationsCubit>(),
            // Created with the app (not lazily on first use), so they are
            // already listening when sign-in publishes the session refresh
            // (AppRefreshCoordinator.onAuthenticated): the refresh bus does
            // not replay. Each one's refresh checks the session and role
            // itself (signed-in / customer / stylist), so a cubit for another
            // role, or before sign-in, makes no request.
            child: BlocProvider(
              lazy: false,
              create: (context) => getIt<CustomerAppointmentsCubit>(),
              child: BlocProvider(
                lazy: false,
                create: (context) => getIt<SellerAppointMgtCubit>(),
                child: BlocProvider(
                  lazy: false,
                  create: (context) => getIt<NotificationsCubit>(),
                  child: CalendarControllerProvider(
                    controller: EventController(),
                    child: ScreenUtilInit(
                      designSize: const Size(402, 874),
                      minTextAdapt: true,
                      builder: (__, _) {
                        return MaterialApp.router(
                          routeInformationParser: _appRouter.defaultRouteParser(),
                          routerDelegate: _appRouter.delegate(),
                          debugShowCheckedModeBanner: false,
                          theme: AppTheme.lightTheme,
                          darkTheme: AppTheme.darkTheme,
                          themeMode: ThemeMode.light,
                          localizationsDelegates: AppLocalizations.localizationsDelegates,
                          supportedLocales: AppLocalizations.supportedLocales,
                          builder: (context, child) {
                            return GlobalDomainErrorListener(
                              // Suspended: tell the user and sign out (only a
                              // signed-in session). Update required: prompt.
                              onSignOut: () async {
                                final appCubit = context.read<AppCubit>();
                                if (appCubit.state.status ==
                                    AuthStatus.authenticated) {
                                  await appCubit.onLogout();
                                }
                              },
                              dialogContext: () =>
                                  _appRouter.navigatorKey.currentContext,
                              child: BlocConsumer<AppCubit, AppState>(
                              listenWhen: (previous, current) => previous.status != current.status,
                              listener: (context, state) {
                                switch (state.status) {
                                  case AuthStatus.unknown:
                                    break;
                                  // The stored session could not be loaded
                                  // (offline / server error): keep it. No
                                  // navigation and no sign-out; the builder
                                  // shows Retry.
                                  case AuthStatus.connectionError:
                                    break;
                                  case AuthStatus.unAuthenticated:
                                    _appRouter.replaceAll([const LandingRoute()]);
                                    context.read<SellerProfileMgtCubit>().onLogout();
                                    context.read<CustomerProfileMgtCubit>().onLogout();
                                    context.read<ConversationsCubit>().onLogout();
                                    // Forget the customer's card tips in memory;
                                    // their saved attempts stay under their own key.
                                    getIt<CardTipRecovery>().onLogout();
                                    // Unresolved bookings are NOT forgotten:
                                    // kept per customer (BookingAttemptStore),
                                    // reconciled when they sign in again, never
                                    // visible to another account.
                                    context.read<CustomerAppointmentsCubit>().onLogout();
                                    context.read<SellerAppointMgtCubit>().onLogout();
                                    context.read<NotificationsCubit>().onLogout();
                                    getIt<AppRefreshCoordinator>().onSignedOut();

                                    case AuthStatus.authenticated:
                                      if (state.user.emailVerifiedAt == null) {
                                        _appRouter.replaceAll([
                                          const LandingRoute(),
                                          VerifyEmailRoute(
                                            email: state.user.email!,
                                            asStylist: state.isStylist,
                                          ),
                                        ]);
                                        return;
                                      }

                                    if (state.isStylist &&
                                        state.user.stylistProfile?.businessName == null) {
                                      _appRouter.replaceAll([
                                        const LandingRoute(),
                                        SellerBusinessCreateRoute(
                                          fromSignUp: true,
                                        ),
                                      ]);
                                      return;
                                    }

                                    if (state.isStylist &&
                                        !state.user.stylistProfile.hasSubmittedIdentityDocument) {
                                      _appRouter.replaceAll([
                                        const LandingRoute(),
                                        StylistBusinessIdVerifyRoute(
                                          fromSignUp: true,
                                        ),
                                      ]);
                                      return;
                                    }

                                      if (state.isStylist) {
                                        context.read<SellerProfileMgtCubit>()
                                          ..getProfileDetails()
                                          ..getStats();
                                      }

                                      if (state.isCustomer) {
                                        context.read<CustomerProfileMgtCubit>()
                                          ..getProfileDetails()
                                          ..getStats();
                                      }

                                      // Appointments (customer or stylist),
                                      // conversations, notifications and
                                      // wallet/earnings: the live cubits
                                      // refetch for their own role.
                                      getIt<AppRefreshCoordinator>()
                                          .onAuthenticated();

                                      _appRouter
                                          .replaceAll([const MainRoute()]);
                                      // A push tapped before sign-in (cold
                                      // start) opens once MainScreen is up.
                                      WidgetsBinding.instance
                                          .addPostFrameCallback((_) {
                                        NotificationService.instance
                                            .replayPendingTap();
                                      });
                                    case AuthStatus.guest:
                                      _appRouter
                                          .replaceAll([const MainRoute()]);
                                  }
                                },
                                builder: (context, state) {
                                  if (state.status == AuthStatus.unknown) {
                                    return const SplashScreen();
                                  }
                                  if (state.status ==
                                      AuthStatus.connectionError) {
                                    return StartupConnectionErrorScreen(
                                      onRetry: () => context
                                          .read<AppCubit>()
                                          .retryStartup(),
                                    );
                                  }
                                  return child!;
                                },
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
