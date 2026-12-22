import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/domain/entities/customer_reviews/customer_reviews.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/theme/app_colors.dart';
import 'package:snip_fair/core/presentation/widgets/app_text.dart';
import 'package:snip_fair/core/utils/app_helper.dart';
import 'package:snip_fair/features/customer_reviews/widgets/report_review_sheet.dart';
import 'package:snip_fair/features/customer_reviews/widgets/review_widgets.dart';

/// The customer's own two review collections, kept apart:
///  - "About me": what stylists wrote about me (visible ones, anonymised),
///    with a report action;
///  - "Written by me": my reviews of stylists, including those still waiting
///    to be published.
class MyReviewsScreen extends StatelessWidget {
  const MyReviewsScreen({this.repository, super.key});

  /// For tests; the app's repository otherwise.
  final AppointmentRepository? repository;

  @override
  Widget build(BuildContext context) {
    final repo = repository ?? getIt<AppointmentRepository>();
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: AppColors.grey100,
        appBar: AppBar(
          title: const AppText(
            text: 'My reviews',
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
          bottom: const TabBar(
            tabs: [
              Tab(key: Key('tab-about-me'), text: 'About me'),
              Tab(key: Key('tab-written-by-me'), text: 'Written by me'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _ReceivedTab(repository: repo),
            _WrittenTab(repository: repo),
          ],
        ),
      ),
    );
  }
}

class _ReceivedTab extends StatefulWidget {
  const _ReceivedTab({required this.repository});

  final AppointmentRepository repository;

  @override
  State<_ReceivedTab> createState() => _ReceivedTabState();
}

class _ReceivedTabState extends State<_ReceivedTab> {
  late Future<ApiResult<ReceivedCustomerReviews>> _future =
      widget.repository.getMyReceivedReviews();

  void _reload() {
    setState(() {
      _future = widget.repository.getMyReceivedReviews();
    });
  }

  Future<void> _report(CustomerReviewItem review) async {
    final id = review.id;
    if (id == null) return;
    final message = await AppHelper.showCustomModalBottomSheet<String>(
      context: context,
      isDarkMode: false,
      modal: ReportReviewSheet(
        onSubmit: (reason, details) async {
          final result = await widget.repository.reportReceivedReview(
            id,
            reason: reason,
            details: details,
          );
          return result.when(
            success: (_) => null,
            failure: (error) => DomainError.from(
              error,
              fallback: 'Your report could not be sent. Please try again.',
            ).message,
          );
        },
      ),
    );
    if (message != null && mounted) {
      AppHelper.showSnackBar(context, message: message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ApiResult<ReceivedCustomerReviews>>(
      future: _future,
      builder: (context, snapshot) {
        final result = snapshot.data;
        if (result == null) {
          return const Center(
            child: CircularProgressIndicator(key: Key('my-reviews-loading')),
          );
        }
        return result.when(
          failure: (error) => ReviewsLoadError(
            message: DomainError.from(
              error,
              fallback: "We couldn't load your reviews.",
            ).message,
            onRetry: _reload,
          ),
          success: (data) => RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                ReviewSectionCard(
                  title: 'Your rating from stylists',
                  child: RatingSummaryView(
                    summary: data.summary,
                    emptyText: 'No stylist has reviewed you yet.',
                  ),
                ),
                if (data.reviews.items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: AppText(
                      key: Key('received-empty'),
                      text: 'Reviews stylists write about you after a '
                          'completed booking appear here.',
                      color: AppColors.grey3,
                      letterSpacing: 0,
                    ),
                  ),
                for (final review in data.reviews.items)
                  CustomerReviewCard(
                    review: review,
                    trailing: review.id == null
                        ? null
                        : TextButton(
                            key: Key('report-review-${review.id}'),
                            onPressed: () => _report(review),
                            child: const Text('Report'),
                          ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _WrittenTab extends StatefulWidget {
  const _WrittenTab({required this.repository});

  final AppointmentRepository repository;

  @override
  State<_WrittenTab> createState() => _WrittenTabState();
}

class _WrittenTabState extends State<_WrittenTab> {
  late Future<ApiResult<WrittenStylistReviewPage>> _future =
      widget.repository.getMyWrittenReviews();

  void _reload() {
    setState(() {
      _future = widget.repository.getMyWrittenReviews();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ApiResult<WrittenStylistReviewPage>>(
      future: _future,
      builder: (context, snapshot) {
        final result = snapshot.data;
        if (result == null) {
          return const Center(child: CircularProgressIndicator());
        }
        return result.when(
          failure: (error) => ReviewsLoadError(
            message: DomainError.from(
              error,
              fallback: "We couldn't load your reviews.",
            ).message,
            onRetry: _reload,
          ),
          success: (page) => page.items.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: AppText(
                      key: Key('written-empty'),
                      text: "You haven't reviewed a stylist yet.",
                      color: AppColors.grey3,
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    for (final review in page.items) _WrittenCard(review),
                  ],
                ),
        );
      },
    );
  }
}

class _WrittenCard extends StatelessWidget {
  const _WrittenCard(this.review);

  static final _date = DateFormat('d MMM yyyy');

  final WrittenStylistReview review;

  @override
  Widget build(BuildContext context) {
    final who = [review.businessName, review.stylistName]
        .whereType<String>()
        .join(' · ');
    final visibleFrom = review.visibleFrom;
    return Container(
      key: const Key('written-review-card'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppText(
            text: who.isEmpty ? 'Stylist' : who,
            fontWeight: FontWeight.w600,
          ),
          if (review.service != null)
            AppText(
              text: review.service!,
              fontSize: 12,
              color: AppColors.grey3,
            ),
          const SizedBox(height: 6),
          RatingStars(rating: review.rating.toDouble(), size: 14),
          if (review.comment != null) ...[
            const SizedBox(height: 6),
            AppText(text: review.comment!, fontSize: 13, letterSpacing: 0),
          ],
          if (!review.published) ...[
            const SizedBox(height: 6),
            AppText(
              key: const Key('written-review-pending'),
              text: visibleFrom == null
                  ? 'Shared once your stylist has reviewed you too.'
                  : 'Shared once your stylist has reviewed you too, or on '
                      '${_date.format(visibleFrom.toLocal())}.',
              fontSize: 11,
              color: AppColors.warningText,
              letterSpacing: 0,
            ),
          ],
        ],
      ),
    );
  }
}
