import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/customer_wallet_transaction_list/customer_wallet_transaction_list.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/widgets/list_load_error.dart';
import 'package:snip_fair/features/account/customer/profile_management/cubit/customer_profile_mgt_cubit.dart';
import 'package:snip_fair/features/wallet/views/customer_wallet_screen.dart';

class _MockProfileRepository extends Mock implements ProfileRepository {}

CustomerWalletTransactionList _empty() =>
    CustomerWalletTransactionList.fromJson(
      {'data': <dynamic>[], 'next_cursor': null},
    );

Future<void> _pump(WidgetTester tester, CustomerProfileMgtCubit cubit) async {
  // A phone-sized screen (the design size).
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
  late _MockProfileRepository repo;
  late CustomerProfileMgtCubit cubit;

  void stubTransactions(ApiResult<CustomerWalletTransactionList> result) {
    when(
      () => repo.getWalletTransactions(
        page: any(named: 'page'),
        perPage: any(named: 'perPage'),
      ),
    ).thenAnswer((_) async => result);
  }

  setUp(() {
    repo = _MockProfileRepository();
    cubit = CustomerProfileMgtCubit(repo);
  });

  tearDown(() => cubit.close());

  testWidgets('a failed load shows an error with Retry, not "no transactions"',
      (tester) async {
    stubTransactions(
      const ApiResult.failure(error: RemoteException.noInternetError()),
    );
    await cubit.getWalletTransactions();
    await _pump(tester, cubit);

    expect(find.byType(ListLoadError), findsOneWidget);
    expect(find.text('No transactions found'), findsNothing);
    expect(find.text(ListLoadError.fallbackMessage), findsOneWidget);

    stubTransactions(ApiResult.success(data: _empty()));
    await tester.tap(find.byKey(const Key('list_load_error_retry')));
    await tester.pump();
    await tester.pump();

    verify(
      () => repo.getWalletTransactions(
        page: any(named: 'page'),
        perPage: any(named: 'perPage'),
      ),
    ).called(2);
    expect(find.byType(ListLoadError), findsNothing);
    expect(find.text('No transactions found'), findsOneWidget);
  });

  testWidgets('a successful empty load still shows "No transactions found"',
      (tester) async {
    stubTransactions(ApiResult.success(data: _empty()));
    await cubit.getWalletTransactions();
    await _pump(tester, cubit);

    expect(find.text('No transactions found'), findsOneWidget);
    expect(find.byType(ListLoadError), findsNothing);
  });
}
