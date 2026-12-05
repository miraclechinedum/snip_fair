import 'dart:async';
import 'dart:ui' show Rect;

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/features/safety/data/safety_copy.dart';
import 'package:snip_fair/features/safety/data/safety_failure.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';
import 'package:snip_fair/features/safety/data/safety_repository.dart';
import 'package:snip_fair/features/safety/services/safety_platform.dart';

final _shareToken = RegExp(r'^[A-Za-z0-9_-]{43}$');

/// Whether [url] is a share link worth handing to the share sheet:
/// `{base}/s/{43-character token}` over HTTPS (plain HTTP only in debug
/// builds, for a local backend).
bool isUsableShareUrl(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return false;
  final secure =
      uri.scheme == 'https' || (!kReleaseMode && uri.scheme == 'http');
  if (!secure) return false;
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  return segments.length >= 2 &&
      segments[segments.length - 2] == 's' &&
      _shareToken.hasMatch(segments.last);
}

/// Links created in this app session, so tapping Share again re-sends the
/// same link instead of minting a new one each time. In memory only — the
/// URL carries the token, so it is never persisted or logged — and keyed by
/// the signed-in user, so another account on this device never reuses it.
abstract final class ShareLinkMemory {
  static final Map<String, CreatedAppointmentShare> _links = {};

  static String? _key(String appointmentId, String? userId) =>
      userId == null || userId.isEmpty ? null : '$userId|$appointmentId';

  static CreatedAppointmentShare? get(String appointmentId, String? userId) {
    final key = _key(appointmentId, userId);
    return key == null ? null : _links[key];
  }

  static void put(
    String appointmentId,
    String? userId,
    CreatedAppointmentShare share,
  ) {
    final key = _key(appointmentId, userId);
    if (key != null) _links[key] = share;
  }

  static void forget(String appointmentId, String? userId) {
    final key = _key(appointmentId, userId);
    if (key != null) _links.remove(key);
  }

  @visibleForTesting
  static void clear() => _links.clear();
}

class AppointmentShareState extends Equatable {
  const AppointmentShareState({
    this.sharing = false,
    this.stopping = false,
    this.activeLinks,
  });

  /// A link is being created or checked, or the share sheet is open.
  final bool sharing;
  final bool stopping;

  /// Live links this user created for the appointment; null until known.
  final int? activeLinks;

  bool get hasActiveLinks => (activeLinks ?? 0) > 0;

  AppointmentShareState copyWith({
    bool? sharing,
    bool? stopping,
    int? activeLinks,
  }) =>
      AppointmentShareState(
        sharing: sharing ?? this.sharing,
        stopping: stopping ?? this.stopping,
        activeLinks: activeLinks ?? this.activeLinks,
      );

  @override
  List<Object?> get props => [sharing, stopping, activeLinks];
}

/// Why sharing did not happen.
enum ShareFailure {
  /// Not shareable in its current state (not approved yet, or replaced).
  notEligible,

  /// Completed, or its time has passed.
  ended,
  canceled,
  limitReached,

  /// Not a participant (or the session is no longer valid).
  unauthorized,
  rateLimited,

  /// No connection: retryable.
  network,

  /// Unexpected server answer: retryable.
  server,

  /// The server answered without a usable link.
  invalidLink,

  /// The native share sheet could not be opened.
  shareSheet,
}

/// The backend's share refusal codes.
abstract final class ShareRefusalCodes {
  static const notEligible = 'SHARE_NOT_AVAILABLE';
  static const ended = 'SHARE_APPOINTMENT_ENDED';
  static const canceled = 'SHARE_APPOINTMENT_CANCELED';
  static const limitReached = 'SHARE_LIMIT_REACHED';
  static const notFound = 'APPOINTMENT_NOT_FOUND';
}

/// What to tell the user when creating a link failed with [error]. The
/// server's message is used for the expected refusals it words itself
/// (ended, cancelled, not eligible); everything else uses fixed copy, so a
/// stack trace, id or token in an unexpected body is never shown.
(ShareFailure, String) describeShareFailure(Object? error) {
  final remote = error is RemoteException ? error : null;
  final code = remote?.code?.trim().toUpperCase();
  final status = remote?.statusCode;

  String serverOr(String fallback) {
    final message = remote?.errorResponse?.message.trim() ?? '';
    final usable = remote?.kind == RemoteExceptionKind.server &&
        status != null &&
        status >= 400 &&
        status < 500 &&
        message.isNotEmpty &&
        message.length <= 200;
    return usable ? message : fallback;
  }

  switch (code) {
    case ShareRefusalCodes.ended:
      return (ShareFailure.ended, serverOr(SafetyCopy.shareEnded));
    case ShareRefusalCodes.canceled:
      return (ShareFailure.canceled, serverOr(SafetyCopy.shareCanceled));
    case ShareRefusalCodes.notEligible:
      return (ShareFailure.notEligible, serverOr(SafetyCopy.shareNotAvailable));
    case ShareRefusalCodes.limitReached:
      return (ShareFailure.limitReached, SafetyCopy.shareLimitReached);
    case ShareRefusalCodes.notFound:
      return (ShareFailure.unauthorized, SafetyCopy.shareUnauthorized);
  }
  return switch (classifySafetyFailure(error)) {
    SafetyFailureKind.offline => (ShareFailure.network, SafetyCopy.shareOffline),
    SafetyFailureKind.rateLimited => (
        ShareFailure.rateLimited,
        SafetyCopy.shareRateLimited,
      ),
    SafetyFailureKind.notFound ||
    SafetyFailureKind.forbidden =>
      (ShareFailure.unauthorized, SafetyCopy.shareUnauthorized),
    _ when status == 401 => (
        ShareFailure.unauthorized,
        SafetyCopy.shareUnauthorized,
      ),
    _ => (ShareFailure.server, SafetyCopy.shareFailed),
  };
}

