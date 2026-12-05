import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:injectable/injectable.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/features/safety/data/safety_failure.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';
import 'package:snip_fair/features/safety/data/safety_repository.dart';
import 'package:snip_fair/features/safety/services/appointment_location_provider.dart';

typedef SafetyClock = DateTime Function();
typedef SafetyTimerFactory = Timer Function(
  Duration duration,
  void Function() callback,
);

/// Appointment statuses in which location sharing may run (§4).
const locationSharingStatuses = {
  'in_progress',
  'confirmed',
  'completion_requested',
};

enum LocationStopReason {
  /// The user tapped Stop.
  user,

  /// The appointment left the active statuses.
  appointmentEnded,

  /// The server refused a ping (409) or reports sharing is off.
  serverStopped,
  logout,
}

enum LocationSharingPhase {
  off,

  /// Sending updates (the app is in the foreground).
  active,

  /// Sharing is on, but updates pause while the app is in the background.
  paused,

  /// Sharing is on server-side but location permission is missing.
  needsPermission,
}

@immutable
class LocationSharingStatus {
  const LocationSharingStatus({
    this.phase = LocationSharingPhase.off,
    this.lastSentAt,
    this.waitingToSend = false,
    this.backingOff = false,
    this.stopReason,
  });

  final LocationSharingPhase phase;
  final DateTime? lastSentAt;

  /// A point could not be sent (offline); the latest one goes on reconnect.
  final bool waitingToSend;

  /// The server asked us to slow down (429).
  final bool backingOff;

  /// Why sharing last stopped, when it is off.
  final LocationStopReason? stopReason;

  bool get isOn => phase != LocationSharingPhase.off;

  @override
  bool operator ==(Object other) =>
      other is LocationSharingStatus &&
      other.phase == phase &&
      other.lastSentAt == lastSentAt &&
      other.waitingToSend == waitingToSend &&
      other.backingOff == backingOff &&
      other.stopReason == stopReason;

  @override
  int get hashCode =>
      Object.hash(phase, lastSentAt, waitingToSend, backingOff, stopReason);
}

enum StartSharingOutcome {
  started,

  /// The explicit per-appointment consent was not given.
  consentRequired,
  permissionDenied,
  permissionDeniedForever,
  serviceDisabled,

  /// The server refused (appointment not active, not a participant).
  notAllowed,
  failed,
}

class _Session {
  _Session(this.appointmentId, this.viewerRole);

  final String appointmentId;
  final String viewerRole;
  StreamSubscription<LocationFix>? positionSub;
  Timer? heartbeat;
  Timer? retryTimer;
  LocationFix? pending;
  DateTime? lastFixAt;
  DateTime? lastAttemptAt;
  DateTime? lastSentAt;
  DateTime? backoffUntil;
  int rateLimitStrikes = 0;
  bool inFlight = false;
  bool fixInFlight = false;
  bool tracking = false;
  bool permissionLost = false;
  bool waitingToSend = false;
  bool verifying = false;
  bool closed = false;

  void cancelTracking() {
    tracking = false;
    unawaited(positionSub?.cancel());
    positionSub = null;
    heartbeat?.cancel();
    heartbeat = null;
    retryTimer?.cancel();
    retryTimer = null;
  }
}

/// Sends the device position for appointments the user explicitly chose to
/// share, while Snipfair is in the foreground.
///
/// - Starts only after the per-appointment consent and a "while in use"
///   permission; `POST .../location/sharing {action: start}` is the consent.
/// - Position stream (50 m) plus a 60 s heartbeat; pings go out at most once
///   per [minPingInterval] (the server minimum is 30 s).
/// - 409 stops locally, 429 backs off, offline keeps only the latest point
///   and sends it when the server answers again.
/// - Pauses when the app goes to the background (no background tracking in
///   this version) and resumes in the foreground; stops on Stop, logout and
///   when the appointment leaves the active statuses.
@LazySingleton()
class AppointmentLocationSharingService with WidgetsBindingObserver {
  AppointmentLocationSharingService(
    this._repository,
    this._provider, {
    @ignoreParam SafetyClock? clock,
    @ignoreParam SafetyTimerFactory? timerFactory,
    @ignoreParam AppRefreshBus? refreshBus,
    @ignoreParam SessionStatusHolder? sessionStatus,
    @ignoreParam bool observeAppLifecycle = true,
  })  : _clock = clock ?? DateTime.now,
        _timer = timerFactory ?? Timer.new,
        _sessionStatus = sessionStatus,
        _observesLifecycle = observeAppLifecycle {
    _active = this;
    if (_observesLifecycle) {
      final binding = WidgetsBinding.instance;
      binding.addObserver(this);
      final state = binding.lifecycleState;
      _foreground = state == null || state == AppLifecycleState.resumed;
    }
    _refreshSub = (refreshBus ?? registeredRefreshBus)
        ?.on({RefreshKind.appointmentDetail, RefreshKind.safety}).listen(
      _onRefreshTopic,
    );
  }

