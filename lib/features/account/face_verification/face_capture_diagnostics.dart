import 'dart:async';
import 'dart:io' show Platform;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// The `veris_capture` package this build uses (pubspec.lock). A test keeps
/// it in step with the lock file.
const verisCaptureVersion = '1.4.0';

/// The native Veris SDK each platform runs under that plugin. From 1.4.0
/// both ship with the plugin itself. iOS: VerisCaptureSDK.xcframework inside
/// the veris_capture pod (no separate VerisCapture pod); a test keeps it in
/// step with ios/Podfile.lock. Android: the plugin's own dependency
/// (com.verisinfra:veris-capture-android).
const verisIosSdkVersion = '1.4.0';
const verisAndroidSdkVersion = '1.4.0';

/// The native SDK version for [platform] (`ios` / `android`), else null.
String? verisNativeSdkVersion(String platform) => switch (platform) {
      'ios' => verisIosSdkVersion,
      'android' => verisAndroidSdkVersion,
      _ => null,
    };

/// Camera permission as the OS reports it, read WITHOUT prompting.
enum CameraAuthorization {
  authorized,

  /// iOS: never asked yet (the provider's camera screen will ask).
  notDetermined,

  /// Android: not granted. Android cannot tell "never asked" from "denied"
  /// without prompting, so this never blocks a check.
  notGranted,

  /// iOS: the user refused; only Settings can change it.
  denied,

  /// iOS: blocked by device management / parental controls.
  restricted,
  unknown;

  /// Whether a check can never get the camera until the user changes it in
  /// Settings (so no provider session should be opened).
  bool get blocksCapture =>
      this == CameraAuthorization.denied ||
      this == CameraAuthorization.restricted;

  static CameraAuthorization parse(Object? value) => switch (value) {
        'authorized' => CameraAuthorization.authorized,
        'notDetermined' => CameraAuthorization.notDetermined,
        'notGranted' => CameraAuthorization.notGranted,
        'denied' => CameraAuthorization.denied,
        'restricted' => CameraAuthorization.restricted,
        _ => CameraAuthorization.unknown,
      };
}

/// Facts about the device, with nothing that identifies the person.
@immutable
class FaceDeviceFacts {
  const FaceDeviceFacts({
    this.platform = 'unknown',
    this.osVersion = 'unknown',
    this.deviceModel = 'unknown',
    this.appVersion = 'unknown',
    this.interfaceOrientation = 'unknown',
  });

  final String platform;
  final String osVersion;

  /// Hardware model identifier (e.g. `iPhone15,2`), never the device name
  /// the user gave the phone.
  final String deviceModel;
  final String appVersion;

  /// The app's interface orientation when the check started.
  final String interfaceOrientation;
}

/// Reads [FaceDeviceFacts] and the camera permission, and opens the app's
/// settings. Never prompts, never opens the camera, never throws.
abstract class FaceDeviceProbe {
  Future<FaceDeviceFacts> facts();
  Future<CameraAuthorization> cameraAuthorization();
  Future<bool> openSettings();
}

/// The app's probe: `device_info_plus`, `package_info_plus` and the app's own
/// read-only `com.snipfair.app/face_diagnostics` channel (AppDelegate /
/// MainActivity). Every call is bounded; failures read as `unknown`.
class PlatformFaceDeviceProbe implements FaceDeviceProbe {
  const PlatformFaceDeviceProbe();

  static const channel = MethodChannel('com.snipfair.app/face_diagnostics');
  static const _limit = Duration(seconds: 2);

  static bool get _mobile => !kIsWeb && (Platform.isIOS || Platform.isAndroid);

  Future<T?> _bounded<T>(Future<T> Function() read) async {
    try {
      return await read().timeout(_limit);
    } on Object {
      return null;
    }
  }

  @override
  Future<FaceDeviceFacts> facts() async {
    if (!_mobile) return const FaceDeviceFacts(platform: 'other');
    final info = await _bounded(PackageInfo.fromPlatform);
    final orientation =
        await _bounded(() => channel.invokeMethod<String>('orientation'));
    final appVersion =
        info == null ? 'unknown' : '${info.version}+${info.buildNumber}';
    if (Platform.isIOS) {
      final ios = await _bounded(() => DeviceInfoPlugin().iosInfo);
      return FaceDeviceFacts(
        platform: 'ios',
        osVersion: ios?.systemVersion ?? 'unknown',
        deviceModel: ios?.utsname.machine ?? 'unknown',
        appVersion: appVersion,
        interfaceOrientation: orientation ?? 'unknown',
      );
    }
    final android = await _bounded(() => DeviceInfoPlugin().androidInfo);
    return FaceDeviceFacts(
      platform: 'android',
      osVersion: android == null
          ? 'unknown'
          : '${android.version.release} (API ${android.version.sdkInt})',
      deviceModel: android == null
          ? 'unknown'
          : '${android.manufacturer} ${android.model}',
      appVersion: appVersion,
      interfaceOrientation: orientation ?? 'unknown',
    );
  }