final _log = Logger(printer: SimplePrinter());

class ShareActionResult {
  const ShareActionResult({required this.ok, this.message, this.failure});

  final bool ok;

  /// Shown to the user when set. Null for success, a dismissed share sheet
  /// and an ignored repeated tap.
  final String? message;
  final ShareFailure? failure;
}

/// Share appointment in one tap: get a valid link (re-using this session's
/// live link, else creating one) and open the native share sheet. Also
/// "Stop sharing": revoke every link the user created for the appointment.
class AppointmentShareCubit extends Cubit<AppointmentShareState> {
  AppointmentShareCubit(
    this._repository,
    this._shareSheet, {
    required this.appointmentId,
    SessionStatusHolder? sessionStatus,
    DateTime Function()? clock,
  })  : _sessionStatus = sessionStatus,
        _clock = clock ?? DateTime.now,
        super(const AppointmentShareState());

  final SafetyRepository _repository;
  final SafetyShareSheet _shareSheet;
  final SessionStatusHolder? _sessionStatus;
  final DateTime Function() _clock;
  final String appointmentId;

  /// A link closer than this to expiry is replaced rather than re-shared.
  static const reuseMargin = Duration(minutes: 10);

  String? get _userId => (_sessionStatus ?? registeredSessionStatus)?.userId;

  /// How many of the user's links still work (for "Stop sharing").
  Future<void> loadActiveLinks() async {
    final result = await _repository.getShares(appointmentId);
    if (isClosed) return;
    result.when(
      success: (shares) => emit(
        state.copyWith(activeLinks: _countActive(shares)),
      ),
      failure: (_) {},
    );
  }

  int _countActive(List<AppointmentShare> shares) {
    final now = _clock();
    return shares.where((s) => s.isActive(now)).length;
  }

  Future<ShareActionResult> share({Rect? origin}) async {
    // A second tap while the first is in progress does nothing.
    if (state.sharing || isClosed) return const ShareActionResult(ok: false);
    emit(state.copyWith(sharing: true));
    try {
      final (link, failure) = await _usableLink();
      if (link == null) {
        return ShareActionResult(
          ok: false,
          message: failure?.$2,
          failure: failure?.$1,
        );
      }
      final outcome = await _shareSheet.shareText(
        SafetyCopy.shareMessage(link.url),
        subject: SafetyCopy.shareSubject,
        origin: origin,
      );
      return outcome == ShareSheetOutcome.failed
          ? const ShareActionResult(
              ok: false,
              message: SafetyCopy.shareSheetUnavailable,
              failure: ShareFailure.shareSheet,
            )
          : const ShareActionResult(ok: true);
    } finally {
      if (!isClosed) emit(state.copyWith(sharing: false));
    }
  }

  /// This session's link when the server still says it works; else a new
  /// one. Never returns an empty or malformed link.
  Future<(CreatedAppointmentShare?, (ShareFailure, String)?)>
      _usableLink() async {
    final userId = _userId;
    final remembered = ShareLinkMemory.get(appointmentId, userId);
    if (remembered != null) {
      if (await _stillLive(remembered)) return (remembered, null);
      ShareLinkMemory.forget(appointmentId, userId);
    }

    final result = await _repository.createShare(appointmentId);
    return result.when(
      success: (share) {
        if (!isUsableShareUrl(share.url)) {
          return (
            null,
            (ShareFailure.invalidLink, SafetyCopy.shareInvalidLink),
          );
        }
        ShareLinkMemory.put(appointmentId, userId, share);
        if (!isClosed) {
          emit(state.copyWith(activeLinks: (state.activeLinks ?? 0) + 1));
        }
        return (share, null);
      },
      failure: (error) {
        final described = describeShareFailure(error);
        if (described.$1 == ShareFailure.server) {
          // Status and code only: never the body, URL or token.
          _log.w(
            'Share link creation failed: status=${error.statusCode} '
            'code=${error.code} kind=${error.kind.name}',
          );
        }
        return (null, described);
      },
    );
  }

  Future<bool> _stillLive(CreatedAppointmentShare share) async {
    final id = share.id;
    final expiresAt = share.expiresAt;
    if (id == null || !isUsableShareUrl(share.url)) return false;
    if (expiresAt != null &&
        expiresAt.isBefore(_clock().add(reuseMargin))) {
      return false;
    }
    // Revoked elsewhere (another device, "Stop sharing", cancellation)?
    final result = await _repository.getShares(appointmentId);
    return result.when(
      success: (shares) {
        if (!isClosed) {
          emit(state.copyWith(activeLinks: _countActive(shares)));
        }
        final now = _clock();
        return shares.any((s) => s.id == id && s.isActive(now));
      },
      failure: (_) => false,
    );
  }

  /// Revokes every link the user created for this appointment.
  Future<ShareActionResult> stopSharing() async {
    if (state.stopping || isClosed) return const ShareActionResult(ok: false);
    emit(state.copyWith(stopping: true));
    final result = await _repository.revokeAllShares(appointmentId);
    if (isClosed) return const ShareActionResult(ok: false);
    return result.when(
      success: (_) {
        ShareLinkMemory.forget(appointmentId, _userId);
        emit(state.copyWith(stopping: false, activeLinks: 0));
        return const ShareActionResult(
          ok: true,
          message: SafetyCopy.sharingStopped,
        );
      },
      failure: (error) {
        emit(state.copyWith(stopping: false));
        return ShareActionResult(
          ok: false,
          message: classifySafetyFailure(error) == SafetyFailureKind.offline
              ? SafetyCopy.shareOffline
              : SafetyCopy.stopSharingFailed,
        );
      },
    );
  }
}