  static const minPingInterval = Duration(seconds: 60);
  static const heartbeatInterval = Duration(seconds: 60);
  static const maxBackoff = Duration(minutes: 5);
  static const distanceFilterMeters = 50;

  static AppointmentLocationSharingService? _active;

  /// Stops every session of the live service (if one was ever created) and
  /// tells the server. Called on logout, before the token is dropped.
  static Future<void> stopAllActive() async {
    await _active?.stopAll();
  }

  final SafetyRepository _repository;
  final AppointmentLocationProvider _provider;
  final SafetyClock _clock;
  final SafetyTimerFactory _timer;
  final SessionStatusHolder? _sessionStatus;
  final bool _observesLifecycle;
  StreamSubscription<RefreshTopic>? _refreshSub;

  bool _foreground = true;
  final Map<String, _Session> _sessions = {};
  final Map<String, LocationStopReason> _lastStop = {};
  final _changes = StreamController<String>.broadcast();

  /// Emits an appointment id whenever its sharing status changes.
  Stream<String> get changes => _changes.stream;

  bool get isForeground => _foreground;

  bool isSharing(String appointmentId) => _sessions.containsKey(appointmentId);

  LocationSharingStatus statusFor(String appointmentId) {
    final s = _sessions[appointmentId];
    if (s == null) {
      return LocationSharingStatus(stopReason: _lastStop[appointmentId]);
    }
    final LocationSharingPhase phase;
    if (s.permissionLost) {
      phase = LocationSharingPhase.needsPermission;
    } else if (!_foreground) {
      phase = LocationSharingPhase.paused;
    } else {
      phase = LocationSharingPhase.active;
    }
    return LocationSharingStatus(
      phase: phase,
      lastSentAt: s.lastSentAt,
      waitingToSend: s.waitingToSend,
      backingOff: s.backoffUntil != null && _clock().isBefore(s.backoffUntil!),
    );
  }

  void _notify(String appointmentId) {
    if (!_changes.isClosed) _changes.add(appointmentId);
  }

  bool get _authenticated =>
      (_sessionStatus ?? registeredSessionStatus)?.isAuthenticated ?? true;

  // -------------------------------------------------------------------------
  // Start / stop
  // -------------------------------------------------------------------------

  /// Starts sharing for [appointmentId]. [consentConfirmed] must come from
  /// the explicit per-appointment consent the user just accepted.
  Future<StartSharingOutcome> start(
    String appointmentId, {
    required String viewerRole,
    required bool consentConfirmed,
  }) async {
    if (!consentConfirmed) return StartSharingOutcome.consentRequired;
    final existing = _sessions[appointmentId];
    if (existing != null && !existing.permissionLost) {
      return StartSharingOutcome.started;
    }

    final access = await _ensureAccess();
    if (access != LocationAccess.granted) return _accessOutcome(access);

    final result = await _repository.setLocationSharing(
      appointmentId,
      start: true,
    );
    return result.when(
      success: (sharing) {
        if (!sharing) return StartSharingOutcome.notAllowed;
        _begin(appointmentId, viewerRole);
        return StartSharingOutcome.started;
      },
      failure: (error) {
        switch (classifySafetyFailure(error)) {
          case SafetyFailureKind.locationNotActive:
          case SafetyFailureKind.conflict:
          case SafetyFailureKind.forbidden:
          case SafetyFailureKind.notFound:
          case SafetyFailureKind.validation:
            return StartSharingOutcome.notAllowed;
          // ignore: no_default_cases
          default:
            return StartSharingOutcome.failed;
        }
      },
    );
  }

