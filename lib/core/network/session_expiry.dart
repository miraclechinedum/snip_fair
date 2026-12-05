import 'dart:async';

import 'package:dio/dio.dart';

/// `RequestOptions.extra` flag: a 401 on this request must not trigger the
/// "Session expired" handling (e.g. `POST /user/logout` sent with the
/// departing, possibly already dead, token).
const kSkipSessionExpiry = 'skipSessionExpiry';

/// Reacts to a 401 at most once per expired session.
///
/// Parallel requests failing together, retries and the server logout all
/// see the same 401; only the first request that carried a given bearer
/// token reports it. A new sign-in brings a new token, so its expiry is
/// reported again. Requests sent without an `Authorization` header (guest,
/// sign-in, public endpoints) never count: they had no session to expire.
class SessionExpiryHandler {
  SessionExpiryHandler({
    required this.isOnLanding,
    required this.showNotice,
    required this.signOut,
    required this.leaveToLanding,
  });

  /// Whether the user is already on the signed-out Landing screen.
  final bool Function() isOnLanding;

  /// Shows "Session expired" (a toast).
  final void Function(String message) showNotice;

  /// Starts the full sign-out (returns false when nobody can run it, e.g.
  /// the signed-in shell is not mounted or the session is not signed in).
  final bool Function() signOut;

  /// Navigates to Landing (fallback when [signOut] could not run).
  final FutureOr<void> Function() leaveToLanding;

  static const message = 'Session expired. Please log in again.';

  String? _lastExpiredToken;

  /// The bearer token [request] carried, or null.
  static String? bearerTokenOf(RequestOptions request) {
    final header = request.headers.entries
        .where((e) => e.key.toLowerCase() == 'authorization')
        .map((e) => e.value)
        .firstOrNull;
    if (header is! String) return null;
    final value = header.trim();
    if (!value.toLowerCase().startsWith('bearer ')) return null;
    final token = value.substring(7).trim();
    return token.isEmpty ? null : token;
  }

  /// Handles the 401 of [request]. Returns whether it reacted (notice and
  /// sign-out / navigation); false for repeats and unauthenticated calls.
  Future<bool> onUnauthorized(RequestOptions request) async {
    if (request.extra[kSkipSessionExpiry] == true) return false;
    final token = bearerTokenOf(request);
    if (token == null) return false;
    if (token == _lastExpiredToken) return false;
    _lastExpiredToken = token;

    if (isOnLanding()) return false;
    showNotice(message);
    // The full sign-out (AppCubit.onLogout: every app-wide cubit is reset,
    // the FCM token and realtime channel are released) when the signed-in
    // shell is there to run it; else just leave.
    if (!signOut()) await leaveToLanding();
    return true;
  }
}
