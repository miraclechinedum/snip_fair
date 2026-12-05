import 'dart:convert';

import 'package:injectable/injectable.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:snip_fair/core/domain/entities/user/user.dart';
import 'package:snip_fair/core/errors/exception/local_exception.dart';
import 'package:snip_fair/core/utils/preferences/access_token_store.dart';
import 'package:snip_fair/core/utils/preferences/config/shared_pref_key.dart';

@Injectable()
class LocalKeyStorage {
  LocalKeyStorage(
    this._sharedPreferences, {
    @ignoreParam AccessTokenStore? tokenStore,
  }) : _tokens = tokenStore ?? AccessTokenStore.shared;

  final SharedPreferences _sharedPreferences;

  /// The bearer token lives in secure storage (Keychain / Keystore), never
  /// in SharedPreferences. See [AccessTokenStore].
  final AccessTokenStore _tokens;

  Future<bool> saveAccessToken(String token) async {
    try {
      await _tokens.save(token);
      // A legacy plain copy must not outlive the new session.
      await _sharedPreferences.remove(SharedPrefKey.accessToken);
      return true;
    } catch (error) {
      throw LocalException.sharedPreferenceError(
        'Can not save access token',
        error,
      );
    }
  }

  String? get accessToken => _tokens.token;

  Future<bool> deleteAccessToken() async {
    await _tokens.delete();
    await _sharedPreferences.remove(SharedPrefKey.accessToken);
    return true;
  }

  Future<bool> saveCurrentUser(User user) {
    return _sharedPreferences
        .setString(SharedPrefKey.currentUser, jsonEncode(user.toJson()))
        .catchError(
          (dynamic error) => throw LocalException.sharedPreferenceError(
            'Can not save ${SharedPrefKey.currentUser}',
            error,
          ),
        );
  }

  User? get currentUser {
    final userString = _sharedPreferences.getString(SharedPrefKey.currentUser);
    return userString != null
        ? User.fromJson(jsonDecode(userString) as Map<String, dynamic>)
        : null;
  }

  /// Wipes the session's data, except unresolved withdrawal attempts and
  /// card tip attempts: they are keyed by user id and must outlive a logout,
  /// so a user who signs back in can still resolve the same payment instead
  /// of paying twice. Another user's keys are never read.
  ///
  /// The access token (secure storage) is removed too. The install marker is
  /// kept: clearing it would make the next start look like a fresh install.
  Future<void> clearData() async {
    final pendingWithdrawals = {
      for (final key in _sharedPreferences.getKeys())
        if (key.startsWith(SharedPrefKey.pendingWithdrawalPrefix) ||
            key.startsWith(SharedPrefKey.cardTipAttemptsPrefix))
          key: _sharedPreferences.getString(key),
    };
    final installed = _sharedPreferences.getBool(SharedPrefKey.installMarker);
    await _tokens.delete();
    await _sharedPreferences.clear();
    if (installed != null) {
      await _sharedPreferences.setBool(SharedPrefKey.installMarker, installed);
    }
    for (final entry in pendingWithdrawals.entries) {
      final value = entry.value;
      if (value != null) await _sharedPreferences.setString(entry.key, value);
    }
  }

  Future<bool> storeString({required String key, required String value}) async {
    return _sharedPreferences.setString(key, value).catchError(
          (dynamic error) => throw LocalException.sharedPreferenceError(
            'Could not save $key',
            error,
          ),
        );
  }

  Future<bool> removeKey(String key) => _sharedPreferences.remove(key);

  String? getString(String key) {
    return _sharedPreferences.getString(key);
  }
}
