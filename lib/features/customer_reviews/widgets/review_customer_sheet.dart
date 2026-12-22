import 'package:flutter/material.dart';
import 'package:snip_fair/core/domain/entities/customer_reviews/customer_reviews.dart';
import 'package:snip_fair/core/presentation/theme/app_colors.dart';
import 'package:snip_fair/core/presentation/widgets/app_text.dart';
import 'package:snip_fair/core/presentation/widgets/buttons/custom_button.dart';

/// The stylist reviews the customer after a completed booking: overall
/// experience plus respectfulness, punctuality and communication (1-5 each),
/// and an optional comment. [onSubmit] returns an error message, or null on
/// success.
class ReviewCustomerSheet extends StatefulWidget {
  const ReviewCustomerSheet({required this.onSubmit, super.key});

  final Future<String?> Function(StylistCustomerReviewInput input) onSubmit;

  @override
  State<ReviewCustomerSheet> createState() => _ReviewCustomerSheetState();
}

class _ReviewCustomerSheetState extends State<ReviewCustomerSheet> {
  final Map<String, int> _ratings = {};
  final _comment = TextEditingController();
  bool _busy = false;
  String? _error;

  bool get _complete =>
      CustomerRatingCategory.all.every((key) => (_ratings[key] ?? 0) > 0);

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.onSubmit(
      StylistCustomerReviewInput(
        overall: _ratings[CustomerRatingCategory.overall]!,
        respectfulness: _ratings[CustomerRatingCategory.respectfulness]!,
        punctuality: _ratings[CustomerRatingCategory.punctuality]!,
        communication: _ratings[CustomerRatingCategory.communication]!,
        comment: _comment.text,
      ),
    );
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppText(
              text: 'Review your customer',
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
            const SizedBox(height: 6),
            const AppText(
              text: 'Your review is shared when your customer has reviewed '
                  'you too, or after 14 days. Other stylists see it without '
                  'your name when this customer books with them.',
              fontSize: 12,
              color: AppColors.grey3,
              letterSpacing: 0,
            ),
            const SizedBox(height: 12),
            for (final key in CustomerRatingCategory.all)
              _CategoryRow(
                categoryKey: key,
                label: CustomerRatingCategory.label(key),
                value: _ratings[key] ?? 0,
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _ratings[key] = value),
              ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('review-customer-comment'),
              controller: _comment,
              maxLength: 1000,
              maxLines: 3,
              enabled: !_busy,
              decoration: const InputDecoration(
                hintText: 'Anything other stylists should know (optional)',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error != null) ...[
              AppText(
                key: const Key('review-customer-error'),
                text: _error!,
                color: AppColors.dangerText,
                fontSize: 13,
              ),
              const SizedBox(height: 8),
            ],
            CustomButton(
              key: const Key('review-customer-submit'),
              title: 'Submit review',
              isLoading: _busy,
              onPressed: _complete && !_busy ? _submit : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.categoryKey,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String categoryKey;
  final String label;
  final int value;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: AppText(text: label)),
        for (var i = 1; i <= 5; i++)
          IconButton(
            key: Key('rate-$categoryKey-$i'),
            visualDensity: VisualDensity.compact,
            tooltip: '$label $i of 5',
            onPressed: onChanged == null ? null : () => onChanged!(i),
            icon: Icon(
              i <= value ? Icons.star_rounded : Icons.star_border_rounded,
              color: Colors.amber.shade700,
            ),
          ),
      ],
    );
  }
}
