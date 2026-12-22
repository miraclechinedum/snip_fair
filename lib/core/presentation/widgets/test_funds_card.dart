import 'package:flutter/material.dart';
import 'package:snip_fair/core/domain/entities/test_funds/test_funds.dart';
import 'package:snip_fair/core/presentation/widgets/app_text.dart';
import 'package:snip_fair/core/utils/app_extensions.dart';

/// Test funds of an account enrolled in app testing, shown apart from the real
/// wallet: its own card, its own balance and its own ledger (in a sheet), so
/// test entries are never mixed into the real transaction history.
///
/// Renders nothing when [testFunds] is null — which is the case for every
/// account the server has not enrolled. Offers no withdraw/transfer action.
class TestFundsCard extends StatelessWidget {
  const TestFundsCard({required this.testFunds, super.key});

  final TestFunds? testFunds;

  static const _amber = Color(0xFFB45309);
  static const _amberBg = Color(0xFFFFFBEB);
  static const _amberBorder = Color(0xFFF59E0B);

  @override
  Widget build(BuildContext context) {
    final funds = testFunds;
    if (funds == null) return const SizedBox.shrink();

    return Container(
      key: const Key('test_funds_card'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _amberBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _amberBorder, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.science_outlined, color: _amber, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: AppText(
                  key: const Key('test_funds_label'),
                  text: funds.label,
                  color: _amber,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppText(
                      key: const Key('test_funds_balance'),
                      text: funds.balance.formatAmount(),
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: _amber,
                    ),
                    const AppText(
                      text: 'Test Funds',
                      fontSize: 12,
                      color: _amber,
                    ),
                  ],
                ),
              ),
              TextButton(
                key: const Key('test_funds_ledger_button'),
                onPressed: () => _showLedger(context, funds),
                style: TextButton.styleFrom(foregroundColor: _amber),
                child: Text('Test ledger (${funds.entries.length})'),
              ),
            ],
          ),
          if (funds.description.isNotEmpty) ...[
            const SizedBox(height: 4),
            AppText(
              text: funds.description,
              fontSize: 11,
              color: _amber,
            ),
          ],
        ],
      ),
    );
  }

  void _showLedger(BuildContext context, TestFunds funds) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.7,
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppText(
                  text: funds.label,
                  color: _amber,
                  fontWeight: FontWeight.w700,
                ),
                const SizedBox(height: 4),
                const AppText(
                  text: 'Test ledger only — these entries are not part of '
                      'your real transaction history.',
                  fontSize: 12,
                ),
                const SizedBox(height: 12),
                if (funds.entries.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: AppText(text: 'No test entries yet'),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      key: const Key('test_funds_ledger'),
                      shrinkWrap: true,
                      itemCount: funds.entries.length,
                      separatorBuilder: (_, __) => const Divider(height: 12),
                      itemBuilder: (_, i) => _EntryRow(entry: funds.entries[i]),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _ymd(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.entry});

  final TestFundsEntry entry;

  @override
  Widget build(BuildContext context) {
    final positive = entry.amount >= 0;
    final amount = entry.amount.abs().formatAmount();
    final date = entry.createdAt?.toLocal();
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppText(text: entry.label, fontWeight: FontWeight.w600),
              if (entry.reference != null || date != null)
                AppText(
                  text: [
                    if (entry.reference != null) entry.reference!,
                    if (date != null) _ymd(date),
                  ].join(' · '),
                  fontSize: 11,
                  color: Colors.black54,
                ),
            ],
          ),
        ),
        AppText(
          text: '${positive ? '+' : '−'}$amount',
          fontWeight: FontWeight.w600,
          color: positive ? const Color(0xFF047857) : const Color(0xFFB91C1C),
        ),
      ],
    );
  }
}
