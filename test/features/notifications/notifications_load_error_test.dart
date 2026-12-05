import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/models/server_error.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/notifications_list/notifications_list.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/widgets/list_load_error.dart';
import 'package:snip_fair/features/notifications/cubit/notifications_cubit.dart';
import 'package:snip_fair/features/notifications/views/notifications_screen.dart';

class _MockProfileRepository extends Mock implements ProfileRepository {}

NotificationsList _empty() =>
    NotificationsList.fromJson({'data': <dynamic>[], 'next_cursor': null});

Future<void> _pump(WidgetTester tester, NotificationsCubit cubit) async {
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(402, 874),
      builder: (_, __) => MaterialApp(
        home: BlocProvider.value(
          value: cubit,
          child: const NotificationsScreen(),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  late _MockProfileRepository repo;
  late NotificationsCubit cubit;

  setUp(() {
    repo = _MockProfileRepository();
    when(() => repo.getUnreadNotificationsCount())
        .thenAnswer((_) async => const ApiResult.success(data: 0));
    cubit = NotificationsCubit(repo);
  });

  tearDown(() => cubit.close());

  testWidgets('a failed first load shows an error with Retry, not "empty"',
      (tester) async {
    when(
      () => repo.getNotifications(
        page: any(named: 'page'),
        perPage: any(named: 'perPage'),
      ),
    ).thenAnswer(
      (_) async =>
          const ApiResult.failure(error: RemoteException.timeoutError()),
    );
    await cubit.fetchNotifications(isInitial: true);
    await _pump(tester, cubit);

    expect(find.byType(ListLoadError), findsOneWidget);
    expect(find.text('No Notifications Items'), findsNothing);
    expect(find.text(ListLoadError.fallbackMessage), findsOneWidget);

    // Retry re-runs the load; a success with no rows is then "empty".
    when(
      () => repo.getNotifications(
        page: any(named: 'page'),
        perPage: any(named: 'perPage'),
      ),
    ).thenAnswer((_) async => ApiResult.success(data: _empty()));
    await tester.tap(find.byKey(const Key('list_load_error_retry')));
    await tester.pump();
    await tester.pump();

    verify(
      () => repo.getNotifications(
        page: any(named: 'page'),
        perPage: any(named: 'perPage'),
      ),
    ).called(2);
    expect(find.byType(ListLoadError), findsNothing);
    expect(find.text('No Notifications Items'), findsOneWidget);
  });

  testWidgets('a successful empty load still shows the empty state',
      (tester) async {
    when(
      () => repo.getNotifications(
        page: any(named: 'page'),
        perPage: any(named: 'perPage'),
      ),
    ).thenAnswer((_) async => ApiResult.success(data: _empty()));
    await cubit.fetchNotifications(isInitial: true);
    await _pump(tester, cubit);

    expect(find.text('No Notifications Items'), findsOneWidget);
    expect(find.byType(ListLoadError), findsNothing);
  });

  testWidgets('the error never shows internals, only a friendly message',
      (tester) async {
    when(
      () => repo.getNotifications(
        page: any(named: 'page'),
        perPage: any(named: 'perPage'),
      ),
    ).thenAnswer(
      (_) async => ApiResult.failure(
        error: RemoteException.unexpectedError(
          StateError('Null check operator used on a null value'),
        ),
      ),
    );
    await cubit.fetchNotifications(isInitial: true);
    await _pump(tester, cubit);

    expect(find.textContaining('Null check'), findsNothing);
    expect(find.textContaining('RemoteException'), findsNothing);
    expect(find.text(ListLoadError.fallbackMessage), findsOneWidget);
  });

  testWidgets('a server message (e.g. 503 with a message) is shown as is',
      (tester) async {
    when(
      () => repo.getNotifications(
        page: any(named: 'page'),
        perPage: any(named: 'perPage'),
      ),
    ).thenAnswer(
      (_) async => const ApiResult.failure(
        error: RemoteException.serverError(
          503,
          ServerError(message: 'We are down for maintenance.'),
        ),
      ),
    );
    await cubit.fetchNotifications(isInitial: true);
    await _pump(tester, cubit);

    expect(find.text('We are down for maintenance.'), findsOneWidget);
  });
}
