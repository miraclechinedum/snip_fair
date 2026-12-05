import 'package:iconsax/iconsax.dart';
import 'package:flutter/material.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:snip_fair/core/utils/utils.dart';
import 'package:snip_fair/core/routing/routes.gr.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/presentation/theme/app_colors.dart';
import 'package:snip_fair/core/presentation/widgets/app_text.dart';
import 'package:snip_fair/core/presentation/widgets/modal_pill.dart';
import 'package:snip_fair/core/presentation/widgets/buttons/custom_button.dart';
import 'package:snip_fair/core/domain/entities/stylist_account/stylist_account_status.dart';
import 'package:snip_fair/core/domain/entities/stylist_profile_details/profile_completeness.dart';
import 'package:snip_fair/features/dashboard/widgets/stylist_account_status_banner.dart';
import 'package:snip_fair/features/account/seller/profile_management/cubit/seller_profile_mgt_cubit.dart';

/// Profile completion card (dashboard and profile screens).
///
/// The percentage is the backend's (`stylist_account.completion_percent`,
/// i.e. required steps completed); admin approval is not part of it.
class SellerProfileCompletedCompactView extends StatelessWidget {
  const SellerProfileCompletedCompactView({
    required this.profileCompleteness,
    this.account,
    super.key,
  });

  final ProfileCompleteness profileCompleteness;
  final StylistAccountStatus? account;

  @override
  Widget build(BuildContext context) {
    final percent =
        AppHelper.stylistCompletionPercent(profileCompleteness, account);
    return GestureDetector(
      onTap: () {
        context.read<SellerProfileMgtCubit>().getProfileDetails(true);
        AppHelper.showCustomModalBottomSheet<void>(
          context: context,
          modal: SellerProfileCompletenessFullView(
            profileCompleteness: profileCompleteness,
            account: account,
          ),
          isDarkMode: false,
        );
      },
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(8).r,
          boxShadow: const [
            BoxShadow(
              color: AppColors.grey200,
              blurRadius: 10,
              offset: Offset(0, 2),
            ),
          ],
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _PercentHeader(percent: percent),
            5.verticalSpace,
            const AppText(
              text: 'Click to view more details',
              fontSize: 12,
              color: AppColors.primaryColor,
            ),
          ],
        ),
      ),
    );
  }
}

class _PercentHeader extends StatelessWidget {
  const _PercentHeader({required this.percent});

  final int percent;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            const AppText(
              text: 'Profile Completeness',
              fontWeight: FontWeight.w600,
              color: AppColors.black,
            ),
            const Spacer(),
            AppText(
              key: const Key('profile_completion_percent'),
              text: '$percent%',
              fontWeight: FontWeight.w600,
              color: AppColors.black,
            ),
          ],
        ),
        12.verticalSpace,
        LinearProgressIndicator(
          value: percent / 100,
          backgroundColor: AppColors.grey300,
          borderRadius: BorderRadius.circular(4).r,
          valueColor: const AlwaysStoppedAnimation<Color>(
            AppColors.primaryColor,
          ),
          minHeight: 8.h,
        ),
      ],
    );
  }
}

/// One checklist row, whether it comes from the backend's requirements or
/// from the legacy checklist.
class _Step {
  const _Step(this.key, this.label, this.completed, this.route);

  final String key;
  final String label;
  final bool completed;
  final PageRouteInfo<dynamic>? route;
}

/// Full checklist. Reads the live cubit state, so it updates as soon as a
/// refreshed profile arrives; the constructor values are only the first
/// frame's fallback.
class SellerProfileCompletenessFullView extends StatelessWidget {
  const SellerProfileCompletenessFullView({
    required this.profileCompleteness,
    this.account,
    super.key,
  });

  final ProfileCompleteness profileCompleteness;
  final StylistAccountStatus? account;

