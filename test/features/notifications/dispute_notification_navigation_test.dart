import 'package:auto_route/auto_route.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/domain/entities/notifications_list/notification_datum.dart';
import 'package:snip_fair/core/domain/entities/user/user.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/routing/routes.gr.dart';
import 'package:snip_fair/features/notifications/views/notifications_screen.dart';

class _MockAppCubit extends MockCubit<AppState> implements AppCubit {}

class _MockRouter extends Mock implements StackRouter {}

void main() {
  late _MockAppCubit appCubit;
  late _MockRouter router;

  setUpAll(() => registerFallbackValue(const DisputesRoute()));

  setUp(() {
    appCubit = _MockAppCubit();
    router = _MockRouter();
    when(() => router.push<Object?>(any())).thenAnswer((_) async => null);
  });

  for (final role in ['customer', 'stylist']) {
    testWidgets(
        '$role: a dispute notification opens the native Disputes screen',
        (tester) async {
      when(() => appCubit.state).thenReturn(
        AppState.authenticated(user: User(role: role)),
      );
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, __) => BlocProvider<AppCubit>.value(
            value: appCubit,
            child: MaterialApp(
              home: StackRouterScope(
                controller: router,
                stateHash: 0,
                child: Scaffold(
                  body: NotificationTile(
                    notification: NotificationDatum(
                      id: 7,
                      type: 'dispute',
                      typeIdentifier: 12,
                      title: 'Dispute updated',
                      description: 'Your dispute has a new reply.',
                      isRead: true,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Dispute updated'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View'));
      await tester.pumpAndSettle();

      final pushed =
          verify(() => router.push<Object?>(captureAny())).captured.single;
      expect(pushed, isA<DisputesRoute>());
    });
  }
}
