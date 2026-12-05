import 'dart:async';
import 'dart:ui' show Rect;

import 'package:snip_fair/core/data/models/server_error.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';
import 'package:snip_fair/features/safety/data/safety_repository.dart';
import 'package:snip_fair/features/safety/services/appointment_location_provider.dart';
import 'package:snip_fair/features/safety/services/safety_platform.dart';

RemoteException httpFailure(int status, {String? code, String? message}) =>
    RemoteException.serverError(
      status,
      ServerError(message: message ?? 'Refused'),
      code: code,
    );

const offlineFailure = RemoteException.timeoutError();

/// A well-formed share link: `{base}/s/{43-character base64url token}`.
const kFakeShareUrl =
    'https://snipfair.test/s/AbCdEfGhIjKlMnOpQrStUvWxYz0123456789-_AbCdE';

ApiResult<T> ok<T>(T data) => ApiResult.success(data: data);
ApiResult<T> err<T>(RemoteException error) => ApiResult.failure(error: error);

/// A recorded repository call.
class SafetyCall {
  SafetyCall(this.name, [this.args = const {}]);

  final String name;
  final Map<String, Object?> args;

  @override
  String toString() => 'SafetyCall($name, $args)';
}

/// In-memory [SafetyRepository]. Each response is a function so tests can
/// change answers between calls; [gate] holds a call until completed.
class FakeSafetyRepository implements SafetyRepository {
  final calls = <SafetyCall>[];

  List<SafetyCall> callsNamed(String name) =>
      calls.where((c) => c.name == name).toList();

  ApiResult<EmergencyInfo> Function() emergencyInfo = () => err(offlineFailure);
  ApiResult<String?> Function() help = () => ok('SC-1001');
  ApiResult<CreatedSafetyReport> Function(SafetyReportDraft) report =
      (_) => ok(const CreatedSafetyReport(reference: 'SC-2002'));
  ApiResult<List<SafetyReportSummary>> Function() reports = () => ok(const []);
  ApiResult<SafetyReportDetail> Function(String) reportDetail =
      (ref) => ok(SafetyReportDetail(reference: ref, status: 'open'));
  ApiResult<CreatedAppointmentShare> Function() createShareResult = () => ok(
        CreatedAppointmentShare(
          id: '7',
          url: kFakeShareUrl,
          expiresAt: DateTime.now().toUtc().add(const Duration(hours: 20)),
        ),
      );

  /// Holds createShare until completed (repeated-tap tests).
  Completer<void>? createShareGate;
  ApiResult<List<AppointmentShare>> Function() shares = () => ok(const []);
  ApiResult<bool> Function() revoke = () => ok(true);
  ApiResult<int> Function() revokeAll = () => ok(1);
  ApiResult<bool> Function(bool start) sharing = ok;
  ApiResult<bool> Function() ping = () => ok(true);
  ApiResult<AppointmentLocationSnapshot> Function() location = () => ok(
        AppointmentLocationSnapshot(
          participants: const [],
          fetchedAt: DateTime.now(),
        ),
      );
  ApiResult<List<PendingCheckin>> Function() checkins = () => ok(const []);
  ApiResult<CheckinResult> Function() checkinResponse =
      () => ok(const CheckinResult(id: 'c1'));
  ApiResult<List<BlockedUser>> Function() blocked = () => ok(const []);
  ApiResult<bool> Function() block = () => ok(true);
  ApiResult<bool> Function() unblock = () => ok(true);

  /// When set, `sendLocation` waits for it.
  Completer<void>? pingGate;

  @override
  Future<ApiResult<EmergencyInfo>> getEmergencyInfo() async {
    calls.add(SafetyCall('emergencyInfo'));
    return emergencyInfo();
  }

  @override
  Future<ApiResult<String?>> requestHelp(
    String appointmentId, {
    String? message,
  }) async {
    calls.add(SafetyCall('help', {'id': appointmentId, 'message': message}));
    return help();
  }

  @override
  Future<ApiResult<CreatedSafetyReport>> submitReport(
    SafetyReportDraft draft,
  ) async {
    calls.add(SafetyCall('report', {'draft': draft}));
    return report(draft);
  }

  @override
  Future<ApiResult<List<SafetyReportSummary>>> getReports() async {
    calls.add(SafetyCall('reports'));
    return reports();
  }

  @override
  Future<ApiResult<SafetyReportDetail>> getReport(String reference) async {
    calls.add(SafetyCall('reportDetail', {'reference': reference}));
    return reportDetail(reference);
  }

  @override
  Future<ApiResult<CreatedAppointmentShare>> createShare(
    String appointmentId,
  ) async {
    calls.add(SafetyCall('createShare', {'id': appointmentId}));
    final gate = createShareGate;
    if (gate != null) await gate.future;
    return createShareResult();
  }

  @override
  Future<ApiResult<List<AppointmentShare>>> getShares(
    String appointmentId,
  ) async {
    calls.add(SafetyCall('shares', {'id': appointmentId}));
    return shares();
  }

  @override
  Future<ApiResult<bool>> revokeShare(
    String appointmentId,
    String shareId,
  ) async {
    calls.add(SafetyCall('revoke', {'id': appointmentId, 'shareId': shareId}));
    return revoke();
  }

  @override
  Future<ApiResult<int>> revokeAllShares(String appointmentId) async {
    calls.add(SafetyCall('revokeAll', {'id': appointmentId}));
    return revokeAll();
  }

  @override
  Future<ApiResult<bool>> setLocationSharing(
    String appointmentId, {
    required bool start,
  }) async {
    calls.add(SafetyCall('sharing', {'id': appointmentId, 'start': start}));
    return sharing(start);
  }

