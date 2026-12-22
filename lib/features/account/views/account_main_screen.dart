import 'package:iconsax/iconsax.dart';
import 'package:flutter/material.dart';
import 'package:snip_fair/core/domain/entities/stylist_account/stylist_account_status.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:snip_fair/features/customer_reviews/views/my_reviews_screen.dart';
import 'package:snip_fair/features/customer_reviews/views/stylist_reviews_screen.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:snip_fair/core/utils/utils.dart';
import 'package:snip_fair/core/routing/routes.gr.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:snip_fair/core/presentation/main_screen.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/presentation/widgets/dialogs.dart';
import 'package:snip_fair/core/presentation/theme/app_colors.dart';
import 'package:snip_fair/core/presentation/widgets/app_text.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/domain/entities/apointment/customer.dart';
import 'package:snip_fair/core/presentation/widgets/support_webview_widget.dart';
import 'package:snip_fair/features/conversations/cubit/conversations_cubit.dart';
import 'package:snip_fair/features/safety/views/blocked_users_screen.dart';
import 'package:snip_fair/features/account/face_verification/views/face_verification_screen.dart';
import 'package:snip_fair/features/safety/views/safety_reports_screen.dart';
import 'package:snip_fair/features/account/seller/shared/profile_completeness_compact_view.dart';
import 'package:snip_fair/features/account/seller/profile_management/cubit/seller_profile_mgt_cubit.dart';
import 'package:snip_fair/features/account/customer/profile_management/cubit/customer_profile_mgt_cubit.dart';
import 'package:snip_fair/features/account/seller/profile_management/views/seller_profile_management_screen.dart';

