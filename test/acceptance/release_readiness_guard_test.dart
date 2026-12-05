import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Source guards for release-readiness fixes that are hard to exercise
/// without a device (start-up order, console output in release builds).
void main() {
  Iterable<File> dartFiles() => Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'));

  /// `print(` / `debugPrint(` calls whose line or the [window] lines above
  /// it do not gate them with `kDebugMode` (`if (kDebugMode) ...`,
  /// `if (kDebugMode) {`, or `if (!kDebugMode) return;` at the top of a
  /// debug-only helper). Both reach the device log (logcat / Console) in a
  /// release build.
  List<String> ungated(RegExp call, {int window = 3}) {
    final offenders = <String>[];
    for (final file in dartFiles()) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (!call.hasMatch(lines[i])) continue;
        final trimmed = lines[i].trimLeft();
        if (trimmed.startsWith('//')) continue;
        final from = i < window ? 0 : i - window;
        final context = lines.sublist(from, i + 1).join('\n');
        if (!context.contains('kDebugMode')) {
          offenders.add('${file.path}:${i + 1}');
        }
      }
    }
    return offenders;
  }

  test('no print() can run in a release build', () {
    expect(ungated(RegExp(r'(?<![\w.])print\(')), isEmpty);
  });

  test('no debugPrint() can run in a release build', () {
    // No allow-list: every call is gated (payment / earnings / start-up
    // diagnostics included).
    expect(ungated(RegExp(r'(?<![\w.])debugPrint\(')), isEmpty);
  });

  test('the HTTP dump and the BlocObserver are debug-only', () {
    final http = File('lib/core/network/http_service.dart').readAsStringSync();
    expect(http, contains('const bool kEnableVerboseHttpLogging = false;'));
    // Dio's own LogInterceptor prints headers (tokens) and bodies.
    expect(RegExp(r'(?<!Redacting)LogInterceptor\(').hasMatch(http), isFalse);
    final redacting = File('lib/core/network/redacting_log_interceptor.dart')
        .readAsStringSync();
    expect(redacting, contains('if (kDebugMode) print(object);'));

    final bootstrap = File('lib/bootstrap.dart').readAsStringSync();
    expect(
      bootstrap,
      contains('if (kDebugMode) Bloc.observer = const AppBlocObserver();'),
    );
    expect(
      bootstrap,
      contains('if (kDebugMode) FlutterError.dumpErrorToConsole'),
    );
    expect(bootstrap, isNot(contains('FlutterError.presentError(')));
  });

  test('Logger keeps its debug-only default filter', () {
    // package:logger's default DevelopmentFilter prints nothing in release
    // builds; a ProductionFilter (or a custom filter) would.
    for (final file in dartFiles()) {
      final source = file.readAsStringSync();
      expect(source, isNot(contains('ProductionFilter')), reason: file.path);
      expect(
        RegExp(r'Logger\([^)]*filter:').hasMatch(source),
        isFalse,
        reason: file.path,
      );
      expect(source, isNot(contains('Logger.level')), reason: file.path);
    }
  });

  test(
      'push permission is only requested from NotificationService '
      '.requestPermission (asked on the main screen, not at start-up)', () {
    final source =
        File('lib/core/services/notification_service.dart').readAsStringSync();
    expect(
      'FirebaseMessaging.instance.requestPermission('.allMatches(source),
      hasLength(1),
    );
    final init = source.substring(
      source.indexOf('Future<void> init() async'),
      source.indexOf('Future<bool> handleForegroundMessage'),
    );
    expect(init, isNot(contains('requestPermission(')));
    expect(init, contains('requestAlertPermission: false'));

    final callers = dartFiles()
        .where((f) => f.readAsStringSync().contains('enablePushNotifications'))
        .map((f) => f.path.split('/').last)
        .toSet();
    expect(callers, {'app_cubit.dart', 'main_screen.dart'});
  });

  test('bootstrap starts notifications after runApp', () {
    final source = File('lib/bootstrap.dart').readAsStringSync();
    final runApp = source.indexOf('runApp(await builder())');
    expect(runApp, greaterThan(0));
    expect(
      source.indexOf('NotificationService.instance.init'),
      greaterThan(runApp),
    );
    expect(source, contains('PlatformDispatcher.instance.onError'));
  });

  test('Remote Config fetches are bounded', () {
    final source = File('lib/core/version_checker.dart').readAsStringSync();
    expect(source, contains('fetchTimeout: fetchTimeout'));
    expect(source, contains('minimumFetchInterval: minimumFetchInterval'));
    expect(source, isNot(contains('getAll()')));
  });
}
