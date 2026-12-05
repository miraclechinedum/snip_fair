import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/bootstrap.dart';
import 'package:snip_fair/core/network/session_expiry.dart';
import 'package:snip_fair/core/presentation/configuration_error_app.dart';

RequestOptions _request({String? token, Map<String, dynamic>? extra}) =>
    RequestOptions(
      path: '/user',
      headers: {if (token != null) 'Authorization': 'Bearer $token'},
      extra: extra,
    );

void main() {
  group('SessionExpiryHandler (fix: repeated "Session expired" toasts)', () {
    late List<String> notices;
    late int signOuts;
    late int landings;
    late bool signOutAvailable;
    late bool onLanding;
    late SessionExpiryHandler handler;

    setUp(() {
      notices = [];
      signOuts = 0;
      landings = 0;
      signOutAvailable = true;
      onLanding = false;
      handler = SessionExpiryHandler(
        isOnLanding: () => onLanding,
        showNotice: notices.add,
        signOut: () {
          signOuts++;
          return signOutAvailable;
        },
        leaveToLanding: () => landings++,
      );
    });

    test('parallel 401s for one token: one toast, one sign-out', () async {
      await Future.wait([
        for (var i = 0; i < 5; i++)
          handler.onUnauthorized(_request(token: 'dead')),
      ]);

      expect(notices, [SessionExpiryHandler.message]);
      expect(signOuts, 1);
      expect(landings, 0);
    });

    test('a request without Authorization never counts', () async {
      expect(await handler.onUnauthorized(_request()), isFalse);
      expect(notices, isEmpty);
      expect(signOuts, 0);
    });

    test('the server logout (skip flag) never counts', () async {
      final reacted = await handler.onUnauthorized(
        _request(token: 'dead', extra: {kSkipSessionExpiry: true}),
      );

      expect(reacted, isFalse);
      expect(notices, isEmpty);
    });

    test('a later sign-in (new token) is reported again', () async {
      await handler.onUnauthorized(_request(token: 'first'));
      await handler.onUnauthorized(_request(token: 'first'));
      await handler.onUnauthorized(_request(token: 'second'));

      expect(notices, hasLength(2));
    });

    test('nobody to sign out: navigates to Landing once', () async {
      signOutAvailable = false;

      await handler.onUnauthorized(_request(token: 'dead'));
      await handler.onUnauthorized(_request(token: 'dead'));

      expect(landings, 1);
    });

    test('already on Landing: silent', () async {
      onLanding = true;

      await handler.onUnauthorized(_request(token: 'dead'));

      expect(notices, isEmpty);
      expect(signOuts, 0);
    });

    test('reads a lower-case authorization header', () {
      final request = RequestOptions(
        path: '/x',
        headers: {'authorization': 'Bearer abc'},
      );
      expect(SessionExpiryHandler.bearerTokenOf(request), 'abc');
    });
  });

  group('startupStep (fix: start-up could hang)', () {
    test('a step that hangs times out and returns the fallback', () async {
      final logs = <String>[];
      final result = await startupStep(
        'Firebase',
        () => Completer<bool>().future,
        timeout: const Duration(milliseconds: 10),
        fallback: false,
        logger: logs.add,
      );

      expect(result, isFalse);
      expect(logs.single, contains('timed out'));
    });

    test('a step that throws returns the fallback', () async {
      final result = await startupStep<bool>(
        'Version check',
        () async => throw StateError('no remote config'),
        timeout: const Duration(seconds: 1),
        fallback: false,
        logger: (_) {},
      );

      expect(result, isFalse);
    });

    test('a step that succeeds returns its value', () async {
      final result = await startupStep(
        'ok',
        () async => true,
        timeout: const Duration(seconds: 1),
        fallback: false,
      );

      expect(result, isTrue);
    });
  });

  testWidgets('start-up error screen offers Retry', (tester) async {
    var retried = 0;
    await tester.pumpWidget(
      ConfigurationErrorApp(
        title: "Snipfair couldn't start",
        message: 'Please try again.',
        onRetry: () => retried++,
      ),
    );

    await tester.tap(find.byKey(const Key('configuration_error_retry')));

    expect(retried, 1);
  });

  testWidgets('configuration error screen has no Retry', (tester) async {
    await tester.pumpWidget(const ConfigurationErrorApp(message: 'bad'));

    expect(find.byKey(const Key('configuration_error_retry')), findsNothing);
  });
}
