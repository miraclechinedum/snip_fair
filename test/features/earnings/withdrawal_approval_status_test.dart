import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/core/domain/entities/customer_wallet_transaction_list/datum.dart';
import 'package:snip_fair/core/domain/entities/withdrawal/withdrawal_status.dart';
import 'package:snip_fair/core/presentation/theme/app_colors.dart';
import 'package:snip_fair/features/account/seller/earnings/views/seller_earning_screen.dart';

/// Withdrawals now wait for Snipfair's approval before anything is sent to
/// the payout provider. Laravel sends each withdrawal row's client-safe
/// `withdrawal_status`; the stylist must be able to tell "awaiting approval"
/// from "approved", "processing" and "sent", and must never read an approved
/// or processing request as money already in the bank.
void main() {
  UserTransaction walletRow(
    String? clientStatus, {
    String status = 'pending',
  }) =>
      UserTransaction.fromJson({
        'id': 7,
        'type': 'withdraw',
        'amount': 150.0,
        'status': status,
        'reference': 'WDR-42',
        if (clientStatus != null) 'withdrawal_status': clientStatus,
      });

  group('withdrawal_status is read from both transaction sources', () {
    test('GET /wallet/transactions rows', () {
      expect(
        walletRow('awaiting_approval').withdrawalClientStatus,
        'awaiting_approval',
      );
      expect(walletRow(null).withdrawalClientStatus, isNull);
    });

    test('GET /stylist/earnings rows', () {
      final row = UserTransaction.fromEarningsRow({
        'id': 7,
        'purpose': 'Withdraw',
        'name': 'Me',
        'requestId': 'WDR-42',
        'amount': '150.00',
        'status': 'Pending',
        'requestTime': 'Dec 08, 2026, 10:15:00',
        'source': 'transaction',
        'withdrawal_status': 'awaiting_approval',
      })!;
      expect(row.isWithdrawal, isTrue);
      expect(row.withdrawalClientStatus, 'awaiting_approval');
      expect(transactionStatusLabel(row), 'Awaiting approval');
    });
  });

  group('labels', () {
    test('each client status has its own label', () {
      final labels = {
        for (final s in [
          'awaiting_approval',
          'pending',
          'processing',
          'paid',
          'failed',
          'under_review',
          'reversed',
          'closed',
        ])
          s: transactionStatusLabel(walletRow(s)),
      };
      expect(labels, {
        'awaiting_approval': 'Awaiting approval',
        'pending': 'Approved · not yet sent',
        'processing': 'Processing',
        'paid': withdrawalSentLabel,
        'failed': 'Failed',
        'under_review': 'Needs attention',
        'reversed': 'Reversed',
        'closed': 'Closed',
      });
    });

    test('only `paid` is described as sent; nothing claims it was received',
        () {
      for (final s in [
        'awaiting_approval',
        'pending',
        'processing',
        'failed',
        'under_review',
        'reversed',
        'closed',
      ]) {
        final label = transactionStatusLabel(walletRow(s));
        expect(label, isNot(withdrawalSentLabel), reason: s);
        expect(label.toLowerCase(), isNot(contains('received')), reason: s);
        expect(label.toLowerCase(), isNot(contains('paid')), reason: s);
      }
    });

    test('a refunded failure says so when its refund row is loaded', () {
      expect(
        transactionStatusLabel(
          walletRow('failed'),
          refundedWithdrawalIds: {'42'},
        ),
        'Failed · Refunded',
      );
    });

    test('without withdrawal_status (older server) the row status is used', () {
      expect(transactionStatusLabel(walletRow(null)), 'Submitted');
      expect(
        transactionStatusLabel(walletRow(null, status: 'completed')),
        withdrawalSentLabel,
      );
    });

    test('an unknown client status falls back to the row status', () {
      expect(transactionStatusLabel(walletRow('something_new')), 'Submitted');
    });

    test('non-withdrawal rows ignore withdrawal_status', () {
      final earning = UserTransaction.fromJson({
        'id': 8,
        'type': 'earning',
        'amount': 90.0,
        'status': 'completed',
        'withdrawal_status': 'awaiting_approval',
      });
      expect(withdrawalClientStatusLabel(earning), isNull);
      expect(transactionStatusLabel(earning), 'completed');
    });
  });

  group('badge colour', () {
    test('green only once paid; orange while in progress; red when not paid',
        () {
      expect(
        SellerEarningScreen.transactionBadgeColor(walletRow('paid')),
        Colors.green,
      );
      for (final s in [
        'awaiting_approval',
        'pending',
        'processing',
        'under_review',
      ]) {
        expect(
          SellerEarningScreen.transactionBadgeColor(walletRow(s)),
          AppColors.contentColorOrange,
          reason: s,
        );
      }
      for (final s in ['failed', 'reversed', 'closed']) {
        expect(
          SellerEarningScreen.transactionBadgeColor(walletRow(s)),
          AppColors.contentColorRed,
          reason: s,
        );
      }
    });

    test('an approved legacy row (no client status) keeps its old colour', () {
      expect(
        SellerEarningScreen.transactionBadgeColor(
          walletRow(null, status: 'approved'),
        ),
        Colors.green,
      );
    });
  });
}
