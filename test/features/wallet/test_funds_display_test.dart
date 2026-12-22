import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/customer_wallet/customer_wallet.dart';
import 'package:snip_fair/core/domain/entities/customer_wallet_transaction_list/customer_wallet_transaction_list.dart';
import 'package:snip_fair/core/domain/entities/stylist_earnings/stylist_earnings.dart';
import 'package:snip_fair/core/domain/entities/test_funds/test_funds.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/widgets/test_funds_card.dart';
import 'package:snip_fair/features/account/customer/profile_management/cubit/customer_profile_mgt_cubit.dart';
import 'package:snip_fair/features/wallet/views/customer_wallet_screen.dart';

class _MockProfileRepository extends Mock implements ProfileRepository {}

/// Shaped like production `GET /wallet` for #310: real R25.00, real escrow
/// R30,150.00, and the R1,000 test credit (entry 1) in its own block.
Map<String, dynamic> _walletJson({bool withTestFunds = true}) => {
      'balance': 25,
      'escrow_balance': 30150,
      'stats': {'current_balance': 25, 'total_topups': 0, 'total_refunds': 0},
      if (withTestFunds)
        'test_funds': {
          'balance': 1000,
          'currency': 'ZAR',
          'withdrawable': false,
          'label': 'TEST FUNDS — NOT WITHDRAWABLE',
          'description': 'For app testing only. Test funds cannot be '
              'withdrawn, transferred, paid out or used outside test '
              'bookings.',
          'entries': [
            {
              'id': 1,
              'type': 'credit',
              'label': 'Test credit',
              'amount': 1000,
              'balance_after': 1000,
              'reference': 'TESTFUNDS-USER310-INITIAL-20261206',
              'appointment_id': null,
              'created_at': '2026-12-06T12:30:00+02:00',
            },
          ],
        },
    };

/// Eight real ledger rows (the "Transactions 8" on the screen).
CustomerWalletTransactionList _realTransactions() =>
    CustomerWalletTransactionList.fromJson({
      'data': [
        for (var i = 1; i <= 8; i++)
          {
            'id': i,
            'user_id': 310,
            'amount': 10,
            'type': 'topup',
            'status': 'pending',
            'ref': 'TOPUP-$i',
            'description': 'Top up',
            'created_at': '2026-12-0${i % 5 + 1}T10:00:00Z',
            'updated_at': '2026-12-0${i % 5 + 1}T10:00:00Z',
          },
      ],
      'next_cursor': null,
    });

