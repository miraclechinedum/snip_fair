import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:iconsax/iconsax.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/domain/entities/customer_reviews/customer_reviews.dart';
import 'package:snip_fair/core/presentation/theme/app_colors.dart';
import 'package:snip_fair/core/presentation/widgets/app_text.dart';
import 'package:snip_fair/core/presentation/widgets/verified_badge.dart';
import 'package:snip_fair/core/utils/app_extensions.dart';
import 'package:snip_fair/features/customer_reviews/cubit/stylist_customer_profile_cubit.dart';
import 'package:snip_fair/features/customer_reviews/widgets/review_widgets.dart';

/// "View Customer Profile" from a booking: a standalone overview of the
/// customer, as the backend allows this stylist to see them through that
/// booking. Shows who they are, their rating and the reviews written ABOUT
/// them by stylists (anonymised), and their objective booking history.
/// Reviews the customer wrote about stylists are not part of the response
/// and never shown, and the booking itself is not repeated here (it is on the
/// booking screen the stylist came from).
class StylistCustomerProfileScreen extends StatelessWidget {
  const StylistCustomerProfileScreen({
    required this.appointmentId,
    this.repository,
    super.key,
  });

  final String appointmentId;

  /// For tests; the app's repository otherwise.
  final AppointmentRepository? repository;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => StylistCustomerProfileCubit(
        repository ?? getIt<AppointmentRepository>(),
        appointmentId,
      )..load(),
      child: Scaffold(
        backgroundColor: AppColors.grey5,
        appBar: AppBar(
          backgroundColor: AppColors.grey5,
          surfaceTintColor: Colors.transparent,
          title: const AppText(
            text: 'Customer profile',
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        body: BlocBuilder<StylistCustomerProfileCubit,
            StylistCustomerProfileState>(
          builder: (context, state) {
            final cubit = context.read<StylistCustomerProfileCubit>();
            switch (state.status) {
              case CustomerProfileStatus.loading:
                return const Center(
                  child: CircularProgressIndicator(
                    key: Key('customer-profile-loading'),
                  ),
                );
              case CustomerProfileStatus.error:
                return ReviewsLoadError(
                  message: state.error ?? "We couldn't load this profile.",
                  onRetry: cubit.load,
                );
              case CustomerProfileStatus.loaded:
                return RefreshIndicator(
                  onRefresh: cubit.load,
                  child: _ProfileBody(state: state),
                );
            }
          },
        ),
      ),
    );
  }
}

class _ProfileBody extends StatelessWidget {
  const _ProfileBody({required this.state});

  final StylistCustomerProfileState state;

  @override
  Widget build(BuildContext context) {
    final profile = state.profile!;
    final cubit = context.read<StylistCustomerProfileCubit>();
    final reviewCount = profile.ratingSummary.count;
    return ListView(
      key: const Key('customer-profile-list'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        _Header(profile: profile),
        _Section(
          title: 'Rating from stylists',
          child: _Rating(summary: profile.ratingSummary),
        ),
        _Section(
          title: 'Reviews from stylists',
          trailing: reviewCount > 0 ? _CountPill(count: reviewCount) : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (state.reviews.isEmpty)
                const _EmptyNote(
                  key: Key('customer-reviews-empty'),
                  icon: Iconsax.message_text,
                  title: 'No reviews yet',
                  detail: 'Reviews from stylists appear here after completed '
                      'bookings.',
                ),
              for (final review in state.reviews)
                CustomerReviewCard(review: review),
              if (state.hasMore)
                Center(
                  child: state.loadingMore
                      ? const Padding(
                          padding: EdgeInsets.all(8),
                          child: SizedBox.square(
                            dimension: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : TextButton(
                          key: const Key('customer-reviews-more'),
                          onPressed: cubit.loadMore,
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.primaryColor,
                          ),
                          child: const Text('Show more reviews'),
                        ),
                ),
            ],
          ),
        ),
        _Section(
          title: 'Booking history',
          child: _History(history: profile.history),
        ),
      ],
    );
  }
}

