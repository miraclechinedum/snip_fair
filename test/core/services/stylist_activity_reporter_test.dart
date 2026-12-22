import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/core/data/models/remote/simple_response.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/services/stylist_activity_reporter.dart';

void main() {
  late int calls;
  late DateTime now;
  late ApiResult<SimpleResponse> Function() answer;
  late StylistActivityReporter reporter;

  setUp(() {
    calls = 0;
    now = DateTime(2027, 1, 10, 9);
    answer = () => ApiResult.success(data: SimpleResponse.fromJson({}));
    reporter = StylistActivityReporter(
      () async {
        calls++;
        return answer();
      },
      clock: () => now,
    );
  });

  Future<bool> foreground({
    bool isStylist = true,
    AppLifecycleState? lifecycle = AppLifecycleState.resumed,
    String user = '7',
  }) =>
      reporter.onForeground(
        isStylist: isStylist,
        lifecycle: lifecycle,
        userKey: user,
      );

  test('reports genuine foreground use of a signed-in stylist', () async {
    expect(await foreground(), isTrue);
    expect(calls, 1);
  });

  test('never reports from the background or while hidden', () async {
    for (final state in [
      AppLifecycleState.paused,
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.detached,
      null,
    ]) {
      expect(await foreground(lifecycle: state), isFalse, reason: '$state');
    }
    expect(calls, 0);
  });

  test('customers and signed-out users never report', () async {
    expect(await foreground(isStylist: false), isFalse);
    expect(calls, 0);
  });

  test('at most once an hour per stylist, however often it resumes', () async {
    await foreground();
    for (var i = 0; i < 20; i++) {
      now = now.add(const Duration(minutes: 2));
      await foreground();
    }
    expect(calls, 1);

    now = DateTime(2027, 1, 10, 10, 0, 1);
    expect(await foreground(), isTrue);
    expect(calls, 2);

    // Another stylist signing in on the same device reports for themselves.
    expect(await foreground(user: '8'), isTrue);
    expect(calls, 3);
  });

  test('never sends two reports at once', () async {
    final pending = Completer<ApiResult<SimpleResponse>>();
    reporter = StylistActivityReporter(
      () {
        calls++;
        return pending.future;
      },
      clock: () => now,
    );

    final first = foreground();
    expect(await foreground(), isFalse);
    pending.complete(ApiResult.success(data: SimpleResponse.fromJson({})));
    expect(await first, isTrue);
    expect(calls, 1);
  });

  test('a failed report is retried on the next return to the foreground',
      () async {
    answer = () => const ApiResult.failure(
          error: RemoteException.timeoutError(),
        );
    expect(await foreground(), isFalse);

    answer = () => ApiResult.success(data: SimpleResponse.fromJson({}));
    now = now.add(const Duration(minutes: 1));
    expect(await foreground(), isTrue);
    expect(calls, 2);
  });

  test('an exception is contained', () async {
    reporter = StylistActivityReporter(
      () async => throw StateError('offline'),
      clock: () => now,
    );
    expect(await foreground(), isFalse);
  });

  test('only the reporter calls the endpoint, only from the lifecycle hooks',
      () {
    final callers = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where(
          (f) => f.readAsStringSync().contains('reportStylistActivity'),
        )
        .map((f) => f.path.replaceAll(r'\', '/'))
        .toSet();
    expect(callers, {
      'lib/core/data/datasources/remote/snip_fair_backend_remote_source.dart',
      'lib/core/data/repositories/profile_repository.dart',
      'lib/core/services/stylist_activity_reporter.dart',
    });

    final users = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where(
          (f) =>
              f.readAsStringSync().contains('StylistActivityReporter.shared'),
        )
        .map((f) => f.path.replaceAll(r'\', '/'))
        .toSet();
    expect(users, {
      'lib/core/presentation/main_screen.dart',
      'lib/core/services/stylist_activity_reporter.dart',
    });
    final main =
        File('lib/core/presentation/main_screen.dart').readAsStringSync();
    expect(
      'WidgetsBinding.instance.lifecycleState'.allMatches(main).length,
      greaterThanOrEqualTo(1),
      reason: 'the reporter is told the real lifecycle state',
    );
  });
}
