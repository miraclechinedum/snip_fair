import 'dart:async';

import 'package:injectable/injectable.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';

/// The live session as seen by the one real [AppCubit] (the instance
/// provided in `App`).
///
/// Every cubit is registered as a factory, so `getIt<AppCubit>()` builds a
/// brand-new cubit whose status is always `unknown`. Code outside the widget
/// tree (interceptors, services, other cubits) reads this holder instead;
/// the real [AppCubit] updates it on every state change.
@LazySingleton()
class SessionStatusHolder {
  AuthStatus _status = AuthStatus.unknown;
  String? _role;
  String? _userId;
  String? _currencyCode;
  int _epoch = 0;
  final _changes = StreamController<SessionStatusHolder>.broadcast(sync: true);

  /// Emits when the session starts, ends or switches user (not on a
  /// re-validation of the same session).
  Stream<SessionStatusHolder> get changes => _changes.stream;

  final _expired = StreamController<void>.broadcast(sync: true);
  bool _expiryReported = false;

  /// Emits once when the server rejects the session (401). The screen that
  /// owns the live AppCubit answers with the full sign-out.
  Stream<void> get expired => _expired.stream;

  /// Reports a rejected session; true when it was reported (the first time
  /// for this session), false when already reported or not signed in.
  bool markExpired() {
    if (!isAuthenticated || _expiryReported || !_expired.hasListener) {
      return false;
    }
    _expiryReported = true;
    _expired.add(null);
    return true;
  }

  AuthStatus get status => _status;
  String? get role => _role;
  String? get userId => _userId;

  /// Changes whenever a session starts, ends or switches user (not on a
  /// re-validation): a request started under one epoch whose answer
  /// arrives under another belongs to a session that is gone.
  int get sessionEpoch => _epoch;

  /// `platform_settings.currency_code`, when known.
  String? get currencyCode => _currencyCode;

  bool get isAuthenticated => _status == AuthStatus.authenticated;
  bool get isStylist => isAuthenticated && _role == 'stylist';
  bool get isCustomer => isAuthenticated && _role == 'customer';

  /// Applies an [AppCubit] state.
  ///
  /// [AppCubit] briefly emits `unknown` (keeping the same user) while it
  /// re-validates an existing session (`onUpdateUser`, resume). That is not a
  /// sign-out, so an authenticated session stays authenticated through it;
  /// only `unAuthenticated` / `guest` (or a different user) end it.
  void update({
    required AuthStatus status,
    String? role,
    String? userId,
    String? currencyCode,
  }) {
    final revalidating = status == AuthStatus.unknown &&
        _status == AuthStatus.authenticated &&
        userId != null &&
        userId == _userId;
    if (!revalidating) {
      final changed = _status != status || _userId != userId || _role != role;
      if (changed) {
        _expiryReported = false;
        _epoch++;
      }
      _status = status;
      _role = role;
      _userId = userId;
      if (changed && !_changes.isClosed) _changes.add(this);
    }
    if (currencyCode != null && currencyCode.trim().isNotEmpty) {
      _currencyCode = currencyCode;
    }
  }

  void reset() {
    final changed = _status != AuthStatus.unknown || _userId != null;
    if (changed) _epoch++;
    _status = AuthStatus.unknown;
    _role = null;
    _userId = null;
    if (changed && !_changes.isClosed) _changes.add(this);
  }
}

/// The registered holder, or null (unit tests without DI).
SessionStatusHolder? get registeredSessionStatus =>
    getIt.isRegistered<SessionStatusHolder>()
        ? getIt<SessionStatusHolder>()
        : null;
