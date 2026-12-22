import 'package:flutter/material.dart';
import 'package:snip_fair/core/presentation/theme/app_colors.dart';
import 'package:snip_fair/core/presentation/widgets/app_text.dart';

/// Reports one review to Snipfair (never hides it by itself). Pops with a
/// confirmation message when the report was accepted. Used by customers (a
/// stylist's review about them) and stylists (a customer's review about them).
class ReportReviewSheet extends StatefulWidget {
  const ReportReviewSheet({required this.onSubmit, super.key});

  /// Returns an error message, or null when the report was accepted.
  final Future<String?> Function(String reason, String? details) onSubmit;

  @override
  State<ReportReviewSheet> createState() => _ReportReviewSheetState();
}

class _ReportReviewSheetState extends State<ReportReviewSheet> {
  static const _reasons = {
    'inaccurate': 'It is inaccurate',
    'offensive': 'It is offensive',
    'personal_information': 'It shares personal information',
    'harassment': 'It is harassment',
    'not_my_booking': 'This was not my booking',
    'other': 'Something else',
  };

  String _reason = 'inaccurate';
  final _details = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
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
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const AppText(
              text: 'Report this review',
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
            const SizedBox(height: 4),
            const AppText(
              text: 'Our team reviews every report. The review stays '
                  'visible unless it breaks our rules.',
              fontSize: 12,
              color: AppColors.grey3,
              letterSpacing: 0,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final entry in _reasons.entries)
                  ChoiceChip(
                    key: Key('report-reason-${entry.key}'),
                    label: Text(entry.value),
                    selected: _reason == entry.key,
                    onSelected: _busy
                        ? null
                        : (_) => setState(() => _reason = entry.key),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _details,
              maxLength: 1000,
              maxLines: 3,
              decoration: const InputDecoration(
                hintText: 'Details (optional)',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error != null)
              AppText(text: _error!, color: AppColors.dangerText),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('report-submit'),
                onPressed: _busy
                    ? null
                    : () async {
                        setState(() {
                          _busy = true;
                          _error = null;
                        });
                        final error =
                            await widget.onSubmit(_reason, _details.text);
                        if (!mounted) return;
                        if (error == null) {
                          Navigator.of(this.context).pop(
                            'Thanks. Our team will look at this review.',
                          );
                        } else {
                          setState(() {
                            _busy = false;
                            _error = error;
                          });
                        }
                      },
                child: Text(_busy ? 'Sending…' : 'Send report'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