  @override
  Future<CameraAuthorization> cameraAuthorization() async {
    if (!_mobile) return CameraAuthorization.unknown;
    return CameraAuthorization.parse(
      await _bounded<String?>(
        () => channel.invokeMethod<String>('cameraAuthorization'),
      ),
    );
  }

  @override
  Future<bool> openSettings() async {
    if (!_mobile) return false;
    return await _bounded(() => channel.invokeMethod<bool>('openSettings')) ??
        false;
  }
}

/// What the provider SDK did in one run, as seen through its Dart API.
/// Contains NO session nonce, token, license key, signed result, score or
/// image: only statuses, a numeric error code, timing and the settings the
/// app passed.
@immutable
class LivenessRunDiagnostics {
  const LivenessRunDiagnostics({
    this.sdkInit = 'not_started',
    this.sdkResult = 'not_started',
    this.sdkErrorCode,
    this.captureDuration,
    this.sessionSettings = const {},
  });

  /// `ready`, `already_ready`, `grace_period`, `expired`, `error`,
  /// `exception`, `not_started`.
  final String sdkInit;

  /// `success`, `failure`, `cancelled`, `subscription_inactive`, `error`,
  /// `exception`, `not_started`.
  final String sdkResult;
  final int? sdkErrorCode;

  /// From `startVerification` to its answer (the provider's camera screen).
  final Duration? captureDuration;

  /// The capture settings the app passed (strictness, retries, ...).
  final Map<String, Object> sessionSettings;
}

/// Everything support (or Veris) needs about one attempt, and nothing
/// biometric. Shown to the user only when they ask to copy it.
@immutable
class FaceCaptureDiagnostics {
  const FaceCaptureDiagnostics({
    required this.startedAt,
    required this.device,
    required this.cameraAuthorization,
    required this.outcome,
    this.environment,
    this.run,
    this.guidance,
    this.totalDuration,
    this.appWatchdogFired = false,
    this.backendVerdict,
    this.backendReason,
    this.consecutiveTimeouts = 0,
  });

  final DateTime startedAt;
  final FaceDeviceFacts device;
  final CameraAuthorization cameraAuthorization;
  final String? environment;
  final LivenessRunDiagnostics? run;

  /// The app-level outcome (LivenessOutcome name, or `camera_blocked`,
  /// `session_not_started`).
  final String outcome;
  final String? guidance;
  final Duration? totalDuration;
  final bool appWatchdogFired;

  /// `verified`, `not_verified` or `error` (after a completed capture).
  final String? backendVerdict;
  final String? backendReason;
  final int consecutiveTimeouts;

  /// The provider ended the session itself because it timed out (4002).
  bool get sdkSessionTimedOut => run?.sdkErrorCode == 4002;

  Map<String, Object?> toJson() => {
        'started_at': startedAt.toUtc().toIso8601String(),
        'platform': device.platform,
        'os_version': device.osVersion,
        'device_model': device.deviceModel,
        'app_version': device.appVersion,
        'veris_capture_version': verisCaptureVersion,
        'veris_native_sdk_version': verisNativeSdkVersion(device.platform),
        'veris_environment': environment,
        'camera_authorization': cameraAuthorization.name,
        'interface_orientation': device.interfaceOrientation,
        'sdk_init': run?.sdkInit,
        'sdk_result': run?.sdkResult,
        'sdk_error_code': run?.sdkErrorCode,
        'sdk_session_timed_out': sdkSessionTimedOut,
        'capture_seconds': _seconds(run?.captureDuration),
        'total_seconds': _seconds(totalDuration),
        'app_watchdog_fired': appWatchdogFired,
        'session_settings': run?.sessionSettings,
        'outcome': outcome,
        'guidance': guidance,
        'backend_verdict': backendVerdict,
        'backend_reason': backendReason,
        'consecutive_timeouts': consecutiveTimeouts,
      };

  /// Plain `key: value` lines, for the clipboard / a support email.
  String toSupportText() => [
        'Snipfair face check diagnostics (no photos or face data)',
        for (final MapEntry(:key, :value) in toJson().entries)
          '$key: ${value ?? '-'}',
      ].join('\n');

  static String? _seconds(Duration? d) =>
      d == null ? null : (d.inMilliseconds / 1000).toStringAsFixed(1);
}
