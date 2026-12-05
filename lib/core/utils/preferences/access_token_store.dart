import 'dart:async';
import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snip_fair/core/utils/preferences/config/shared_pref_key.dart';

/// The bit of secure storage [AccessTokenStore] needs. Unit tests pass an
/// in-memory implementation, so no platform channel is touched.
abstract class SecureValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Keychain (iOS) / Android Keystore-backed storage.
class FlutterSecureValueStore implements SecureValueStore {
  const FlutterSecureValueStore([
    this._storage = const FlutterSecureStorage(
      // Readable after the first unlock since boot (a push or location wake
      // while the phone is locked must still find the session), and never
      // migrated to another device through a backup.
      iOptions: IOSOptions(
        accessibility: KeychainAccessibility.first_unlock_this_device,
      ),
    ),
  ]);

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// In-memory [SecureValueStore] (tests).
@visibleForTesting
class InMemorySecureValueStore implements SecureValueStore {
  InMemorySecureValueStore([Map<String, String>? values])
      : values = {...?values};

  final Map<String, String> values;
  bool failWrites = false;

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    if (failWrites) throw StateError('secure storage unavailable');
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async => values.remove(key);
}

/// Holds the bearer access token in secure storage, with a synchronous
/// in-memory copy so request interceptors can read it without awaiting.
///
/// [load] must run once at start-up (before any request) to:
/// - wipe a token the Keychain kept across an uninstall (iOS keeps Keychain
///   items when the app is removed; SharedPreferences are not kept, so a
///   missing [SharedPrefKey.installMarker] means a fresh install), so a
///   reinstall never resurrects an old session;
/// - migrate a token stored in plain SharedPreferences by older versions
///   (read → write secure → delete the plain copy).
class AccessTokenStore {
  AccessTokenStore({SecureValueStore? secure})
      : _secure = secure ?? const FlutterSecureValueStore();

  /// The app's store. Every [LocalKeyStorage] shares it unless given another.
  static AccessTokenStore shared = AccessTokenStore();

  /// A store already holding [token] (tests): no secure storage, no load.
  @visibleForTesting
  factory AccessTokenStore.inMemory([String? token]) {
    final store = AccessTokenStore(
      secure: InMemorySecureValueStore(
        token == null ? null : {secureKey: token},
      ),
    );
    store
      .._token = token
      .._loaded = true;
    return store;
  }

  static const secureKey = 'snipfair.access_token';
  static const _ioTimeout = Duration(seconds: 5);

  final SecureValueStore _secure;
  String? _token;
  bool _loaded = false;

  /// Whether [load] has run (successfully or not).
  bool get isLoaded => _loaded;

  /// The current token (in memory), or null.
  String? get token => _token;

  /// Loads the token, wiping a reinstall's leftover and migrating the
  /// legacy plain copy. Never throws; bounded by a timeout per step.
  Future<void> load(SharedPreferences prefs) async {
    try {
      final legacy = prefs.getString(SharedPrefKey.accessToken);
      final installed = prefs.getBool(SharedPrefKey.installMarker) ?? false;
      if (!installed) {
        // Fresh install (or first run of the version that introduced the
        // marker): nothing in secure storage belongs to this install.
        await _secure.delete(secureKey).timeout(_ioTimeout);
        await prefs.setBool(SharedPrefKey.installMarker, true);
      }
      if (legacy != null && legacy.isNotEmpty) {
        _token = legacy;
        await _secure.write(secureKey, legacy).timeout(_ioTimeout);
        // Only once the secure copy exists: a failed write keeps the plain
        // copy so the next start can migrate it again (no forced sign-out).
        await prefs.remove(SharedPrefKey.accessToken);
      } else {
        _token = await _secure.read(secureKey).timeout(_ioTimeout);
      }
    } catch (e) {
      log('AccessTokenStore: load failed: $e', name: 'AccessTokenStore');
      _token ??= prefs.getString(SharedPrefKey.accessToken);
    } finally {
      _loaded = true;
    }
  }

  /// Stores [token]: in memory at once, then in secure storage.
  Future<void> save(String token) async {
    _token = token;
    await _secure.write(secureKey, token).timeout(_ioTimeout);
  }

  /// Forgets the token: in memory at once, then in secure storage. Never
  /// throws.
  Future<void> delete() async {
    _token = null;
    try {
      await _secure.delete(secureKey).timeout(_ioTimeout);
    } catch (e) {
      log('AccessTokenStore: delete failed: $e', name: 'AccessTokenStore');
    }
  }
}