  /// The backend's required steps, in its order, each with the screen that
  /// completes it.
  static List<_Step> _backendSteps(
          StylistAccountStatus account, String? email) =>
      [
        for (final r in account.requirements)
          _Step(r.key, r.label, r.completed,
              stylistRequirementRoute(r.key, email: email)),
      ];

  /// Older backends without `stylist_account`: the legacy checklist, without
  /// approval (shown separately).
  static List<_Step> _legacySteps(ProfileCompleteness pc) => [
        _Step('user_bio', 'Complete bio', pc.userBio ?? false,
            const SellerPersonalDetailsRoute()),
        _Step('address', 'Specify current address', pc.address ?? false,
            const SellerPersonalDetailsRoute()),
        _Step(
          'location_service',
          'Set location service',
          pc.locationService ?? false,
          SellerAvailabilityScheduleRoute(goToLocationSettings: true),
        ),
        _Step('user_avatar', 'Upload profile photo', pc.userAvatar ?? false,
            const SellerProfileManagementRoute()),
        _Step('user_banner', 'Upload profile banner', pc.userBanner ?? false,
            const SellerProfileManagementRoute()),
        _Step('portfolio', 'Add portfolio items', pc.portfolio ?? false,
            const SellerPortfolioRoute()),
        _Step('payment_method', 'Active Payout method',
            pc.paymentMethod ?? false, const SellerPaymentMethodsRoute()),
        _Step('social_links', 'Add social media links', pc.socialLinks ?? false,
            const SellerProfileVerificationRoute()),
        _Step('works', 'Upload past works', pc.works ?? false,
            const SellerProfileVerificationRoute()),
      ];

