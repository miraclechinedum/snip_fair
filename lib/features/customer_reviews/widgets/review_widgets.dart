import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import 'package:intl/intl.dart';
import 'package:snip_fair/core/domain/entities/customer_reviews/customer_reviews.dart';
import 'package:snip_fair/core/presentation/theme/app_colors.dart';
import 'package:snip_fair/core/presentation/widgets/app_text.dart';

/// Read-only stars (0-5, halves rounded down).
class RatingStars extends StatelessWidget {
  const RatingStars({required this.rating, this.size = 16, super.key});

  final double rating;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '${rating.toStringAsFixed(1)} out of 5',
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 1; i <= 5; i++)
              Icon(
                i <= rating.floor()
                    ? Icons.star_rounded
                    : Icons.star_border_rounded,
                size: size,
                color: Colors.amber.shade700,
              ),
          ],
        ),
      ),
    );
  }
}

/// A card with a white background, as used across the booking screens.
class ReviewSectionCard extends StatelessWidget {
  const ReviewSectionCard({
    required this.title,
    required this.child,
    super.key,
  });

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppText(text: title, fontSize: 16, fontWeight: FontWeight.w600),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// Average, count and category averages. "No reviews yet" when empty.
class RatingSummaryView extends StatelessWidget {
  const RatingSummaryView({required this.summary, this.emptyText, super.key});

  final CustomerRatingSummary summary;
  final String? emptyText;

  @override
  Widget build(BuildContext context) {
    final average = summary.average;
    if (summary.count == 0 || average == null) {
      return AppText(
        key: const Key('customer-rating-empty'),
        text: emptyText ?? 'No reviews from stylists yet.',
        color: AppColors.grey3,
      );
    }
    return Column(
      key: const Key('customer-rating-summary'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            AppText(
              text: average.toStringAsFixed(1),
              fontSize: 28,
              fontWeight: FontWeight.w700,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RatingStars(rating: average),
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
        const SizedBox(height: 8),
        for (final key in CustomerRatingCategory.all)
          if (key != CustomerRatingCategory.overall &&
              summary.categories[key] != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  Expanded(
                    child: AppText(
                      text: CustomerRatingCategory.label(key),
                      fontSize: 13,
                    ),
                  ),
                  AppText(
                    text: summary.categories[key]!.toStringAsFixed(1),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

/// One review written ABOUT the customer by a stylist (reviewer anonymised).
class CustomerReviewCard extends StatelessWidget {
  const CustomerReviewCard({required this.review, this.trailing, super.key});

  final CustomerReviewItem review;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final date = review.reviewedAt;
    return Container(
      key: const Key('customer-review-card'),
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.grey100,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              RatingStars(rating: review.rating.toDouble(), size: 14),
              const SizedBox(width: 8),
              Expanded(
                child: AppText(
                  text: review.reviewerLabel,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          if (review.verifiedBooking)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  Icon(Iconsax.verify, size: 14, color: AppColors.success),
                  SizedBox(width: 4),
                  Flexible(
                    child: AppText(
                      text: 'Verified completed booking',
                      fontSize: 11,
                      color: AppColors.success,
                      letterSpacing: 0,
                    ),
                  ),
                ],
              ),
            ),
          if (review.comment != null) ...[
            const SizedBox(height: 8),
            AppText(text: review.comment!, fontSize: 13, letterSpacing: 0),
          ],
          if (review.categories.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                for (final key in CustomerRatingCategory.all)
                  if (key != CustomerRatingCategory.overall &&
                      review.categories[key] != null)
                    AppText(
                      text: '${CustomerRatingCategory.label(key)} '
                          '${review.categories[key]}/5',
                      fontSize: 11,
                      color: AppColors.grey3,
                    ),
              ],
            ),
          ],
          if (date != null) ...[
            const SizedBox(height: 6),
            AppText(
              text: DateFormat('d MMM yyyy').format(date.toLocal()),
              fontSize: 11,
              color: AppColors.grey3,
            ),
          ],
        ],
      ),
    );
  }
}

/// Loading / error-with-retry used by the review screens.
class ReviewsLoadError extends StatelessWidget {
  const ReviewsLoadError({
    required this.message,
    required this.onRetry,
    super.key,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Iconsax.warning_2, color: AppColors.warningText),
            const SizedBox(height: 8),
            AppText(
              key: const Key('reviews-error'),
              text: message,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              key: const Key('reviews-retry'),
              onPressed: onRetry,
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}
