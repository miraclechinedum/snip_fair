import 'package:dio/dio.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/network/http_service.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/realtime/realtime_log.dart';
import 'package:snip_fair/core/services/realtime/realtime_service.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/core/utils/environment/environment.dart';

/// Signs a private-channel subscription through Laravel
/// (`POST /api/broadcasting/auth`, Sanctum bearer token). Laravel refuses any
/// channel but the signed-in user's own (routes/channels.php).
Future<String> authorizeRealtimeChannel(
  String socketId,
  String channelName,
) async {
  final Response<Object?> response;
  try {
    response = await getIt<HttpService>().client().post<Object?>(
      '/broadcasting/auth',
      data: {'socket_id': socketId, 'channel_name': channelName},
    );
  } on DioException catch (e) {
    // 401: not signed in / token rejected; 403: not this user's channel or
    // account not active. Status and type only: never the token or body.
    realtimeLog(
      'POST /api/broadcasting/auth for $channelName failed: '
      'HTTP ${e.response?.statusCode ?? '-'} (${e.type.name})',
    );
    rethrow;
  }
  final body = response.data;
  final auth = body is Map ? body['auth']?.toString() : null;
  if (auth == null || auth.isEmpty) {
    realtimeLog(
      'POST /api/broadcasting/auth for $channelName: HTTP '
      '${response.statusCode} without a signature',
    );
    throw StateError('Channel authorisation returned no signature');
  }
  realtimeLog(
    'POST /api/broadcasting/auth for $channelName: HTTP ${response.statusCode}',
  );
  return auth;
}

/// The running build's own Pusher app ([RealtimeConfig.forEnvironment]), or
/// null (realtime off) before the environment is loaded or when it has no
/// usable configuration. The reason is logged in debug builds — `.env` key
/// names only, never values.
RealtimeConfig? realtimeConfigFor(
  String? environment,
  Map<String, String> env,
) {
  if (environment == null) {
    realtimeLog('Realtime off: the environment is not loaded');
    return null;
  }
  final config = RealtimeConfig.forEnvironment(
    environment,
    env,
    onDisabled: (reason) => realtimeLog(
      'Realtime off ($environment): $reason. Using push + polling.',
    ),
  );
  if (config != null) {
    // Host only: the key is in the URL path and is never logged.
    realtimeLog(
      'Realtime configured ($environment): ${config.endpoint.host}',
    );
  }
  return config;
}

/// Registers the app-wide [RealtimeService] (by hand, like AppRouter: it is
/// configured from `.env` at runtime, for the environment `bootstrap`
/// loaded).
void registerRealtimeService() {
  if (getIt.isRegistered<RealtimeService>()) return;
  getIt.registerLazySingleton<RealtimeService>(
    () {
      // `.env` does not change while the app runs: resolve (and log) once.
      final config = realtimeConfigFor(
        Environment().name,
        dotenv.isInitialized ? dotenv.env : const {},
      );
      return RealtimeService(
        session: getIt<SessionStatusHolder>(),
        publish: (topics) => getIt<AppRefreshBus>().publishAll(topics),
        config: () => config,
        authorizer: authorizeRealtimeChannel,
      );
    },
    dispose: (service) => service.dispose(),
  );
}

/// The registered service, or null (unit tests without DI).
RealtimeService? get registeredRealtime =>
    getIt.isRegistered<RealtimeService>() ? getIt<RealtimeService>() : null;
