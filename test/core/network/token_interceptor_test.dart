import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/models/remote/simple_response.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/domain/entities/user/user.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/network/token_interceptor.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';

class _MockProfileRepository extends Mock implements ProfileRepository {}

/// Answers every request locally and records it — never a real host.
class _RecordingAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      '{}',
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _token = 'test-token-not-real';

void main() {
  late SessionStatusHolder session;
  late _RecordingAdapter adapter;

  Dio dioWith(TokenInterceptor interceptor) =>
      Dio(BaseOptions(baseUrl: 'http://127.0.0.1:9/api'))
        ..httpClientAdapter = adapter
        ..interceptors.add(interceptor);

  setUp(() {
    session = SessionStatusHolder();
    adapter = _RecordingAdapter();
  });

  group('optionalAuth requests', () {
    TokenInterceptor optional({String? token = _token}) => TokenInterceptor(
          requireAuth: false,
          optionalAuth: true,
          session: session,
          readToken: () => token,
        );

    test('send the bearer token when the session is authenticated', () async {
      session.update(status: AuthStatus.authenticated, role: 'customer');
      await dioWith(optional()).get<dynamic>('/customer/stylist');

      expect(
        adapter.requests.single.headers['Authorization'],
        'Bearer $_token',
      );
    });

    for (final status in [
      AuthStatus.unknown,
      AuthStatus.guest,
      AuthStatus.unAuthenticated,
    ]) {
      test('send no token when the session is ${status.name}', () async {
        session.update(status: status);
        await dioWith(optional()).get<dynamic>('/customer/stylist');

        expect(adapter.requests.single.headers['Authorization'], isNull);
      });
    }

    test('send no token when none is stored, even if authenticated', () async {
      session.update(status: AuthStatus.authenticated, role: 'customer');
      await dioWith(optional(token: null)).get<dynamic>('/customer/stylist');

      expect(adapter.requests.single.headers['Authorization'], isNull);
    });

    test('read the registered holder (the live session) by default', () async {
      getIt
        ..allowReassignment = true
        ..registerSingleton<SessionStatusHolder>(session);
      addTearDown(getIt.reset);

      final interceptor = TokenInterceptor(
        requireAuth: false,
        optionalAuth: true,
        readToken: () => _token,
      );
      session.update(status: AuthStatus.authenticated, role: 'stylist');
      await dioWith(interceptor).get<dynamic>('/x');
      session.update(status: AuthStatus.guest);
      await dioWith(interceptor).get<dynamic>('/x');

      expect(adapter.requests[0].headers['Authorization'], 'Bearer $_token');
      expect(adapter.requests[1].headers['Authorization'], isNull);
    });
  });

  test('requireAuth requests always carry the stored token', () async {
    final interceptor = TokenInterceptor(
      requireAuth: true,
      session: session,
      readToken: () => _token,
    );
    await dioWith(interceptor).get<dynamic>('/user');

    expect(adapter.requests.single.headers['Authorization'], 'Bearer $_token');
  });

  group('SessionStatusHolder fed by the real AppCubit', () {
    late _MockProfileRepository repo;

    setUp(() {
      repo = _MockProfileRepository();
      when(repo.getUser).thenAnswer(
        (_) async =>
            const ApiResult.success(data: User(id: 5, role: 'stylist')),
      );
      when(
        () => repo.updateUser(fcmToken: any(named: 'fcmToken')),
      ).thenAnswer(
        (_) async => ApiResult.success(data: SimpleResponse.fromJson({})),
      );
    });

    test('becomes authenticated with the user role', () async {
      final cubit = AppCubit(repo, sessionStatus: session);
      addTearDown(cubit.close);

      cubit.onUpdateUser();
      await pumpEventQueue();

      expect(cubit.state.status, AuthStatus.authenticated);
      expect(session.isAuthenticated, isTrue);
      expect(session.isStylist, isTrue);
      expect(session.userId, '5');
    });

    test('stays authenticated while the same session re-validates', () async {
      final cubit = AppCubit(repo, sessionStatus: session);
      addTearDown(cubit.close);
      cubit.onUpdateUser();
      await pumpEventQueue();

      // onUpdateUser emits `unknown` (same user) before `authenticated`.
      final seen = <bool>[];
      final sub = cubit.stream.listen((_) => seen.add(session.isAuthenticated));
      addTearDown(sub.cancel);
      cubit.onUpdateUser();
      await pumpEventQueue();

      expect(seen, everyElement(isTrue));
    });
  });
}
