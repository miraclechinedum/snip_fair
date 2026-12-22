import 'package:shared_preferences/shared_preferences.dart';
import 'package:snip_fair/core/di/injector.dart';

/// Remembers which inactivity switch-off a stylist has acknowledged, so the
/// explanation is not shown again for the same one.
///
/// Stored in [SharedPreferences] under
/// `stylist_inactivity_notice_ack.v1.<userKey>` as the backend's
/// `availability_off_at` value. A later switch-off has a different value, so
/// it is explained again. Falls back to memory when no preferences exist.
class InactivityNoticeStore {
  InactivityNoticeStore([this._prefs]);

  /// The app-wide store (persistent once dependency injection is ready).
  factory InactivityNoticeStore.shared() => _shared ??= InactivityNoticeStore(
        getIt.isRegistered<SharedPreferences>()
            ? getIt<SharedPreferences>()
            : null,
      );

  static InactivityNoticeStore? _shared;

  final SharedPreferences? _prefs;
  final Map<String, String> _memory = {};

  static String keyFor(String userKey) =>
      'stylist_inactivity_notice_ack.v1.$userKey';

  bool isAcknowledged(String userKey, String offAt) =>
      (_prefs?.getString(keyFor(userKey)) ?? _memory[userKey]) == offAt;

  Future<void> acknowledge(String userKey, String offAt) async {
    _memory[userKey] = offAt;
    await _prefs?.setString(keyFor(userKey), offAt);
  }
}