  @override
  Widget build(BuildContext context) {
    final email = context.read<AppCubit>().state.user.email;
    return BlocBuilder<SellerProfileMgtCubit, SellerProfileMgtState>(
      builder: (context, state) {
        final pc = state.profileDetails.data?.profileCompleteness ??
            profileCompleteness;
        final acct = state.stylistAccount ?? account;
        final useBackend = acct != null && acct.requirements.isNotEmpty;
        final steps =
            useBackend ? _backendSteps(acct, email) : _legacySteps(pc);
        final percent = AppHelper.stylistCompletionPercent(pc, acct);
        final next = steps.where((s) => !s.completed).firstOrNull;
        final approval = acct?.approvalStatus ??
            state.profileDetails.data?.user?.stylistProfile?.status;

        return SafeArea(
          child: Column(
            children: [
              16.verticalSpace,
              const ModalPill(),
              12.verticalSpace,
              Expanded(
                child: SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _PercentHeader(percent: percent),
                        24.verticalSpace,
                        for (final step in steps)
                          _buildProfileStep(
                            context,
                            key: Key('profile_step_${step.key}'),
                            label: step.label,
                            completed: step.completed,
                            route: step.route,
                          ),
                        16.verticalSpace,
                        const Divider(),
                        8.verticalSpace,
                        _ApprovalRow(approvalStatus: approval),
                        8.verticalSpace,
                        const AppText(
                          text: 'Approval by Snipfair is separate from profile '
                              'completion. Your account is active only when every '
                              'step above is complete, your profile is approved '
                              'and your availability is on.',
                          fontSize: 12,
                          color: AppColors.grey3,
                          letterSpacing: 0,
                        ),
                        24.verticalSpace,
                      ],
                    ),
                  ),
                ),
              ),
              Container(
                decoration: BoxDecoration(
                  color: Theme.of(context).scaffoldBackgroundColor,
                  boxShadow: const [
                    BoxShadow(
                      color: AppColors.grey200,
                      blurRadius: 10,
                      offset: Offset(0, -2),
                    ),
                  ],
                ),
                padding: const EdgeInsets.all(16),
                child: _bottomButton(context, state, next, acct, approval),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _bottomButton(
    BuildContext context,
    SellerProfileMgtState state,
    _Step? next,
    StylistAccountStatus? acct,
    String? approval,
  ) {
    if (next != null) {
      // The label goes above the button: long labels do not fit in it.
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppText(
            key: const Key('profile_next_step_label'),
            text: 'Next step: ${next.label}',
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppColors.black,
            letterSpacing: 0,
          ),
          8.verticalSpace,
          CustomButton(
            key: const Key('profile_next_step'),
            title: 'Continue',
            isLoading: state.profileDetails.isLoading,
            onPressed: () {
              final route = next.route;
              final open = _opener(context);
              Navigator.pop(context);
              if (route != null) open(route);
            },
          ),
        ],
      );
    }
    if (acct?.state == StylistAccountState.notSubmitted) {
      return CustomButton(
        key: const Key('profile_next_step'),
        title: 'Submit for approval',
        isLoading: state.submitForApprovalState.isLoading,
        onPressed: () =>
            context.read<SellerProfileMgtCubit>().submitForApproval(),
      );
    }
    return CustomButton(
      key: const Key('profile_next_step'),
      title: 'Verification ${(approval ?? 'unknown').capitalizeFirstLetter()}',
      onPressed: () {
        Navigator.pop(context);
        AppHelper.showSnackBar(
          context,
          message: acct?.message ?? 'Your profile verification is $approval.',
        );
      },
    );
  }

  Widget _buildProfileStep(
    BuildContext context, {
    required Key key,
    required String label,
    required bool completed,
    PageRouteInfo<dynamic>? route,
  }) {
    return ListTile(
      key: key,
      contentPadding: EdgeInsets.zero,
      leading: Container(
        decoration: BoxDecoration(
          color: completed ? AppColors.success.withValues(alpha: 0.1) : null,
          shape: BoxShape.circle,
        ),
        child: completed
            ? const Icon(Iconsax.tick_circle, color: AppColors.success)
            : const Icon(Iconsax.activity, color: AppColors.grey400),
      ),
      title: AppText(
        text: label,
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: AppColors.black,
      ),
      trailing: route != null ? const Icon(Iconsax.arrow_right_3) : null,
      onTap: route == null
          ? null
          : () {
              final open = _opener(context);
              Navigator.pop(context);
              open(route);
            },
    );
  }
}

/// Captures what is needed (before the sheet closes) to open a step's screen
/// and re-read the backend's verdict when the stylist returns. A screen that
/// is already open is not pushed again.
void Function(PageRouteInfo<dynamic>) _opener(BuildContext context) {
  final router = context.router;
  final cubit = context.read<SellerProfileMgtCubit>();
  return (route) {
    if (router.current.name == route.routeName) {
      if (!cubit.isClosed) cubit.getProfileDetails(true);
      return;
    }
    router.push(route).then((_) {
      if (!cubit.isClosed) cubit.getProfileDetails(true);
    });
  };
}

/// Admin approval, shown apart from (and never counted in) completion.
class _ApprovalRow extends StatelessWidget {
  const _ApprovalRow({required this.approvalStatus});

  final String? approvalStatus;

  @override
  Widget build(BuildContext context) {
    final approved = approvalStatus == 'approved';
    final label = switch (approvalStatus) {
      'approved' => 'Approved',
      'pending' => 'Pending review',
      'rejected' => 'Not approved',
      'flagged' => 'Restricted',
      'unverified' || null => 'Not submitted',
      final other => other.capitalizeFirstLetter(),
    };
    return Row(
      children: [
        Icon(
          approved ? Iconsax.shield_tick : Iconsax.clock,
          color: approved ? AppColors.success : AppColors.warningText,
        ),
        12.horizontalSpace,
        const Expanded(
          child: AppText(
            text: 'Business profile approval',
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: AppColors.black,
          ),
        ),
        AppText(
          key: const Key('profile_approval_status'),
          text: label,
          fontWeight: FontWeight.w600,
          color: approved ? AppColors.success : AppColors.warningText,
        ),
      ],
    );
  }
}
