import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snip_fair/core/data/models/remote/simple_response.dart';
import 'package:snip_fair/core/data/models/server_error.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/user/user.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/presentation/widgets/startup_connection_error.dart';
import 'package:snip_fair/core/services/notification_service.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/core/utils/preferences/access_token_store.dart';
import 'package:snip_fair/core/utils/preferences/app_preferences.dart';
import 'package:snip_fair/core/utils/preferences/config/shared_pref_key.dart';

class _MockProfileRepository extends Mock implements ProfileRepository {}

const _user = User(id: 5, role: 'customer', name: 'Ada');

RemoteException _status(int code) => RemoteException.serverError(
      code,
      const ServerError(message: 'Unauthenticated.'),
    );

void main() {
  late _MockProfileRepository repo;
  late LocalKeyStorage storage;
  late AccessTokenStore tokens;
  late SessionStatusHolder session;
  late List<String> calls;
  late bool permissionGranted;
  late NotificationService notifications;

  setUp(() async {
    SharedPreferences.setMockInitialValues({SharedPrefKey.installMarker: true});
    final prefs = await SharedPreferences.getInstance();
    tokens = AccessTokenStore.inMemory('11|live-token');
    storage = LocalKeyStorage(prefs, tokenStore: tokens);
    session = SessionStatusHolder();
    calls = [];
    permissionGranted = true;
    notifications = NotificationService.forTesting(
      requestPermission: () async {
        calls.add('requestPermission');
        return permissionGranted;
      },
      getToken: () async {
        calls.add('getToken');
        return 'fcm-token';
      },
      deleteToken: () async => calls.add('deleteToken'),
    );
    repo = _MockProfileRepository();
    when(repo.getPlatformSettings).thenAnswer(
      (_) async => ApiResult.failure(error: RemoteException.timeoutError()),
    );
    when(() => repo.updateUser(fcmToken: any(named: 'fcmToken'))).thenAnswer(
      (_) async {
        calls.add('updateUser');
        return ApiResult.success(data: SimpleResponse.fromJson({}));
      },
    );
  });

  AppCubit build({
    Future<void> Function()? stopLocationSharing,
    Duration? serverLogoutTimeout,
  }) {
    final cubit = AppCubit(
      repo,
      sessionStatus: session,
      notifications: notifications,
      localStorage: storage,
      stopLocationSharing: stopLocationSharing ?? () async {},
      serverLogoutTimeout: serverLogoutTimeout,
    );
    addTearDown(cubit.close);
    return cubit;
  }

  group('cold start (fix: offline start logged users out)', () {
    for (final entry in <String, RemoteException>{
      'no connection': RemoteException.noInternetError(),
      'timeout': RemoteException.timeoutError(),
      '500': _status(500),
      '503 without body': RemoteException.httpError(503),
    }.entries) {
      test('${entry.key}: keeps the token and shows connection error',
          () async {
        when(repo.getUser).thenAnswer(
          (_) async => ApiResult.failure(error: entry.value),
        );
        final cubit = build();

        await cubit.onAppStarted();
        await pumpEventQueue();

        expect(cubit.state.status, AuthStatus.connectionError);
        expect(storage.accessToken, '11|live-token');
        expect(session.isAuthenticated, isFalse);
        // markExpired is not reachable: nothing signs out.
        expect(session.markExpired(), isFalse);
      });
    }

    test('401: unauthenticated and the dead token is removed', () async {
      when(repo.getUser).thenAnswer(
        (_) async => ApiResult.failure(error: _status(401)),
      );
      final cubit = build();

      await cubit.onAppStarted();
      await pumpEventQueue();

      expect(cubit.state.status, AuthStatus.unAuthenticated);
      expect(storage.accessToken, isNull);
    });

    test('no stored token: unauthenticated without a request', () async {
      await storage.deleteAccessToken();
      final cubit = build();

      await cubit.onAppStarted();

      expect(cubit.state.status, AuthStatus.unAuthenticated);
      verifyNever(repo.getUser);
    });

    test('Retry after a connection error loads the session', () async {
      var online = false;
      when(repo.getUser).thenAnswer(
        (_) async => online
            ? const ApiResult.success(data: _user)
            : ApiResult.failure(error: RemoteException.noInternetError()),
      );
      final cubit = build();
      await cubit.onAppStarted();
      expect(cubit.state.status, AuthStatus.connectionError);

      online = true;
      await cubit.retryStartup();
      await pumpEventQueue();

      expect(cubit.state.status, AuthStatus.authenticated);
      expect(cubit.state.user.id, 5);
    });

    test('a failed re-check of a running session stays signed in', () async {
      when(repo.getUser)
          .thenAnswer((_) async => const ApiResult.success(data: _user));
      final cubit = build();
      await cubit.onAppStarted();
      await pumpEventQueue();
      expect(cubit.state.status, AuthStatus.authenticated);

      when(repo.getUser).thenAnswer(
        (_) async => ApiResult.failure(error: RemoteException.timeoutError()),
      );
      final seen = <AuthStatus>[];
      final sub = cubit.stream.listen((s) => seen.add(s.status));
      addTearDown(sub.cancel);
      cubit.onUpdateUser();
      await pumpEventQueue();

      expect(cubit.state.status, AuthStatus.authenticated);
      expect(seen, isNot(contains(AuthStatus.unAuthenticated)));
      expect(storage.accessToken, '11|live-token');
    });
  });

  group('push permission (asked on the main screen, not at start-up)', () {
    test('sign-in itself never asks for permission', () async {
      when(repo.getUser)
          .thenAnswer((_) async => const ApiResult.success(data: _user));
      final cubit = build();

      await cubit.onAppStarted();
      await pumpEventQueue();

      expect(calls, isNot(contains('requestPermission')));
    });

    test('granted: the FCM token is registered (once)', () async {
      when(repo.getUser)
          .thenAnswer((_) async => const ApiResult.success(data: _user));
      final cubit = build();
      await cubit.onAppStarted();
      await pumpEventQueue();
      calls.clear();

      await cubit.enablePushNotifications();

      expect(calls, ['requestPermission', 'getToken']);
      // Already registered at sign-in with the same token: not resent.
      verify(() => repo.updateUser(fcmToken: 'fcm-token')).called(1);
    });

    test('not signed in: no prompt', () async {
      final cubit = build()..setGuestUser();

      await cubit.enablePushNotifications();

      expect(calls, isEmpty);
    });

    test('denied: no token registration', () async {
      permissionGranted = false;
      when(repo.getUser)
          .thenAnswer((_) async => const ApiResult.success(data: _user));
      final cubit = build();
      await cubit.onAppStarted();
      await pumpEventQueue();
      calls.clear();

      await cubit.enablePushNotifications();

      expect(calls, ['requestPermission']);
    });
  });

  group('logout (fix: blocked on the network)', () {
    setUp(() {
      when(repo.getUser)
          .thenAnswer((_) async => const ApiResult.success(data: _user));
    });

    test(
        'clears local state before the server answers, then logs out '
        'with the old token', () async {
      final server = Completer<ApiResult<SimpleResponse>>();
      when(() => repo.logout(accessToken: any(named: 'accessToken')))
          .thenAnswer((_) => server.future);
      final cubit = build();
      await cubit.onAppStarted();
      await pumpEventQueue();

      await cubit.onLogout();

      expect(cubit.state.status, AuthStatus.unAuthenticated);
      expect(storage.accessToken, isNull);
      expect(calls, contains('deleteToken'));
      verify(() => repo.logout(accessToken: '11|live-token')).called(1);
      expect(server.isCompleted, isFalse, reason: 'not awaited');

      server.complete(ApiResult.success(data: SimpleResponse.fromJson({})));
      await cubit.pendingServerLogout;
    });

    test('a hanging server logout is abandoned after the timeout', () async {
      when(() => repo.logout(accessToken: any(named: 'accessToken')))
          .thenAnswer((_) => Completer<ApiResult<SimpleResponse>>().future);
      final cubit = build(serverLogoutTimeout: Duration.zero);
      await cubit.onAppStarted();
      await pumpEventQueue();

      await cubit.onLogout();
      await cubit.pendingServerLogout; // completes despite the hang

      expect(cubit.state.status, AuthStatus.unAuthenticated);
    });

    test('location sharing stops while the token is still stored', () async {
      when(() => repo.logout(accessToken: any(named: 'accessToken')))
          .thenAnswer(
        (_) async => ApiResult.success(data: SimpleResponse.fromJson({})),
      );
      String? tokenWhenStopping;
      final cubit = build(
        stopLocationSharing: () async =>
            tokenWhenStopping = storage.accessToken,
      );
      await cubit.onAppStarted();
      await pumpEventQueue();

      await cubit.onLogout();

      expect(tokenWhenStopping, '11|live-token');
    });
  });

  testWidgets('connection error screen: Retry calls back', (tester) async {
    var retried = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: StartupConnectionErrorScreen(onRetry: () => retried++),
      ),
    );

    expect(find.text(StartupConnectionErrorScreen.title), findsOneWidget);
    await tester.tap(find.byKey(const Key('startup_connection_error_retry')));

    expect(retried, 1);
  });
}