  /// Asks for permission again for a session whose permission was lost.
  Future<StartSharingOutcome> retryPermission(String appointmentId) async {
    final s = _sessions[appointmentId];
    if (s == null) return StartSharingOutcome.notAllowed;
    final access = await _ensureAccess();
    if (access != LocationAccess.granted) return _accessOutcome(access);
    if (!identical(_sessions[appointmentId], s)) {
      return StartSharingOutcome.notAllowed;
    }
    s.permissionLost = false;
    if (_foreground) _startTracking(s);
    _notify(appointmentId);
    return StartSharingOutcome.started;
  }

  Future<LocationAccess> _ensureAccess() async {
    var access = await _provider.checkAccess();
    if (access == LocationAccess.denied) {
      access = await _provider.requestAccess();
    }
    return access;
  }

  StartSharingOutcome _accessOutcome(LocationAccess access) {
    switch (access) {
      case LocationAccess.granted:
        return StartSharingOutcome.started;
      case LocationAccess.denied:
        return StartSharingOutcome.permissionDenied;
      case LocationAccess.deniedForever:
        return StartSharingOutcome.permissionDeniedForever;
      case LocationAccess.serviceDisabled:
        return StartSharingOutcome.serviceDisabled;
    }
  }

  void _begin(String appointmentId, String viewerRole) {
    _lastStop.remove(appointmentId);
    final s = _sessions[appointmentId] ?? _Session(appointmentId, viewerRole);
    _sessions[appointmentId] = s;
    s.permissionLost = false;
    if (_foreground) _startTracking(s);
    _notify(appointmentId);
  }

  /// The server says this user is already sharing (e.g. after an app
  /// restart): resume sending without prompting, if permission is granted.
  Future<void> resumeIfServerSharing(
    String appointmentId, {
    required String viewerRole,
    required String status,
  }) async {
    if (_sessions.containsKey(appointmentId)) return;
    if (!locationSharingStatuses.contains(status)) return;
    // The user stopped it here; a stale server read must not restart it.
    if (_lastStop[appointmentId] == LocationStopReason.user) return;
    final access = await _provider.checkAccess();
    if (_sessions.containsKey(appointmentId)) return;
    final s = _Session(appointmentId, viewerRole);
    _sessions[appointmentId] = s;
    if (access == LocationAccess.granted) {
      if (_foreground) _startTracking(s);
    } else {
      s.permissionLost = true;
    }
    _notify(appointmentId);
  }

  /// The user tapped Stop: stop locally, then tell the server.
  Future<bool> stop(String appointmentId) async {
    _stopLocal(appointmentId, LocationStopReason.user);
    final result = await _repository.setLocationSharing(
      appointmentId,
      start: false,
    );
    return result.when(
      success: (_) => true,
      failure: (error) {
        // Already off server-side is a success for the user.
        final kind = classifySafetyFailure(error);
        return kind == SafetyFailureKind.locationNotActive ||
            kind == SafetyFailureKind.conflict ||
            kind == SafetyFailureKind.notFound;
      },
    );
  }

  /// Stops sending for [appointmentId] without calling the server.
  void stopLocally(String appointmentId, LocationStopReason reason) =>
      _stopLocal(appointmentId, reason);

  void _stopLocal(String appointmentId, LocationStopReason reason) {
    final s = _sessions.remove(appointmentId);
    _lastStop[appointmentId] = reason;
    if (s == null) return;
    s
      ..closed = true
      ..cancelTracking();
    _notify(appointmentId);
  }

  /// The appointment's status as the app last saw it; leaving the active
  /// statuses stops sharing locally (the server stops it too).
  void onAppointmentStatus(String appointmentId, String? status) {
    if (status == null || locationSharingStatuses.contains(status)) return;
    if (_sessions.containsKey(appointmentId)) {
      _stopLocal(appointmentId, LocationStopReason.appointmentEnded);
    }
  }