Future<void> _pump(WidgetTester tester, CustomerProfileMgtCubit cubit) async {
  tester.view
    ..physicalSize = const Size(1206, 2622)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(402, 874),
      builder: (_, __) => MaterialApp(
        home: BlocProvider.value(
          value: cubit,
          child: const CustomerWalletScreen(),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('parsing', () {
    test('test funds are parsed apart from the real balance and escrow', () {
      final wallet = CustomerWallet.fromJson(_walletJson());

      expect(wallet.balance, 25, reason: 'real balance unchanged');
      expect(wallet.stats?.currentBalance, 25);
      expect(wallet.escrowBalance, 30150);
      final funds = wallet.testFunds!;
      expect(funds.balance, 1000);
      expect(funds.withdrawable, isFalse);
      expect(funds.label, 'TEST FUNDS — NOT WITHDRAWABLE');
      expect(funds.entries, hasLength(1));
      expect(funds.entries.single.id, 1);
      expect(
        funds.entries.single.reference,
        'TESTFUNDS-USER310-INITIAL-20261206',
      );
      expect(funds.entries.single.amount, 1000);
    });

    test('an account that is not enrolled has no test funds', () {
      final wallet = CustomerWallet.fromJson(_walletJson(withTestFunds: false));
      expect(wallet.testFunds, isNull);
      expect(wallet.balance, 25);

      final explicitNull = CustomerWallet.fromJson(
        {..._walletJson(withTestFunds: false), 'test_funds': null},
      );
      expect(explicitNull.testFunds, isNull);
    });

    test('an unreadable test-funds block never breaks the real wallet', () {
      for (final bad in <dynamic>['1000', 5, <dynamic>[], {'label': 'x'}]) {
        final wallet = CustomerWallet.fromJson(
          {..._walletJson(withTestFunds: false), 'test_funds': bad},
        );
        expect(wallet.testFunds, isNull, reason: '$bad');
        expect(wallet.balance, 25);
        expect(wallet.escrowBalance, 30150);
      }
      // Decimal strings are read; a malformed entry is skipped, not fatal.
      final funds = TestFunds.tryParse({
        'balance': '1000.00',
        'entries': [
          {'id': 'x'},
          {'id': 2, 'amount': '-50.5', 'type': 'booking_payment'},
        ],
      })!;
      expect(funds.balance, 1000);
      expect(funds.label, TestFunds.defaultLabel);
      expect(funds.entries.single.amount, -50.5);
    });

    test('the earnings response carries test earnings separately', () {
      final earnings = StylistEarnings.fromJson({
        'statistics': null,
        'transactions': <dynamic>[],
        'test_funds': _walletJson()['test_funds'],
      });
      expect(earnings.testFunds?.balance, 1000);
      expect(earnings.transactions, isEmpty, reason: 'no test rows mixed in');

      final notEnrolled =
          StylistEarnings.fromJson({'transactions': <dynamic>[]});
      expect(notEnrolled.testFunds, isNull);
    });

    test('round-trips through toJson without touching the real fields', () {
      final again = CustomerWallet.fromJson(
        jsonDecode(jsonEncode(CustomerWallet.fromJson(_walletJson())))
            as Map<String, dynamic>,
      );
      expect(again.balance, 25);
      expect(again.escrowBalance, 30150);
      expect(again.testFunds?.balance, 1000);
      expect(again.testFunds?.entries.single.id, 1);
    });
  });

  group('wallet screen', () {
    late _MockProfileRepository repo;
    late CustomerProfileMgtCubit cubit;

    setUp(() {
      repo = _MockProfileRepository();
      cubit = CustomerProfileMgtCubit(repo);
      when(
        () => repo.getWalletTransactions(
          page: any(named: 'page'),
          perPage: any(named: 'perPage'),
        ),
      ).thenAnswer((_) async => ApiResult.success(data: _realTransactions()));
    });

    tearDown(() => cubit.close());

    Future<void> load(WidgetTester tester, Map<String, dynamic> json) async {
      when(() => repo.getWallet()).thenAnswer(
        (_) async => ApiResult.success(data: CustomerWallet.fromJson(json)),
      );
      await cubit.getWallet();
      await cubit.getWalletTransactions();
      await _pump(tester, cubit);
    }

    testWidgets(
        'the enrolled account sees R1,000 test funds apart from its real '
        'R25.00 balance and R30,150.00 escrow', (tester) async {
      await load(tester, _walletJson());

      expect(find.byKey(const Key('test_funds_card')), findsOneWidget);
      expect(find.text('TEST FUNDS — NOT WITHDRAWABLE'), findsOneWidget);
      expect(find.text('R1,000.00'), findsOneWidget);
      expect(find.text('Real Wallet Balance'), findsOneWidget);
      expect(find.text('Current Balance'), findsNothing);
      expect(find.text('R25.00'), findsOneWidget);
      expect(find.text('R30,150.00'), findsOneWidget);
      // The Transactions count and list are the real ledger only.
      expect(find.text('8'), findsOneWidget);
      expect(find.text('TESTFUNDS-USER310-INITIAL-20261206'), findsNothing);
      expect(find.text('Test credit'), findsNothing);

      // No withdraw / transfer action is offered on the test-funds card.
      final card = find.byKey(const Key('test_funds_card'));
      for (final word in ['Withdraw', 'Transfer', 'Payout', 'Request Payout']) {
        expect(
          find.descendant(of: card, matching: find.textContaining(word)),
          findsNothing,
        );
      }

      // The test ledger opens on its own sheet.
      await tester.tap(find.byKey(const Key('test_funds_ledger_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('test_funds_ledger')), findsOneWidget);
      expect(find.text('Test credit'), findsOneWidget);
      expect(find.text('+R1,000.00'), findsOneWidget);
      expect(
        find.textContaining('TESTFUNDS-USER310-INITIAL-20261206'),
        findsOneWidget,
      );
    });

    testWidgets('an unrelated account sees no test funds at all',
        (tester) async {
      await load(tester, _walletJson(withTestFunds: false));

      expect(find.byKey(const Key('test_funds_card')), findsNothing);
      expect(find.textContaining('TEST FUNDS'), findsNothing);
      expect(find.text('Current Balance'), findsOneWidget);
      expect(find.text('Real Wallet Balance'), findsNothing);
      expect(find.text('R25.00'), findsOneWidget);
    });
  });

  testWidgets('the card renders nothing without test funds', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: TestFundsCard(testFunds: null))),
    );
    expect(find.byKey(const Key('test_funds_card')), findsNothing);
  });
}
