import 'package:flutter/material.dart';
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

/// Reviews customers wrote about the signed-in stylist (published only, the
/// backend decides), each with a Report action. Reporting never hides a
/// review: Snipfair's moderators decide.
class StylistReviewsScreen extends StatefulWidget {
  const StylistReviewsScreen({this.repository, super.key});

  /// For tests; the app's repository otherwise.
  final AppointmentRepository? repository;

  @override
  State<StylistReviewsScreen> createState() => _StylistReviewsScreenState();
}

class _StylistReviewsScreenState extends State<StylistReviewsScreen> {
  late final AppointmentRepository _repository =
      widget.repository ?? getIt<AppointmentRepository>();
  late Future<ApiResult<CustomerReviewPage>> _future =
      _repository.getStylistReceivedReviews();

  void _reload() {
    setState(() {
      _future = _repository.getStylistReceivedReviews();
    });
  }

  Future<void> _report(int id) async {
    final message = await AppHelper.showCustomModalBottomSheet<String>(
      context: context,
      isDarkMode: false,
      modal: ReportReviewSheet(
        onSubmit: (reason, details) async {
          final result = await _repository.reportStylistReview(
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
    return Scaffold(
      backgroundColor: AppColors.grey100,
      appBar: AppBar(
        title: const AppText(
          text: 'Reviews about me',
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
      ),
      body: FutureBuilder<ApiResult<CustomerReviewPage>>(
        future: _future,
        builder: (context, snapshot) {
          final result = snapshot.data;
          if (result == null) {
            return const Center(
              child: CircularProgressIndicator(
                key: Key('stylist-reviews-loading'),
              ),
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
            success: (page) => page.items.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: AppText(
                        key: Key('stylist-reviews-empty'),
                        text: 'Reviews customers write about you after a '
                            'completed booking appear here.',
                        textAlign: TextAlign.center,
                        color: AppColors.grey3,
                        letterSpacing: 0,
                      ),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: () async => _reload(),
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        for (final review in page.items)
                          CustomerReviewCard(
                            review: review,
                            trailing: review.id == null
                                ? null
                                : TextButton(
                                    key: Key(
                                      'report-stylist-review-${review.id}',
                                    ),
                                    onPressed: () => _report(review.id!),
                                    child: const Text('Report'),
                                  ),
                          ),
                      ],
                    ),
                  ),
          );
        },
      ),
    );
  }
}