/// White card with a section title: the one container used on this screen.
class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child, this.trailing});

  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.grey1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: AppText(
                  text: title,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppColors.blackShade1,
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.profile});

  final StylistCustomerProfile profile;

  @override
  Widget build(BuildContext context) {
    final avatar = profile.avatar;
    final since = DateTime.tryParse('${profile.memberSince}-01');
    return Container(
      key: const Key('customer-profile-header'),
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.grey1),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 30,
            backgroundColor: AppColors.primaryColor.withValues(alpha: 0.1),
            backgroundImage: avatar != null
                ? CachedNetworkImageProvider(avatar.completeImagePath())
                : null,
            child: avatar == null
                ? AppText(
                    text: _initials(profile.displayName),
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryColor,
                  )
                : null,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: AppText(
                        key: const Key('customer-profile-name'),
                        text: profile.displayName,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppColors.blackShade1,
                      ),
                    ),
                    const SizedBox(width: 6),
                    VerifiedBadge(verified: profile.identityVerified),
                  ],
                ),
                if (since != null) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Icon(
                        Iconsax.calendar_1,
                        size: 14,
                        color: AppColors.grey2,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: AppText(
                          key: const Key('customer-member-since'),
                          text: 'Member since ${_month(since)}',
                          fontSize: 12,
                          color: AppColors.grey3,
                          letterSpacing: 0,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _initials(String name) {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    final first = parts.first.characters.first;
    final last = parts.length > 1 ? parts.last.characters.first : '';
    return (first + last).toUpperCase();
  }

  static String _month(DateTime d) {
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return '${months[d.month - 1]} ${d.year}';
  }
}

/// The customer's average from stylists, with the category averages. No
/// rating is ever shown as a number until at least one review exists.
class _Rating extends StatelessWidget {
  const _Rating({required this.summary});

  final CustomerRatingSummary summary;

  @override
  Widget build(BuildContext context) {
    final average = summary.average;
    if (summary.count <= 0 || average == null || average <= 0) {
      return const _EmptyNote(
        key: Key('customer-rating-empty'),
        icon: Iconsax.star,
        title: 'No ratings yet',
        detail: 'Stylists can rate this customer after a completed booking.',
      );
    }
    final categories = [
      for (final key in CustomerRatingCategory.all)
        if (key != CustomerRatingCategory.overall &&
            summary.categories[key] != null)
          (CustomerRatingCategory.label(key), summary.categories[key]!),
    ];
    return Column(
      key: const Key('customer-rating-summary'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            AppText(
              text: average.toStringAsFixed(1),
              fontSize: 30,
              fontWeight: FontWeight.w700,
              color: AppColors.blackShade1,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RatingStars(rating: average),
                  const SizedBox(height: 2),
                  AppText(
                    text: '${summary.count} '
                        'review${summary.count == 1 ? '' : 's'} from stylists',
                    fontSize: 12,
                    color: AppColors.grey3,
                    letterSpacing: 0,
                  ),
                ],
              ),
            ),
          ],
        ),
        if (categories.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.grey1),
          const SizedBox(height: 10),
          for (final (label, value) in categories)
            _CategoryBar(label: label, value: value),
        ],
      ],
    );
  }
}

class _CategoryBar extends StatelessWidget {
  const _CategoryBar({required this.label, required this.value});

  final String label;
  final double value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 112,
            child: AppText(
              text: label,
              fontSize: 12,
              color: AppColors.grey3,
              letterSpacing: 0,
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (value / 5).clamp(0, 1),
                minHeight: 6,
                backgroundColor: AppColors.grey1,
                valueColor: const AlwaysStoppedAnimation(
                  AppColors.primaryColor,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          AppText(
            text: value.toStringAsFixed(1),
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.blackShade1,
          ),
        ],
      ),
    );
  }
}

