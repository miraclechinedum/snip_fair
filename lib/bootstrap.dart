import 'dart:async';
import 'dart:developer';

import 'package:bloc/bloc.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/presentation/configuration_error_app.dart';
import 'package:snip_fair/core/utils/environment/environment.dart';
import 'package:snip_fair/core/utils/environment/environment_configs.dart';
import 'package:snip_fair/core/presentation/app_config/app_config_controller.dart';
import 'package:snip_fair/core/services/analytics_service.dart';
import 'package:snip_fair/core/services/chat_draft_service.dart';
import 'package:snip_fair/core/services/notification_service.dart';
import 'package:snip_fair/core/version_checker.dart';
import 'package:snip_fair/features/onboarding/force_update_screen.dart';
import 'package:snip_fair/firebase_options.dart';

class AppBlocObserver extends BlocObserver {
  const AppBlocObserver();

  @override
  void onChange(BlocBase<dynamic> bloc, Change<dynamic> change) {
    log('onChange(${bloc.runtimeType}, $change)');
    super.onChange(bloc, change);
  }

  @override
  void onError(BlocBase<dynamic> bloc, Object error, StackTrace stackTrace) {
    log('onError(${bloc.runtimeType}, $error)');
    super.onError(bloc, error, stackTrace);
  }
}

/// Start-up diagnostics: console output in debug builds only (no API host,
/// token or config values ever reach a release device log).
void _bootstrapLog(String message) {
  if (kDebugMode) debugPrint(message);
  log(message, name: 'bootstrap');
}

/// Runs one start-up step: bounded by [timeout], and a failure (or timeout)
/// is logged and returns [fallback] instead of stopping the app from
/// starting.
@visibleForTesting
Future<T> startupStep<T>(
  String name,
  Future<T> Function() step, {
  required Duration timeout,
  required T fallback,
  void Function(String message)? logger,
}) async {
  final say = logger ?? _bootstrapLog;
  try {
    return await step().timeout(timeout);
  } on TimeoutException {
    say('$name timed out after ${timeout.inSeconds}s; continuing without it');
  } catch (e) {
    say('$name failed ($e); continuing without it');
  }
  return fallback;
}

/// Logs uncaught framework and platform errors (debug console only; no
/// crash-reporting SDK). Returns true from the platform handler so an
/// uncaught async error does not terminate the app.
@visibleForTesting
void installGlobalErrorHandlers() {
  FlutterError.onError = (details) {
    if (kDebugMode) FlutterError.dumpErrorToConsole(details);
    log(
      details.exceptionAsString(),
      name: 'FlutterError',
      stackTrace: details.stack,
    );
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    if (kDebugMode) debugPrint('Uncaught error: $error\n$stack');
    log(
      'Uncaught error: $error',
      name: 'PlatformDispatcher',
      stackTrace: stack,
    );
    return true;
  };
}

/// Starts the app for [environment] (`Environment.prod`, `staging` or `dev`).
///
/// The environment is loaded and validated first — before dependency
/// injection, Firebase or any service that could create an API client — so
/// nothing can run against a missing or wrong backend. An invalid
/// environment shows [ConfigurationErrorApp] instead of the app.
///
/// Every later step is bounded and guarded: Firebase, Remote Config,
/// analytics or the app config failing only turns that feature off (no
/// push, no remote update check); the app always reaches a usable screen,
/// or a clear error screen with Retry when it cannot start at all.
Future<void> bootstrap(
  FutureOr<Widget> Function() builder, {
  required String environment,
}) async {
  WidgetsFlutterBinding.ensureInitialized();
  installGlobalErrorHandlers();

  // Debug builds only: it renders every state change (users, addresses,
  // appointments, payment state), which must not be logged — or computed
  // for nothing — in a release build.
  if (kDebugMode) Bloc.observer = const AppBlocObserver();

  _bootstrapLog('BOOTSTRAP STARTED ($environment)');

  try {
    await Environment().initConfig(environment);
  } on EnvironmentConfigException catch (e) {
    _bootstrapLog(e.message);
    runApp(ConfigurationErrorApp(message: e.message));
    return;
  }
  if (kDebugMode) _bootstrapLog('API: ${Environment().config.apiHost}');

  // Local only (preferences, secure token, DI). Nothing works without it,
  // so a failure shows an error screen with Retry.
  try {
    await configureDependencies().timeout(const Duration(seconds: 20));
  } catch (e, s) {
    log('configureDependencies failed: $e', name: 'bootstrap', stackTrace: s);
    runApp(
      ConfigurationErrorApp(
        title: "Snipfair couldn't start",
        message: 'Something went wrong while starting the app. Please try '
            'again.',
        onRetry: () async {
          await getIt.reset();
          await bootstrap(builder, environment: environment);
        },
      ),
    );
    return;
  }

  // ---------------------------
  // FIREBASE (push, analytics, Remote Config): optional for start-up.
  // ---------------------------
  final firebaseReady = await startupStep(
    'Firebase',
    () async {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      return true;
    },
    timeout: const Duration(seconds: 10),
    fallback: false,
  );

  if (firebaseReady) {
    // Register the top-level background-message handler so killed-state
    // pushes (chat, appointments, etc.) actually wake the app and get
    // delivered. Handler is in lib/core/services/notification_service.dart.
    try {
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    } catch (e) {
      _bootstrapLog('Background push handler not registered ($e)');
    }

    // Analytics (Firebase Analytics + Meta App Events): before the first
    // event, so a build that must not track never does.
    await startupStep(
      'Analytics',
      AnalyticsService.instance.init,
      timeout: const Duration(seconds: 5),
      fallback: null,
    );
  } else {
    _bootstrapLog('Firebase unavailable: push and remote config are off');
  }

  // Chat drafts (local-only, per-user).
  await startupStep(
    'Chat drafts',
    ChatDraftService.init,
    timeout: const Duration(seconds: 5),
    fallback: null,
  );

  // ---------------------------
  // REMOTE CONFIG / VERSION CHECK (bounded: fetchTimeout inside, plus an
  // outer cap; no Firebase or no answer means "no forced update").
  // ---------------------------
  final updateRequired = firebaseReady &&
      await startupStep(
        'Version check',
        VersionChecker.isUpdateRequired,
        timeout: const Duration(seconds: 8),
        fallback: false,
      );

  if (updateRequired) {
    _bootstrapLog('Force update required');
    runApp(
      const MaterialApp(
        debugShowCheckedModeBanner: false,
        home: ForceUpdateScreen(updateUrl: ''),
      ),
    );
    return;
  }

  // ---------------------------
  // REMOTE APP CONFIG / KILL SWITCH. Bounded; a slow answer keeps loading
  // in the background (the policy applies as soon as it arrives) and a
  // failure falls back to the cached / default config.
  // ---------------------------
  await startupStep(
    'App config',
    () => getIt<AppConfigController>().refresh(),
    timeout: const Duration(seconds: 6),
    fallback: null,
  );

  await startupStep(
    'Orientation lock',
    () => SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]),
    timeout: const Duration(seconds: 2),
    fallback: null,
  );

  // ---------------------------
  // RUN APP
  // ---------------------------
  runApp(await builder());

  // ---------------------------
  // NOTIFICATIONS: after the first frame. Listeners only — the permission
  // prompt is asked by MainScreen once a signed-in user reaches it. A push
  // tapped before this finishes is kept pending and replayed.
  // ---------------------------
  if (firebaseReady) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(
        startupStep(
          'Notifications',
          NotificationService.instance.init,
          timeout: const Duration(seconds: 10),
          fallback: null,
        ),
      );
    });
  }
}
