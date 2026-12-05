import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snip_fair/core/utils/preferences/access_token_store.dart';
import 'package:snip_fair/core/utils/preferences/app_preferences.dart';
import 'package:snip_fair/core/utils/preferences/config/shared_pref_key.dart';

Future<SharedPreferences> _prefs(Map<String, Object> values) async {
  SharedPreferences.setMockInitialValues(values);
  return SharedPreferences.getInstance();
}

void main() {
  group('AccessTokenStore.load', () {
    test('migrates a legacy plain token into secure storage and deletes it',
        () async {
      final prefs = await _prefs({
        SharedPrefKey.accessToken: '7|legacy',
        SharedPrefKey.installMarker: true,
      });
      final secure = InMemorySecureValueStore();
      final store = AccessTokenStore(secure: secure);

      await store.load(prefs);

      expect(store.token, '7|legacy');
      expect(secure.values[AccessTokenStore.secureKey], '7|legacy');
      expect(prefs.getString(SharedPrefKey.accessToken), isNull);
    });

    test('first start of an upgraded install (no marker) still migrates',
        () async {
      final prefs = await _prefs({SharedPrefKey.accessToken: '7|legacy'});
      final secure = InMemorySecureValueStore();
      final store = AccessTokenStore(secure: secure);

      await store.load(prefs);

      expect(store.token, '7|legacy');
      expect(secure.values[AccessTokenStore.secureKey], '7|legacy');
      expect(prefs.getBool(SharedPrefKey.installMarker), isTrue);
    });

    test('a fresh install wipes a Keychain token left by an old install',
        () async {
      final prefs = await _prefs({});
      final secure = InMemorySecureValueStore({
        AccessTokenStore.secureKey: '1|from-before-uninstall',
      });
      final store = AccessTokenStore(secure: secure);

      await store.load(prefs);

      expect(store.token, isNull);
      expect(secure.values, isEmpty);
      expect(prefs.getBool(SharedPrefKey.installMarker), isTrue);
    });

    test('an existing install reads the secure token', () async {
      final prefs = await _prefs({SharedPrefKey.installMarker: true});
      final secure =
          InMemorySecureValueStore({AccessTokenStore.secureKey: '2|secure'});
      final store = AccessTokenStore(secure: secure);

      await store.load(prefs);

      expect(store.token, '2|secure');
      expect(store.isLoaded, isTrue);
    });

    test('a failed secure write keeps the plain copy for the next start',
        () async {
      final prefs = await _prefs({
        SharedPrefKey.accessToken: '7|legacy',
        SharedPrefKey.installMarker: true,
      });
      final secure = InMemorySecureValueStore()..failWrites = true;
      final store = AccessTokenStore(secure: secure);

      await store.load(prefs);

      expect(store.token, '7|legacy', reason: 'session not lost');
      expect(prefs.getString(SharedPrefKey.accessToken), '7|legacy');
      expect(store.isLoaded, isTrue);
    });
  });

  group('LocalKeyStorage access token', () {
    test('saves to secure storage, never to SharedPreferences', () async {
      final prefs = await _prefs({SharedPrefKey.installMarker: true});
      final secure = InMemorySecureValueStore();
      final storage = LocalKeyStorage(
        prefs,
        tokenStore: AccessTokenStore(secure: secure),
      );

      await storage.saveAccessToken('9|new');

      expect(storage.accessToken, '9|new');
      expect(secure.values[AccessTokenStore.secureKey], '9|new');
      expect(prefs.getString(SharedPrefKey.accessToken), isNull);
      expect(
        prefs.getKeys().map(prefs.get),
        isNot(contains('9|new')),
      );
    });

    test('deleteAccessToken clears memory and secure storage', () async {
      final prefs = await _prefs({SharedPrefKey.installMarker: true});
      final secure = InMemorySecureValueStore();
      final storage = LocalKeyStorage(
        prefs,
        tokenStore: AccessTokenStore(secure: secure),
      );
      await storage.saveAccessToken('9|new');

      await storage.deleteAccessToken();

      expect(storage.accessToken, isNull);
      expect(secure.values, isEmpty);
    });

    test('clearData removes the token but keeps the install marker', () async {
      final prefs = await _prefs({
        SharedPrefKey.installMarker: true,
        SharedPrefKey.platformSettings: '{}',
      });
      final secure = InMemorySecureValueStore();
      final storage = LocalKeyStorage(
        prefs,
        tokenStore: AccessTokenStore(secure: secure),
      );
      await storage.saveAccessToken('9|new');

      await storage.clearData();

      expect(storage.accessToken, isNull);
      expect(secure.values, isEmpty);
      expect(prefs.getBool(SharedPrefKey.installMarker), isTrue);
      expect(prefs.getString(SharedPrefKey.platformSettings), isNull);
    });
  });
}