/// Four compact statistics. Only what the backend counts: cancellations
/// not made by the customer are never counted against them, and no-shows are
/// shown only once they are tracked (never inferred).
class _History extends StatelessWidget {
  const _History({required this.history});

  final CustomerBookingHistory history;

  static const otherCancellationsNote = 'Other cancellations were made by a '
      'stylist or the platform, or happened before cancellations were '
      'recorded. They are not counted against the customer.';

  @override
  Widget build(BuildContext context) {
    final notTheirs = history.stylistCancellations +
        history.platformCancellations +
        history.unattributedCancellations;
    final noShowsKnown =
        history.noShowsTracked && history.verifiedNoShows != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _Stat(
                key: const Key('history-completed'),
                value: '${history.completed}',
                label: 'Completed',
                icon: Iconsax.tick_circle,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _Stat(
                key: const Key('history-customer-cancellations'),
                value: '${history.customerCancellations}',
                label: 'Cancelled by customer',
                icon: Iconsax.close_circle,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _Stat(
                key: const Key('history-other-cancellations'),
                value: '$notTheirs',
                label: 'Other cancellations',
                icon: Iconsax.info_circle,
                info: otherCancellationsNote,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _Stat(
                key: const Key('history-no-shows'),
                value: noShowsKnown ? '${history.verifiedNoShows}' : null,
                placeholder: 'Not tracked',
                label: 'No-shows',
                icon: Iconsax.user_minus,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// One statistic tile: a number (or a muted placeholder) and its label.
class _Stat extends StatelessWidget {
  const _Stat({
    required this.label,
    required this.icon,
    this.value,
    this.placeholder,
    this.info,
    super.key,
  });

  final String label;
  final IconData icon;

  /// The count, or null when it is not known ([placeholder] is shown).
  final String? value;
  final String? placeholder;

  /// A short explanation, revealed from the info icon (kept out of the way).
  final String? info;

  @override
  Widget build(BuildContext context) {
    final tile = Container(
      constraints: const BoxConstraints(minHeight: 76),
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(
        color: AppColors.grey5,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: value != null
                    ? AppText(
                        text: value!,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: AppColors.blackShade1,
                      )
                    : AppText(
                        text: placeholder ?? '—',
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.grey2,
                        letterSpacing: 0,
                      ),
              ),
              Icon(
                info != null ? Iconsax.info_circle : icon,
                size: 16,
                color: info != null ? AppColors.grey3 : AppColors.grey2,
              ),
            ],
          ),
          const SizedBox(height: 4),
          AppText(
            text: label,
            fontSize: 12,
            color: AppColors.grey3,
            letterSpacing: 0,
            maxLines: 2,
          ),
        ],
      ),
    );
    if (info == null) return tile;
    return Tooltip(
      key: const Key('history-other-cancellations-info'),
      message: info,
      triggerMode: TooltipTriggerMode.tap,
      showDuration: const Duration(seconds: 6),
      margin: const EdgeInsets.symmetric(horizontal: 24),
      child: Semantics(
        hint: info,
        child: tile,
      ),
    );
  }
}

class _CountPill extends StatelessWidget {
  const _CountPill({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.primaryColor.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: AppText(
        text: '$count',
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: AppColors.primaryColor,
      ),
    );
  }
}

/// A deliberate, quiet empty state (icon, short title, one line of context).
class _EmptyNote extends StatelessWidget {
  const _EmptyNote({
    required this.icon,
    required this.title,
    required this.detail,
    super.key,
  });

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: AppColors.grey5,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 20, color: AppColors.grey2),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppText(
                text: title,
                fontWeight: FontWeight.w600,
                color: AppColors.blackShade1,
              ),
              const SizedBox(height: 2),
              AppText(
                text: detail,
                fontSize: 12,
                color: AppColors.grey3,
                letterSpacing: 0,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