  @override
  Future<ApiResult<bool>> sendLocation(
    String appointmentId,
    LocationFix fix,
  ) async {
    calls.add(SafetyCall('ping', {'id': appointmentId, 'fix': fix}));
    final gate = pingGate;
    if (gate != null) await gate.future;
    return ping();
  }

  @override
  Future<ApiResult<AppointmentLocationSnapshot>> getLocation(
    String appointmentId,
  ) async {
    calls.add(SafetyCall('location', {'id': appointmentId}));
    return location();
  }

  @override
  Future<ApiResult<List<PendingCheckin>>> getPendingCheckins(
    String appointmentId,
  ) async {
    calls.add(SafetyCall('checkins', {'id': appointmentId}));
    return checkins();
  }

  @override
  Future<ApiResult<CheckinResult>> respondToCheckin(
    String appointmentId,
    String checkinId, {
    required CheckinResponseKind response,
    int? extendMinutes,
  }) async {
    calls.add(
      SafetyCall('respond', {
        'id': appointmentId,
        'checkinId': checkinId,
        'response': response,
        'extend': extendMinutes,
      }),
    );
    return checkinResponse();
  }

  @override
  Future<ApiResult<List<BlockedUser>>> getBlockedUsers() async {
    calls.add(SafetyCall('blocked'));
    return blocked();
  }

  @override
  Future<ApiResult<bool>> blockUser(String userId, {String? reason}) async {
    calls.add(SafetyCall('block', {'userId': userId}));
    return block();
  }

  @override
  Future<ApiResult<bool>> unblockUser(String userId) async {
    calls.add(SafetyCall('unblock', {'userId': userId}));
    return unblock();
  }
}

/// A device location that never touches real location services.
class FakeLocationProvider implements AppointmentLocationProvider {
  LocationAccess access = LocationAccess.granted;

  /// What a permission request turns [access] into.
  LocationAccess accessAfterRequest = LocationAccess.granted;
  int checkCount = 0;
  int requestCount = 0;
  int openAppSettingsCount = 0;
  int openLocationSettingsCount = 0;
  LocationFix? current;
  int currentPositionCount = 0;

  StreamController<LocationFix>? _controller;
  int streamListens = 0;

  bool get isStreaming => _controller?.hasListener ?? false;

  void emit(LocationFix fix) => _controller?.add(fix);

  @override
  Future<LocationAccess> checkAccess() async {
    checkCount++;
    return access;
  }

  @override
  Future<LocationAccess> requestAccess() async {
    requestCount++;
    if (access == LocationAccess.denied) access = accessAfterRequest;
    return access;
  }

  @override
  Stream<LocationFix> positionStream({int distanceFilterMeters = 50}) {
    final controller = StreamController<LocationFix>();
    controller.onListen = () => streamListens++;
    _controller = controller;
    return controller.stream;
  }

  @override
  Future<LocationFix?> currentPosition() async {
    currentPositionCount++;
    return current;
  }

  @override
  Future<bool> openAppSettings() async {
    openAppSettingsCount++;
    return true;
  }

  @override
  Future<bool> openLocationSettings() async {
    openLocationSettingsCount++;
    return true;
  }
}

LocationFix fixAt(DateTime at, {double lat = -26.2, double lng = 28.04}) =>
    LocationFix(latitude: lat, longitude: lng, accuracy: 12, recordedAt: at);

/// Manual clock + timers for throttling tests.
class FakeTime {
  FakeTime([DateTime? start]) : now = start ?? DateTime.utc(2026, 11, 27, 10);

  DateTime now;
  final _timers = <_FakeTimer>[];

  DateTime clock() => now;

  Timer timer(Duration duration, void Function() callback) {
    final timer = _FakeTimer(now.add(duration), callback);
    _timers.add(timer);
    return timer;
  }

  int get activeTimers => _timers.where((t) => t.isActive).length;

  /// Moves time forward, firing due timers in order.
  Future<void> advance(Duration duration) async {
    final target = now.add(duration);
    while (true) {
      final due = _timers
          .where((t) => t.isActive && !t.due.isAfter(target))
          .toList()
        ..sort((a, b) => a.due.compareTo(b.due));
      if (due.isEmpty) break;
      final next = due.first;
      if (next.due.isAfter(now)) now = next.due;
      next.fire();
      await flush();
    }
    now = target;
    await flush();
  }
}

class _FakeTimer implements Timer {
  _FakeTimer(this.due, this._callback);

  final DateTime due;
  final void Function() _callback;
  bool _active = true;

  void fire() {
    if (!_active) return;
    _active = false;
    _callback();
  }

  @override
  void cancel() => _active = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => _active ? 0 : 1;
}

/// Lets queued microtasks and zero-delay futures run.
Future<void> flush() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

class FakeLauncher implements SafetyLauncher {
  final launched = <Uri>[];
  bool result = true;

  /// Thrown instead of answering, when set.
  Object? error;

  /// Holds the launch open until completed (in-flight tests).
  Completer<void>? gate;

  @override
  Future<bool> launch(Uri uri) async {
    launched.add(uri);
    final pending = gate;
    if (pending != null) await pending.future;
    final failure = error;
    if (failure != null) throw failure;
    return result;
  }
}

class FakeShareSheet implements SafetyShareSheet {
  final shared = <String>[];
  final subjects = <String?>[];
  ShareSheetOutcome outcome = ShareSheetOutcome.shared;

  @override
  Future<ShareSheetOutcome> shareText(
    String text, {
    String? subject,
    Rect? origin,
  }) async {
    shared.add(text);
    subjects.add(subject);
    return outcome;
  }
}
