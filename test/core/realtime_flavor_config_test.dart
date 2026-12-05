import 'dart:io';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/services/realtime/realtime_registration.dart';
import 'package:snip_fair/core/services/realtime/realtime_service.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/core/utils/environment/environment.dart';
import 'package:snip_fair/core/utils/environment/environment_configs.dart';

/// Every environment's public Pusher app configured (fake values).
const _all = {
  'DEV_PUSHER_APP_KEY': 'dev-key',
  'DEV_PUSHER_APP_CLUSTER': 'eu',
  'STAGING_PUSHER_APP_KEY': 'staging-key',
  'STAGING_PUSHER_APP_CLUSTER': 'ap2',
  'PROD_PUSHER_APP_KEY': 'prod-key',
  'PROD_PUSHER_APP_CLUSTER': 'us2',
};

/// `KEY=value` lines of an env file (comments and blanks skipped).
Map<String, String> _parse(String path) => {
      for (final line in File(path).readAsLinesSync())
        if (line.trim().isNotEmpty &&
            !line.trimLeft().startsWith('#') &&
            line.contains('='))
          line.substring(0, line.indexOf('=')).trim():
              line.substring(line.indexOf('=') + 1).trim(),
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  RealtimeConfig? resolve(
    String environment,
    Map<String, String> env, [
    List<String>? reasons,
  ]) =>
      RealtimeConfig.forEnvironment(
        environment,
        env,
        onDisabled: reasons?.add,
      );

  group('each flavor selects its own Pusher app', () {
    test('development → DEV_PUSHER_*', () {
      final config = resolve(Environment.dev, _all)!;
      expect(config.key, 'dev-key');
      expect(config.cluster, 'eu');
      expect(config.endpoint.host, 'ws-eu.pusher.com');
      expect(config.endpoint.path, '/app/dev-key');
    });

    test('staging → STAGING_PUSHER_*', () {
      final config = resolve(Environment.staging, _all)!;
      expect(config.key, 'staging-key');
      expect(config.endpoint.host, 'ws-ap2.pusher.com');
    });

    test('production → PROD_PUSHER_*', () {
      final config = resolve(Environment.prod, _all)!;
      expect(config.key, 'prod-key');
      expect(config.endpoint.host, 'ws-us2.pusher.com');
      expect(config.endpoint.scheme, 'wss');
    });

    test('the flavor entry points map to these environments', () {
      expect(Environment.flavorFor, {
        Environment.prod: 'production',
        Environment.staging: 'staging',
        Environment.dev: 'development',
      });
      expect(
        RealtimeConfig.prefixes.keys.toSet(),
        Environment.flavorFor.keys.toSet(),
      );
    });
  });

  group('missing credentials disable realtime safely', () {
    test('no key → off, with the reason naming the key', () {
      for (final environment in RealtimeConfig.prefixes.keys) {
        final reasons = <String>[];
        expect(resolve(environment, const {}, reasons), isNull);
        expect(reasons.single, contains('_PUSHER_APP_KEY is not set'));
      }
    });

    test('blank key → off', () {
      expect(
        resolve(Environment.dev, const {
          'DEV_PUSHER_APP_KEY': '   ',
          'DEV_PUSHER_APP_CLUSTER': 'eu',
        }),
        isNull,
      );
    });

    test('key without a cluster → off (no silent default cluster)', () {
      final reasons = <String>[];
      expect(
        resolve(
          Environment.prod,
          const {'PROD_PUSHER_APP_KEY': 'prod-key'},
          reasons,
        ),
        isNull,
      );
      expect(reasons.single, 'PROD_PUSHER_APP_CLUSTER is not set');
    });

    test('a self-hosted host needs no cluster', () {
      final config = resolve(Environment.dev, const {
        'DEV_PUSHER_APP_KEY': 'dev-key',
        'DEV_PUSHER_HOST': 'ws.example.test',
      })!;
      expect(config.endpoint.host, 'ws.example.test');
    });

    test('unknown environment → off', () {
      expect(resolve('qa', _all), isNull);
    });

    test('before the environment is loaded → off', () {
      expect(realtimeConfigFor(null, _all), isNull);
    });

    test('a disabled service makes no connection (FCM + polling remain)',
        () async {
      final service = RealtimeService(
        session: SessionStatusHolder()
          ..update(
            status: AuthStatus.authenticated,
            role: 'customer',
            userId: '7',
          ),
        publish: (_) {},
        config: () => resolve(Environment.prod, const {}),
        authorizer: (_, __) async => fail('must not authorise'),
      )..attach(observeLifecycle: false);
      await Future<void>.delayed(Duration.zero);
      expect(service.client, isNull);
      expect(service.isLive, isFalse);
      await service.dispose();
    });
  });

  group('no cross-environment fallback', () {
    test('only other environments configured → off', () {
      // Production with only the development app configured, and the
      // reverse: never borrowed.
      expect(
        resolve(Environment.prod, const {
          'DEV_PUSHER_APP_KEY': 'dev-key',
          'DEV_PUSHER_APP_CLUSTER': 'eu',
          'STAGING_PUSHER_APP_KEY': 'staging-key',
          'STAGING_PUSHER_APP_CLUSTER': 'eu',
        }),
        isNull,
      );
      expect(
        resolve(Environment.dev, const {
          'PROD_PUSHER_APP_KEY': 'prod-key',
          'PROD_PUSHER_APP_CLUSTER': 'us2',
        }),
        isNull,
      );
      expect(
        resolve(Environment.staging, const {
          'PROD_PUSHER_APP_KEY': 'prod-key',
          'PROD_PUSHER_APP_CLUSTER': 'us2',
        }),
        isNull,
      );
    });

    test("another environment's cluster is not borrowed", () {
      expect(
        resolve(Environment.prod, const {
          'PROD_PUSHER_APP_KEY': 'prod-key',
          'DEV_PUSHER_APP_CLUSTER': 'eu',
        }),
        isNull,
      );
    });

    test('the unprefixed PUSHER_APP_KEY / CLUSTER are ignored', () {
      const legacy = {'PUSHER_APP_KEY': 'k', 'PUSHER_APP_CLUSTER': 'eu'};
      for (final environment in RealtimeConfig.prefixes.keys) {
        expect(resolve(environment, legacy), isNull, reason: environment);
      }
    });

    test('a key shared with another environment → off in both', () {
      const shared = {
        'DEV_PUSHER_APP_KEY': 'same-key',
        'DEV_PUSHER_APP_CLUSTER': 'eu',
        'PROD_PUSHER_APP_KEY': ' same-key ',
        'PROD_PUSHER_APP_CLUSTER': 'eu',
      };
      final reasons = <String>[];
      expect(resolve(Environment.prod, shared, reasons), isNull);
      expect(resolve(Environment.dev, shared, reasons), isNull);
      expect(reasons, [
        contains('PROD_PUSHER_APP_KEY is the same as DEV_PUSHER_APP_KEY'),
        contains('DEV_PUSHER_APP_KEY is the same as PROD_PUSHER_APP_KEY'),
      ]);
      // Reasons name keys, never values.
      expect(reasons.join(), isNot(contains('same-key')));
    });
  });

  group('the Pusher secret is never bundled', () {
    test('any *PUSHER*SECRET* entry refuses to start, value not shown', () {
      for (final name in [
        'PUSHER_APP_SECRET',
        'DEV_PUSHER_APP_SECRET',
        'PROD_PUSHER_APP_SECRET',
        'pusher_secret',
      ]) {
        expect(
          () => rejectBundledSecrets({..._all, name: 'top-secret-value'}),
          throwsA(
            isA<EnvironmentConfigException>()
                .having((e) => e.message, 'message', contains(name))
                .having(
                  (e) => e.message,
                  'message',
                  isNot(contains('top-secret-value')),
                ),
          ),
          reason: name,
        );
      }
      // Even an empty placeholder.
      expect(
        () => rejectBundledSecrets(const {'PROD_PUSHER_APP_SECRET': ''}),
        throwsA(isA<EnvironmentConfigException>()),
      );
      // Public keys and clusters are fine.
      rejectBundledSecrets(_all);
    });

    test('.env and .env.example name every environment and carry no secret',
        () {
      for (final path in ['.env', '.env.example']) {
        final values = _parse(path);
        rejectBundledSecrets(values);
        for (final prefix in RealtimeConfig.prefixes.values) {
          expect(values, contains('${prefix}_PUSHER_APP_KEY'), reason: path);
          expect(
            values,
            contains('${prefix}_PUSHER_APP_CLUSTER'),
            reason: path,
          );
        }
        expect(values, isNot(contains('PUSHER_APP_KEY')), reason: path);
      }
      // The example holds no credentials at all.
      final example = _parse('.env.example');
      for (final entry in example.entries) {
        if (entry.key.contains('PUSHER')) {
          expect(entry.value, isEmpty, reason: entry.key);
        }
      }
    });

    test('no Pusher key is hard-coded in Dart or native configuration', () {
      final keys = {
        for (final entry in _parse('.env').entries)
          if (entry.key.endsWith('_PUSHER_APP_KEY') && entry.value.isNotEmpty)
            entry.value,
      };
      final files = [
        ...Directory('lib')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart')),
        File('ios/Runner/Info.plist'),
        File('ios/Runner.xcodeproj/project.pbxproj'),
        File('android/app/build.gradle'),
        File('android/app/src/main/AndroidManifest.xml'),
      ];
      for (final file in files) {
        final source = file.readAsStringSync();
        for (final key in keys) {
          expect(source.contains(key), isFalse, reason: file.path);
        }
        expect(source, isNot(contains('PUSHER_APP_SECRET')), reason: file.path);
        expect(source, isNot(contains("'PUSHER_APP_KEY'")), reason: file.path);
      }
    });
  });

  group('the bundled .env at startup', () {
    tearDown(() => Environment().name = null);

    Future<void> expectOwnApp(String environment, String flavor) async {
      await Environment().initConfig(environment, flavor: flavor);
      expect(Environment().name, environment);
      final prefix = RealtimeConfig.prefixes[environment]!;
      final config = realtimeConfigFor(Environment().name, dotenv.env);
      // Off until this environment's key is filled in locally; when on, it
      // is exactly this environment's key.
      if (config != null) {
        expect(config.key, dotenv.env['${prefix}_PUSHER_APP_KEY']!.trim());
        for (final other in RealtimeConfig.prefixes.values) {
          if (other == prefix) continue;
          expect(
            config.key,
            isNot(dotenv.env['${other}_PUSHER_APP_KEY']?.trim()),
          );
        }
      }
    }

    test('development reads only DEV_PUSHER_*', () async {
      await expectOwnApp(Environment.dev, 'development');
      // The development API protections are unchanged.
      expect(Environment().config.apiHost, isNot(contains('snipfair.com')));
    });

    test('production reads only PROD_PUSHER_*', () async {
      await expectOwnApp(Environment.prod, 'production');
      expect(Environment().config.apiHost, productionApiBaseUrl);
    });

    test('a refused environment selects no Pusher app', () async {
      Environment().name = Environment.dev;
      // No staging backend in the bundled .env.
      await expectLater(
        Environment().initConfig(Environment.staging, flavor: 'staging'),
        throwsA(isA<EnvironmentConfigException>()),
      );
      expect(Environment().name, isNull);
      // A mismatched flavor is refused before anything is loaded.
      await expectLater(
        Environment().initConfig(Environment.dev, flavor: 'production'),
        throwsA(isA<EnvironmentConfigException>()),
      );
    });
  });
}
