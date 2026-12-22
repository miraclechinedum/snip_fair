import 'package:flutter/widgets.dart';
import 'package:snip_fair/core/data/models/remote/simple_response.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/network/api_result.dart';

/// Reports genuine foreground use of the app by a signed-in stylist
/// (`POST /stylist/activity`), which keeps them inside the backend's 30-day
/// inactivity window. Other API traffic does not count there, because much of
/// it happens without the stylist using the app (push-token rotation, polling,
/// realtime reconnects).
///
/// Called when the signed-in app starts and whenever it returns to the
/// foreground. Sends only while the app is actually in the foreground
/// ([AppLifecycleState.resumed]), at most once per [minInterval] per stylist,
/// never two at once. A failed report is simply tried again on the next
/// return to the foreground. It never changes availability.
class StylistActivityReporter {
  StylistActivityReporter(
    this._report, {
    DateTime Function()? clock,
    this.minInterval = const Duration(hours: 1),
  }) : _clock = clock ?? DateTime.now;

  /// The app-wide reporter, sending through the [ProfileRepository]. Before
  /// dependency injection is ready it reports nothing (and is not kept).
  factory StylistActivityReporter.shared() {
    final existing = _shared;
    if (existing != null) return existing;
    if (!getIt.isRegistered<ProfileRepository>()) {
      return StylistActivityReporter(
        () async => throw StateError('dependencies not ready'),
      );
    }
    return _shared = StylistActivityReporter(
      getIt<ProfileRepository>().reportStylistActivity,
    );
  }

  static StylistActivityReporter? _shared;

  final Future<ApiResult<SimpleResponse>> Function() _report;
  final DateTime Function() _clock;
  final Duration minInterval;

  final Map<String, DateTime> _lastReported = {};
  bool _inFlight = false;

  /// Reports foreground use when [isStylist] and [lifecycle] is resumed.
  /// Returns whether a report was accepted by the backend.
  Future<bool> onForeground({
    required bool isStylist,
    required AppLifecycleState? lifecycle,
    required String userKey,
  }) async {
    if (!isStylist || lifecycle != AppLifecycleState.resumed || _inFlight) {
      return false;
    }
    final now = _clock();
    final last = _lastReported[userKey];
    if (last != null && now.difference(last) < minInterval) return false;

    _inFlight = true;
    try {
      final ok = (await _report()).when(
        success: (_) => true,
        failure: (_) => false,
      );
      if (ok) _lastReported[userKey] = now;
      return ok;
    } catch (_) {
      return false;
    } finally {
      _inFlight = false;
    }
  }
}