@RoutePage()
class AccountMainScreen extends StatelessWidget {
  const AccountMainScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isStylist = context.select<AppCubit, bool>((cubit) => cubit.state.isStylist);
    final customerProfilestate = context.watch<CustomerProfileMgtCubit>().state.profileDetails;
    final stylistProfilestate = context.watch<CustomerProfileMgtCubit>().state.profileDetails;
    final isAuthenticated = context.read<AppCubit>().state.status == AuthStatus.authenticated;
    if (!isAuthenticated) {
      return const Scaffold(
        body: Center(child: AuthenticationRequiredBottomSheet()),
      );
    }
    return Scaffold(
      backgroundColor: Colors.white,
      body: RefreshIndicator(
        onRefresh: () async {
          if (isStylist) {
            await context.read<SellerProfileMgtCubit>().getProfileDetails();
          } else {
            await context.read<CustomerProfileMgtCubit>().getProfileDetails();
          }
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Column(
            children: [
              BlocBuilder<AppCubit, AppState>(
                builder: (context, state) {
                  if (state.status != AuthStatus.authenticated) {
                    return const SizedBox();
                  }
                  if (state.isStylist) {
                    return _buildStylistProfileHeader(context);
                  }
                  return _buildCustomerProfileHeader(context);
                },
              ),
              if (isStylist) ...[
                ListTile(
                  leading: const Icon(Iconsax.personalcard),
                  title: const AppText(
                    text: 'Account',
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                  onTap: () {
                    if (stylistProfilestate.isLoading) return;

                    context.router.push(const SellerProfileManagementRoute());
                  },
                ),
                // Reviews customers wrote about me, with a Report action.
                ListTile(
                  key: const Key('account-stylist-reviews'),
                  leading: const Icon(Iconsax.star),
                  title: const AppText(
                    text: 'Reviews about me',
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                  onTap: () =>
                      context.router.pushWidget(const StylistReviewsScreen()),
                ),
                ListTile(
                  leading: const Icon(Iconsax.bag_2),
                  title: const AppText(
                    text: 'Work',
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                  onTap: () {
                    context.router.push(SellerWorkRoute());
                  },
                ),
                ListTile(
                  leading: const Icon(Iconsax.eye),
                  title: const AppText(
                    text: 'Portfolio',
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                  onTap: () {
                    context.pushRoute(const SellerPortfolioRoute());
                  },
                ),
                ListTile(
                  leading: const Icon(Iconsax.message),
                  title: const AppText(
                    text: 'Social Links',
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                  onTap: () {
                    if (stylistProfilestate.isLoading) return;

                    context.router.push(const SellerProfileVerificationRoute());
                  },
                ),
                ListTile(
                  leading: const Icon(Iconsax.dollar_square),
                  title: const AppText(
                    text: 'Earnings',
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                  onTap: () {
                    if (stylistProfilestate.isLoading) return;

                    context.pushRoute(const SellerEarningRoute());
                  },
                ),
                ListTile(
                  leading: const Icon(Iconsax.money),
                  title: const AppText(
                    text: 'Payment Methods',
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                  onTap: () {
                    if (stylistProfilestate.isLoading) return;

                    context.pushRoute(const SellerPaymentMethodsRoute());
                  },
                ),
                ListTile(
                  leading: const Icon(Iconsax.star_1),
                  title: const AppText(
                    text: 'Availability',
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                  onTap: () {
                    if (stylistProfilestate.isLoading) return;

                    context.pushRoute(SellerAvailabilityScheduleRoute());
                  },
                ),
                ListTile(
                  leading: const Icon(Iconsax.password_check),
                  title: const AppText(
                    text: 'Change password',
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                  onTap: () {
                    context.pushRoute(const ChangePasswordRoute());
                  },
                ),
              ] else ...[
                ListTile(
                  leading: const Icon(Iconsax.personalcard),
                  title: const AppText(
                    text: 'Account',
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                  onTap: () {
                    if (customerProfilestate.isLoading) return;
                    context.router.push(const CustomerProfileMgtRoute());
                  },
                ),
                ListTile(
                  leading: const Icon(Iconsax.password_check),
                  title: const AppText(
                    text: 'Change password',
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                  onTap: () {
                    if (customerProfilestate.isLoading) return;

                    context.pushRoute(const ChangePasswordRoute());
                  },
                ),
                ListTile(
                  leading: const Icon(Iconsax.wallet),
                  title: const AppText(
                    text: 'Wallet',
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                  onTap: () {
                    if (customerProfilestate.isLoading) return;

                    context.pushRoute(const CustomerWalletRoute());
                  },
                ),
                ListTile(
                  leading: const Icon(Iconsax.heart_tick),
                  title: const AppText(
                    text: 'My Favorites',
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                  onTap: () {
                    if (customerProfilestate.isLoading) return;

                    context.pushRoute(const CustomerFavoritesRoute());
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.credit_card),
                  title: const AppText(
                    text: 'Billing Info',
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                  onTap: () {
                    if (customerProfilestate.isLoading) return;

                    context.pushRoute(const CustomerBillingInfoRoute());
                  },
                ),
                ListTile(
                  leading: const Icon(Iconsax.setting_4),
                  title: const AppText(
                    text: 'Preferences',
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                  onTap: () {
                    if (customerProfilestate.isLoading) return;

                    context.pushRoute(const CustomerPreferencesRoute());
                  },
                ),
                ListTile(
                  leading: const Icon(Iconsax.setting_3),
                  title: const AppText(
                    text: 'Notification Settings',
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                  onTap: () {
                    if (customerProfilestate.isLoading) return;

                    context.pushRoute(const CustomerNotifSettingsRoute());
                  },
                ),
                ListTile(
                  leading: const Icon(Iconsax.money),
                  title: const AppText(
                    text: 'Payment History',
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                  onTap: () {
                    if (customerProfilestate.isLoading) return;

                    context.pushRoute(const CustomerPaymentHistoryRoute());
                  },
                ),
                // Two-way reviews: what stylists wrote about me, and what I
                // wrote about stylists (kept apart).
                ListTile(
                  key: const Key('account-my-reviews'),
                  leading: const Icon(Iconsax.star),
                  title: const AppText(
                    text: 'My reviews',
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                  onTap: () =>
                      context.router.pushWidget(const MyReviewsScreen()),
                ),
              ],
              // Identity verification (KYC) has no provider yet, so its menu
              // entry is hidden. The screen, `openIdentityVerification` and
              // the badge logic are kept; restore the ListTile (key
              // 'account-identity-verification') once a provider is live.
              // Both roles: optional face (liveness) check. Hidden until
              // the provider SDK ships in this app.
              const FaceVerificationAccountTile(
                title: AppText(
                  text: 'Face verification',
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
              ),
              ListTile(
                leading: const Icon(Iconsax.message),
                title: const AppText(
                  text: 'Chats',
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
                onTap: () {
                  context.read<ConversationsCubit>().fetchConversations();
                  context.pushRoute(ConversationListRoute());
                },
              ),
              ListTile(
                leading: const Icon(Iconsax.message_question),
                title: const AppText(
                  text: 'Disputes',
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
                // Native list; each dispute's details open on the website,
                // signed in with a one-time session code (not the token).
                onTap: () => context.router.push(const DisputesRoute()),
              ),
              ListTile(
                leading: const Icon(Iconsax.shield_tick),
                title: const AppText(
                  text: 'My safety reports',
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
                onTap: () => context.router.pushWidget(
                  const SafetyReportsScreen(),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.block),
                title: const AppText(
                  text: 'Blocked users',
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
                onTap: () => context.router.pushWidget(
                  const BlockedUsersScreen(),
                ),
              ),
              ListTile(
                leading: const Icon(Iconsax.message_question),
                title: const AppText(
                  text: 'Support',
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
                onTap: () {
                  context.router.pushWidget(
                    const SupportWebViewWidget(webPath: 'support'),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Iconsax.strongbox),
                title: const AppText(
                  text: 'Privacy Policy',
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
                onTap: () {
                  launchUrl(
                    Uri.parse(
                      'https://snipfair.com/privacy-policy',
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Iconsax.strongbox),
                title: const AppText(
                  text: 'Terms of Service',
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
                onTap: () {
                  launchUrl(
                    Uri.parse(
                      'https://snipfair.com/terms',
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(
                  Iconsax.logout4,
                  color: Colors.red,
                ),
                title: const AppText(
                  text: 'Logout',
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  color: Colors.red,
                ),
                onTap: () {
                  AppHelper.showAppDialog<void>(
                    context,
                    OnConfirmDialog(
                      icon: const Icon(
                        Icons.logout,
                        color: Colors.red,
                        size: 48,
                      ),
                      title: 'Logout',
                      content: 'Are you sure you want to logout?',
                      onConfirmed: (_) {
                        context.read<AppCubit>().onLogout();
                      },
                    ),
                  );
                },
              ),
              24.verticalSpace,
              // BlocBuilder<AppCubit, AppState>(
              //   builder: (context, state) {
              //     if (state.isCustomer) {
              //       return Padding(
              //         padding: const EdgeInsets.symmetric(horizontal: 16),
              //         child: CustomButton(
              //           title: 'Become a Stylist',
              //           onPressed: () {
              //             context.router.push(StylistBusinessCreateRoute());
              //           },
              //         ),
              //       );
              //     }
              //     return SizedBox();
              //   },
              // )
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStylistProfileHeader(BuildContext context) {
    return BlocBuilder<SellerProfileMgtCubit, SellerProfileMgtState>(
      builder: (context, state) {
        return GestureDetector(
          onTap: () => context.pushRoute(const SellerProfileManagementRoute()),
          child: Container(
            margin: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: Colors.white,
              border: Border.all(color: AppColors.grey1),
            ),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                BlocBuilder<SellerProfileMgtCubit, SellerProfileMgtState>(
                  builder: (context, state) {
                    final profileCompleteness = state.profileDetails.data?.profileCompleteness;

                    if (profileCompleteness == null) return const SizedBox();

                    final isProfileComplete =
                        AppHelper.isStylistProfileComplete(profileCompleteness);
                    if (isProfileComplete) return const SizedBox();
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: SellerProfileCompletedCompactView(
                        profileCompleteness: profileCompleteness,
                      ),
                    );
                  },
                ),
                Row(
                  children: [
                    SellerProfileAvatar(
                      profileDetails: state.profileDetails.data,
                    ),
                    10.horizontalSpace,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AppText(
                            text: state.profileDetails.data?.user?.name ?? 'N/A',
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                          AppText(
                            text: state.profileDetails.data?.user?.stylistProfile?.businessName ??
                                'N/A',
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                          Row(
                            children: [
                              const Icon(
                                Icons.star,
                                color: Colors.amber,
                                size: 20,
                              ),
                              5.horizontalSpace,
                              AppText(
                                text: state.profileDetails.data?.statistics?.averageRating
                                        ?.toString() ??
                                    '0',
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                              5.horizontalSpace,
                              AppText(
                                text:
                                    '(${state.profileDetails.data?.statistics?.totalReviews?.toString() ?? '0'} Reviews)',
                                fontSize: 12,
                                color: AppColors.grey3,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (state.profileDetails.isLoading)
                      const CircularProgressIndicator(
                        color: AppColors.primaryColor,
                      )
                    else
                      const SizedBox(),
                  ],
                ),
                16.verticalSpace,
                BlocBuilder<SellerProfileMgtCubit, SellerProfileMgtState>(
                  builder: (context, state) {
                    final profileCompleteness = state.profileDetails.data?.profileCompleteness;

                    if (profileCompleteness == null) return const SizedBox();

                    // Admin approval as the backend reports it. Profile
                    // completion is a separate requirement (dashboard card).
                    final approval = state.stylistAccount?.approvalStatus ??
                        state.profileDetails.data?.user?.stylistProfile?.status;
                    final approved = approval == 'approved';
                    return GestureDetector(
                      onTap: () {
                        context.pushRoute(const SellerProfileVerificationRoute());
                      },
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: const Color(0xffFB923C),
                          ),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const AppText(
                              text: 'Verification',
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                            const SizedBox(width: 4),
                            Container(
                              decoration: BoxDecoration(
                                color: approved ? Colors.green : Colors.orange,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              child: AppText(
                                key: const Key('menu_approval_status'),
                                text: approved
                                    ? 'Approved'
                                    : (approval ?? '').capitalizeFirstLetter(),
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: AppColors.primaryColor,
                    ),
                  ),
                  padding: const EdgeInsets.all(8),
                  child: Row(
                    children: [
                      12.horizontalSpace,
                      const AppText(
                        text: 'Availability',
                        color: AppColors.primaryColor,
                        fontWeight: FontWeight.w600,
                      ),
                      const Spacer(),
                      if (state.updateAvailabilityState.isLoading)
                        const SizedBox.square(
                          dimension: 12,
                          child: CircularProgressIndicator(),
                        )
                      else
                        AppText(
                          text:
                              state.profileDetails.data?.user?.stylistProfile?.isAvailable ?? false
                                  ? 'ON'
                                  : 'OFF',
                        ),
                      SizedBox(
                        height: 35,
                        child: BlocListener<SellerProfileMgtCubit, SellerProfileMgtState>(
                          listenWhen: (previous, current) =>
                              previous.updateAvailabilityState != current.updateAvailabilityState,
                          listener: (context, state) {
                            if (state.updateAvailabilityState.hasError) {
                              AppHelper.showAppDialog(
                                context,
                                OnFailDialogContent(
                                  // Mapped by code (e.g. STYLIST_NOT_ELIGIBLE: "Your
                                  // profile must be approved before you can accept
                                  // bookings"); no unchecked cast.
                                  subtext: DomainError.from(
                                    state.updateAvailabilityState.error,
                                  ).message,
                                  onDoneCallback: (_) {},
                                ),
                              );
                            }

                            if (state.updateAvailabilityState.hasSuccess) {
                              AppHelper.showSnackBar(
                                context,
                                message: 'Available status updated..',
                              );
                            }
                          },
                          child: Switch(
                            value: state.profileDetails.data?.user?.stylistProfile?.isAvailable ??
                                false,
                            activeThumbColor: Colors.green,
                            onChanged: (value) {
                              // if (state.profileDetails.data?.profileCompleteness
                              //         ?.statusApproved ??
                              //     false) {
                              context
                                  .read<SellerProfileMgtCubit>()
                                  .updateAvailability(isAvailable: value);
                              // } else {
                              //   AppHelper.showSnackBar(
                              //     context,
                              //     message:
                              //         'You need to have an active stylist profile to change your availability.',
                              //   );
                              // }
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                // Availability alone does not make the account active: say
                // so whenever the backend reports it inactive.
                if (state.stylistAccount != null &&
                    !state.stylistAccount!.isActive)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, left: 12, right: 12),
                    child: AppText(
                      key: const Key('menu_account_inactive_note'),
                      text: state.stylistAccount!.state ==
                              StylistAccountState.incomplete
                          ? 'Account inactive: '
                              '${state.stylistAccount!.outstandingRequirements.length} '
                              'required step(s) left. Customers cannot find '
                              'or book you yet.'
                          : state.stylistAccount!.message ??
                              'Your account is not active yet.',
                      fontSize: 12,
                      color: AppColors.warningText,
                      letterSpacing: 0,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCustomerProfileHeader(BuildContext context) {
    return BlocBuilder<CustomerProfileMgtCubit, CustomerProfileMgtState>(
      builder: (context, state) {
        // if (state.profileDetails.data == null) return const SizedBox();
        return GestureDetector(
          onTap: () => context.pushRoute(const CustomerPersonalDetailsRoute()),
          child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              gradient: AppColors.appgradient,
            ),
            padding: const EdgeInsets.all(16),
            margin: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    CircleAvatar(
                      radius: 30,
                      backgroundImage: state.profileDetails.data?.user?.avatar != null
                          ? CachedNetworkImageProvider(
                              state.profileDetails.data!.user!.avatar.completeImagePath(),
                            )
                          : null,
                      child: state.profileDetails.data?.user?.avatar != null
                          ? null
                          : AppText(
                              text: state.profileDetails.data?.user?.name != null
                                  ? state.profileDetails.data!.user!.name!
                                          .split(' ')
                                          .first[0]
                                          .toUpperCase() +
                                      state.profileDetails.data!.user!.name!
                                          .split(' ')
                                          .last[0]
                                          .toUpperCase()
                                  : '',
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                    ),
                    if (state.profileDetails.isLoading)
                      const CircularProgressIndicator(
                        color: Colors.white,
                      )
                    else
                      const SizedBox(),
                  ],
                ),
                10.verticalSpace,
                AppText(
                  text: state.profileDetails.data?.user?.name ?? '......',
                  color: AppColors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
                AppText(
                  text: state.profileDetails.data?.user?.email ?? '.....',
                  color: AppColors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