  /// Stops all sessions; with [notifyServer], also `POST ... stop` each
  /// (bounded, never throws).
  Future<void> stopAll({
    LocationStopReason reason = LocationStopReason.logout,
    bool notifyServer = true,
  }) async {
    final ids = _sessions.keys.toList();
    for (final id in ids) {
      _stopLocal(id, reason);
    }
    if (!notifyServer || ids.isEmpty) return;
    try {
      await Future.wait(
        ids.map((id) => _repository.setLocationSharing(id, start: false)),
      ).timeout(const Duration(seconds: 5));
    } catch (_) {
      // The server also stops sharing when the appointment ends.
    }
  }

  // -------------------------------------------------------------------------
  // Foreground / background
  // -------------------------------------------------------------------------

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        unawaited(setForeground(foreground: true));
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        unawaited(setForeground(foreground: false));
      case AppLifecycleState.inactive:
        // Brief interruptions (incoming call banner, control centre).
        break;
    }
  }

  /// Background: stop the position stream and timers (nothing is sent).
  /// Foreground: re-check permission and resume.
  Future<void> setForeground({required bool foreground}) async {
    if (_foreground == foreground) return;
    _foreground = foreground;
    final sessions = _sessions.values.toList();
    if (!foreground) {
      for (final s in sessions) {
        s.cancelTracking();
        _notify(s.appointmentId);
      }
      return;
    }
    if (sessions.isEmpty) return;
    final access = await _provider.checkAccess();
    for (final s in sessions) {
      if (s.closed || !_foreground) continue;
      if (access == LocationAccess.granted) {
        s.permissionLost = false;
        _startTracking(s);
      } else {
        s.permissionLost = true;
      }
      _notify(s.appointmentId);
    }
  }

  // -------------------------------------------------------------------------
  // Pings
  // -------------------------------------------------------------------------

  void _startTracking(_Session s) {
    if (s.tracking || s.closed) return;
    s.tracking = true;
    s.positionSub = _provider.positionStream().listen(
      (fix) => _onFix(s, fix),
      onError: (Object _) {
        // Permission revoked or services switched off mid-stream.
        unawaited(_recheckAccess(s));
      },
      cancelOnError: false,
    );
    _scheduleHeartbeat(s);
    unawaited(_heartbeat(s));
  }

  Future<void> _recheckAccess(_Session s) async {
    final access = await _provider.checkAccess();
    if (s.closed || access == LocationAccess.granted) return;
    s
      ..cancelTracking()
      ..permissionLost = true;
    _notify(s.appointmentId);
  }

  void _scheduleHeartbeat(_Session s) {
    s.heartbeat?.cancel();
    s.heartbeat = _timer(heartbeatInterval, () {
      if (!s.tracking || s.closed) return;
      _scheduleHeartbeat(s);
      unawaited(_heartbeat(s));
    });
  }

  /// Takes a fresh fix when the stream has been quiet (a stationary user
  /// still sends one point per interval), then tries to send.
  Future<void> _heartbeat(_Session s) async {
    if (!s.tracking || s.closed) return;
    final now = _clock();
    final quiet = s.lastFixAt == null ||
        now.difference(s.lastFixAt!) >= heartbeatInterval;
    if (s.pending == null && quiet && !s.fixInFlight) {
      s.fixInFlight = true;
      final fix = await _provider.currentPosition();
      s.fixInFlight = false;
      if (!s.tracking || s.closed) return;
      if (fix != null && fix.isValid) {
        final pending = s.pending;
        if (pending == null || pending.recordedAt.isBefore(fix.recordedAt)) {
          s.pending = fix;
        }
        s.lastFixAt = _clock();
      }
    }
    await _trySend(s);
  }

  void _onFix(_Session s, LocationFix fix) {
    if (!s.tracking || s.closed || !fix.isValid) return;
    // Only the latest point is ever kept.
    s
      ..pending = fix
      ..lastFixAt = _clock();
    unawaited(_trySend(s));
  }

  DateTime? _later(DateTime? a, DateTime? b) {
    if (a == null) return b;
    if (b == null) return a;
    return a.isAfter(b) ? a : b;
  }

  void _scheduleRetry(_Session s, Duration delay) {
    s.retryTimer?.cancel();
    s.retryTimer = _timer(delay, () {
      s.retryTimer = null;
      unawaited(_trySend(s));
    });
  }

  Future<void> _trySend(_Session s) async {
    if (!s.tracking || s.closed || s.inFlight || !_foreground) return;
    if (!_authenticated) {
      await stopAll(notifyServer: false);
      return;
    }
    final fix = s.pending;
    if (fix == null) return;

    final now = _clock();
    final notBefore = _later(
      s.lastAttemptAt?.add(minPingInterval),
      s.backoffUntil,
    );
    if (notBefore != null && now.isBefore(notBefore)) {
      if (s.retryTimer == null) _scheduleRetry(s, notBefore.difference(now));
      return;
    }

    s
      ..inFlight = true
      ..lastAttemptAt = now;
    final result = await _repository.sendLocation(s.appointmentId, fix);
    s.inFlight = false;
    if (s.closed || !identical(_sessions[s.appointmentId], s)) return;

    result.when(
      success: (_) {
        if (identical(s.pending, fix)) s.pending = null;
        s
          ..lastSentAt = now
          ..waitingToSend = false
          ..rateLimitStrikes = 0
          ..backoffUntil = null;
        _notify(s.appointmentId);
        // A newer point arrived meanwhile: it waits for the next slot.
        if (s.pending != null) unawaited(_trySend(s));
      },
      failure: (error) {
        switch (classifySafetyFailure(error)) {
          case SafetyFailureKind.locationNotActive:
          case SafetyFailureKind.conflict:
          case SafetyFailureKind.notFound:
          case SafetyFailureKind.forbidden:
            _stopLocal(s.appointmentId, LocationStopReason.serverStopped);
          case SafetyFailureKind.rateLimited:
            s.rateLimitStrikes++;
            var backoff = minPingInterval * (1 << s.rateLimitStrikes);
            if (backoff > maxBackoff) backoff = maxBackoff;
            s.backoffUntil = now.add(backoff);
            _scheduleRetry(s, backoff);
            _notify(s.appointmentId);
          case SafetyFailureKind.validation:
            // That point was refused; the next one is sent normally.
            if (identical(s.pending, fix)) s.pending = null;
          case SafetyFailureKind.offline:
          case SafetyFailureKind.server:
          case SafetyFailureKind.blocked:
          case SafetyFailureKind.other:
            s.waitingToSend = true;
            _scheduleRetry(s, minPingInterval);
            _notify(s.appointmentId);
        }
      },
    );
  }

  // -------------------------------------------------------------------------
  // Appointment refreshes
  // -------------------------------------------------------------------------

  void _onRefreshTopic(RefreshTopic topic) {
    for (final s in _sessions.values.toList()) {
      if (topic.concernsAppointment(s.appointmentId)) {
        unawaited(_verifyServerState(s));
      }
    }
  }

  /// After an appointment push: if the server no longer has this user
  /// sharing (the appointment ended, or sharing stopped elsewhere), stop.
  Future<void> _verifyServerState(_Session s) async {
    if (s.verifying || s.closed) return;
    s.verifying = true;
    final result = await _repository.getLocation(s.appointmentId);
    s.verifying = false;
    if (s.closed) return;
    result.when(
      success: (snapshot) {
        final mine = snapshot.forRole(s.viewerRole);
        if (mine != null && !mine.sharing) {
          _stopLocal(s.appointmentId, LocationStopReason.serverStopped);
        }
      },
      failure: (error) {
        final kind = classifySafetyFailure(error);
        if (kind == SafetyFailureKind.forbidden ||
            kind == SafetyFailureKind.notFound) {
          _stopLocal(s.appointmentId, LocationStopReason.serverStopped);
        }
      },
    );
  }

  @disposeMethod
  Future<void> dispose() async {
    if (_observesLifecycle) WidgetsBinding.instance.removeObserver(this);
    for (final s in _sessions.values) {
      s
        ..closed = true
        ..cancelTracking();
    }
    _sessions.clear();
    await _refreshSub?.cancel();
    await _changes.close();
    if (identical(_active, this)) _active = null;
  }
}
