import 'package:flutter/foundation.dart';

/// Debug-only realtime diagnostics, prefixed `[realtime]` so they can be
/// filtered in the `flutter run` console. Nothing is logged in profile or
/// release builds.
///
/// Callers log metadata only: connection states, error *types* and codes,
/// HTTP status codes, channel names (`private-user.{id}`), and an event's
/// name / type / event / ids. Never the app key, the channel-auth
/// signature, access or Firebase tokens, or payload text.
void realtimeLog(String message) {
  if (!kDebugMode) return;
  (debugRealtimeLogSink ?? debugPrint)('[realtime] $message');
}

/// Captures [realtimeLog] output in tests.
@visibleForTesting
void Function(String message)? debugRealtimeLogSink;

/// [text] with every occurrence of [secret] masked: error messages from the
/// WebSocket layer or Pusher can contain the connection URL, whose path
/// carries the app key. Also bounded in length.
String redactRealtime(String text, String? secret, {int maxLength = 200}) {
  var safe = text;
  if (secret != null && secret.isNotEmpty) {
    safe = safe.replaceAll(secret, '<app-key>');
  }
  return safe.length > maxLength ? '${safe.substring(0, maxLength)}…' : safe;
}
