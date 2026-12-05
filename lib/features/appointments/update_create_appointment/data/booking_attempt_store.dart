import 'dart:async';
import 'dart:convert';
import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:snip_fair/core/utils/preferences/access_token_store.dart';
import 'package:snip_fair/features/appointments/update_create_appointment/data/booking_attempt.dart';

/// A booking sent with an `Idempotency-Key` whose outcome the app has not
/// seen (no answer, timeout, 5xx, 408/429, in progress, or the customer
/// signed out while it was in flight). Kept on the device so the next try
/// of the same booking — after an app restart, or after signing out and in
/// again — reconciles it with the server
/// (`GET /customer/appointment/book/attempts/{key}`) and reuses the same key
/// instead of making (and charging) another booking.
///
/// Holds no token, card data or personal detail in clear: the booking's
/// details are kept only as a [fingerprint] (a digest of the customer id,
/// portfolio, date, time, payment method, address and note), next to the
/// portfolio id (to know which booking screen it concerns) and when it was
/// first sent.
@immutable
class StoredBookingAttempt {
  const StoredBookingAttempt({
    required this.idempotencyKey,
    required this.portfolioId,
    required this.fingerprint,
    required this.createdAt,
    this.legacyFingerprint = false,
  });

  final String idempotencyKey;
  final String portfolioId;
  final String fingerprint;
  final DateTime createdAt;

  /// Saved by an app version whose fingerprint did not include the customer
  /// id (store v1): matched with `BookingAttemptStore.legacyFingerprintOf`.
  final bool legacyFingerprint;

  Map<String, dynamic> toJson() => {
        'key': idempotencyKey,
        'portfolio_id': portfolioId,
        'fingerprint': fingerprint,
        'created_at': createdAt.toUtc().toIso8601String(),
        if (legacyFingerprint) 'fpv': 1,
      };

  static final _keyFormat = RegExp(r'^[A-Za-z0-9_-]{8,100}$');

  /// Null for anything malformed.
  static StoredBookingAttempt? tryParse(Object? json, {bool legacy = false}) {
    if (json is! Map) return null;
    final key = json['key'];
    final portfolioId = json['portfolio_id'];
    final fingerprint = json['fingerprint'];
    final createdAt = json['created_at'] is String
        ? DateTime.tryParse(json['created_at'] as String)
        : null;
    if (key is! String ||
        !_keyFormat.hasMatch(key) ||
        portfolioId is! String ||
        fingerprint is! String ||
        createdAt == null) {
      return null;
    }
    return StoredBookingAttempt(
      idempotencyKey: key,
      portfolioId: portfolioId,
      fingerprint: fingerprint,
      createdAt: createdAt,
      legacyFingerprint: legacy || json['fpv'] == 1,
    );
  }
}

/// Every signed-in customer's unresolved [StoredBookingAttempt]s on this
/// device, in secure storage (Keychain / Android Keystore, like the access
/// token), with an in-memory copy.
///
/// - One entry `snipfair.booking_attempts`, shaped
///   `{"v":2,"users":{"<id>":[...]}}`. Attempts are kept PER CUSTOMER and survive sign-out and
///   account switches: a booking whose answer was lost must still be
///   reconciled when the same customer signs in again (forgetting it would
///   let a retry book twice). Every read is for one customer id — the
///   signed-in one — so another account's attempts are never returned,
///   used or resolved by this one; they only expire.
/// - An attempt is removed once its outcome is definitive ([resolve]), and
///   any customer's when older than [maxAge] (pruned on every operation).
/// - Never throws. When secure storage cannot be read, the store works in
///   memory for the rest of the app session (and never overwrites what it
///   could not read); a failed write keeps the in-memory copy. Failures are
///   logged in debug builds only.
/// - Operations run one at a time, so a resolve is never overtaken by an
///   earlier remember.
class BookingAttemptStore {
  BookingAttemptStore({SecureValueStore? secure, DateTime Function()? clock})
      : _secure = secure ?? const FlutterSecureValueStore(),
        _clock = clock ?? DateTime.now;

  /// The app's store (the booking screen and start-up share it).
  static BookingAttemptStore shared = BookingAttemptStore();

  static const secureKey = 'snipfair.booking_attempts';
  static const _version = 2;
  static const _legacyVersion = 1;

  /// How long an unresolved attempt's key is reused for the same booking.
  ///
  /// The outcome of a lost request is normally learnt within minutes (the
  /// customer reopens the app and retries, or sees the booking in their
  /// list). Past this window a customer deliberately making the same
  /// booking again (e.g. a day later) gets a new key and a new booking.
  /// 24 h covers an overnight restart or sign-out while keeping that risk
  /// small; the server stays authoritative either way.
  static const maxAge = Duration(hours: 24);

  /// Unresolved attempts kept per customer (oldest dropped first).
  static const maxAttempts = 10;

  /// Customers kept on one device (the one with the oldest attempts is
  /// dropped first).
  static const maxUsers = 5;

  static const _ioTimeout = Duration(seconds: 3);

  final SecureValueStore _secure;
  final DateTime Function() _clock;

  Map<String, List<StoredBookingAttempt>> _byUser = {};

  /// Whether the stored entry was read (or found unreadable) once.
  bool _loaded = false;

  /// False once secure storage could not be read: memory only from then on.
  bool _persistent = true;

  Future<void> _tail = Future.value();

  /// The digest the attempt's booking is matched by: [ownerId] and the
  /// fields the backend fingerprints (`BookingIdempotency::fingerprint`),
  /// with a missing address or note equal to an empty one, as there.
  ///
  /// The customer id is part of it, so the same booking made by two
  /// accounts on one device gives two unrelated digests: entries cannot be
  /// matched or correlated across accounts, and an attempt can never be
  /// found under another customer's id. FNV-1a 64 — not a security
  /// boundary (the entry lives in the Keychain/Keystore; the server scopes
  /// keys per customer): a collision would only send a key the server
  /// answers with 409 `IDEMPOTENCY_KEY_REUSED`, after which a new key is
  /// made.
  static String fingerprintOf(String ownerId, BookingRequest request) =>
      _fnv1a(
        jsonEncode(['snipfair.booking.v2', ownerId, ..._fields(request)]),
      );

  /// The v1 digest (no customer id), for attempts saved before the update.
  @visibleForTesting
  static String legacyFingerprintOf(BookingRequest request) =>
      _fnv1a(jsonEncode(_fields(request)));

  static List<String> _fields(BookingRequest request) => [
        request.portfolioId,
        request.date,
        request.time,
        request.paymentMethod,
        request.address ?? '',
        request.note ?? '',
      ];

  static String _fnv1a(String canonical) {
    // 64-bit arithmetic (native platforms only; the app has no web build).
    // ignore: avoid_js_rounded_ints
    var hash = 0xcbf29ce484222325;
    for (final byte in utf8.encode(canonical)) {
      hash ^= byte;
      hash *= 0x100000001b3;
    }
    return hash.toUnsigned(64).toRadixString(16).padLeft(16, '0');
  }

  static bool _matches(
    StoredBookingAttempt attempt,
    String ownerId,
    BookingRequest request,
  ) =>
      attempt.fingerprint ==
      (attempt.legacyFingerprint
          ? legacyFingerprintOf(request)
          : fingerprintOf(ownerId, request));

  /// [ownerId]'s unresolved attempt for exactly [request], if any (not
  /// older than [maxAge]).
  Future<StoredBookingAttempt?> attemptFor(
    String ownerId,
    BookingRequest request,
  ) =>
      _serial(null, () async {
        final attempts = await _attemptsOf(ownerId);
        for (final attempt in attempts.reversed) {
          if (_matches(attempt, ownerId, request)) return attempt;
        }
        return null;
      });

  /// The key of [ownerId]'s unresolved attempt for exactly [request].
  Future<String?> keyFor(String ownerId, BookingRequest request) async =>
      (await attemptFor(ownerId, request))?.idempotencyKey;

  /// [ownerId]'s unresolved attempts (oldest first).
  Future<List<StoredBookingAttempt>> unresolvedOf(String ownerId) =>
      _serial(
        const [],
        () async => List.unmodifiable(await _attemptsOf(ownerId)),
      );

  /// Records [attempt] as unresolved for [ownerId], before it is sent.
  /// Kept when already recorded (its first send's time stays).
  Future<void> remember(String ownerId, BookingAttempt attempt) =>
      _serial(null, () async {
        final attempts = await _attemptsOf(ownerId);
        if (attempts.any((a) => a.idempotencyKey == attempt.idempotencyKey)) {
          return;
        }
        final updated = [
          ...attempts,
          StoredBookingAttempt(
            idempotencyKey: attempt.idempotencyKey,
            portfolioId: attempt.request.portfolioId,
            fingerprint: fingerprintOf(ownerId, attempt.request),
            createdAt: _clock(),
          ),
        ];
        while (updated.length > maxAttempts) {
          updated.removeAt(0);
        }
        _byUser[ownerId] = updated;
        _capUsers(keep: ownerId);
        await _write();
      });

  /// Forgets [ownerId]'s [idempotencyKey]: its outcome is known (a booking
  /// or a replay of it, a refusal that recorded nothing, or the server's
  /// reconciliation).
  Future<void> resolve(String ownerId, String idempotencyKey) =>
      _serial(null, () async {
        final attempts = await _attemptsOf(ownerId);
        final updated =
            attempts.where((a) => a.idempotencyKey != idempotencyKey).toList();
        if (updated.length == attempts.length) return;
        if (updated.isEmpty) {
          _byUser.remove(ownerId);
        } else {
          _byUser[ownerId] = updated;
        }
        await _write();
      });

  /// Whether [ownerId] has an unresolved attempt (for [portfolioId] when
  /// given).
  Future<bool> hasUnresolved(String ownerId, {String? portfolioId}) =>
      _serial(false, () async {
        final attempts = await _attemptsOf(ownerId);
        return attempts.any(
          (a) => portfolioId == null || a.portfolioId == portfolioId,
        );
      });

  /// Forgets every customer's attempts. NOT called on sign-out (see the
  /// class doc); kept for a full device reset.
  Future<void> clear() => _serial(null, () async {
        _loaded = true;
        _byUser = {};
        if (!_persistent) return;
        try {
          await _secure.delete(secureKey).timeout(_ioTimeout);
        } catch (e) {
          _debugLog('clear failed: ${e.runtimeType}');
        }
      });

  /// [ownerId]'s current attempts in memory (tests).
  @visibleForTesting
  List<StoredBookingAttempt> attemptsInMemoryOf(String ownerId) =>
      List.unmodifiable(_byUser[ownerId] ?? const <StoredBookingAttempt>[]);

  /// The customer ids with attempts in memory (tests).
  @visibleForTesting
  Set<String> get ownersInMemory => Set.unmodifiable(_byUser.keys);

  /// [ownerId]'s unexpired attempts; loads them on first use and drops
  /// every customer's expired ones. Never returns another customer's.
  Future<List<StoredBookingAttempt>> _attemptsOf(String ownerId) async {
    if (!_loaded) {
      _loaded = true;
      await _read();
    }
    final now = _clock();
    var changed = false;
    for (final owner in _byUser.keys.toList()) {
      final attempts = _byUser[owner]!;
      final fresh = attempts
          .where(
            (a) =>
                now.difference(a.createdAt) < maxAge &&
                !a.createdAt.isAfter(now.add(const Duration(minutes: 5))),
          )
          .toList();
      if (fresh.length == attempts.length) continue;
      changed = true;
      if (fresh.isEmpty) {
        _byUser.remove(owner);
      } else {
        _byUser[owner] = fresh;
      }
    }
    if (changed) await _write();
    return _byUser[ownerId] ?? const [];
  }

  /// Keeps at most [maxUsers] customers: drops those whose newest attempt
  /// is the oldest (never [keep]).
  void _capUsers({required String keep}) {
    while (_byUser.length > maxUsers) {
      String? oldest;
      DateTime? oldestAt;
      _byUser.forEach((owner, attempts) {
        if (owner == keep || attempts.isEmpty) return;
        final newest = attempts
            .map((a) => a.createdAt)
            .reduce((a, b) => a.isAfter(b) ? a : b);
        if (oldestAt == null || newest.isBefore(oldestAt!)) {
          oldest = owner;
          oldestAt = newest;
        }
      });
      if (oldest == null) return;
      _byUser.remove(oldest);
    }
  }

  Future<void> _read() async {
    String? raw;
    try {
      raw = await _secure.read(secureKey).timeout(_ioTimeout);
    } catch (e) {
      _persistent = false;
      _debugLog('read failed, keeping attempts in memory: ${e.runtimeType}');
      return;
    }
    if (raw == null || raw.isEmpty) return;
    try {
      final json = jsonDecode(raw);
      if (json is! Map) return;
      if (json['v'] == _legacyVersion) {
        // v1: one customer's attempts, fingerprints without the id.
        final owner = json['owner_id'];
        final list = json['attempts'];
        if (owner is! String || list is! List) return;
        _put(owner, list, legacy: true);
        return;
      }
      final users = json['users'];
      if (json['v'] != _version || users is! Map) return;
      users.forEach((owner, list) {
        if (owner is String && list is List) _put(owner, list);
      });
    } catch (e) {
      // Unreadable: nothing usable; it is overwritten on the next write.
      _debugLog('discarding unreadable attempts: ${e.runtimeType}');
    }
  }

  void _put(String owner, List<dynamic> list, {bool legacy = false}) {
    final attempts = list
        .map((a) => StoredBookingAttempt.tryParse(a, legacy: legacy))
        .whereType<StoredBookingAttempt>()
        .toList();
    if (attempts.isNotEmpty) _byUser[owner] = attempts;
  }

  Future<void> _write() async {
    if (!_persistent) return;
    try {
      if (_byUser.isEmpty) {
        await _secure.delete(secureKey).timeout(_ioTimeout);
      } else {
        await _secure
            .write(
              secureKey,
              jsonEncode({
                'v': _version,
                'users': {
                  for (final entry in _byUser.entries)
                    entry.key: [for (final a in entry.value) a.toJson()],
                },
              }),
            )
            .timeout(_ioTimeout);
      }
    } catch (e) {
      _debugLog('write failed, kept in memory: ${e.runtimeType}');
    }
  }

  /// Runs [op] after every earlier operation; [fallback] if it throws.
  Future<T> _serial<T>(T fallback, Future<T> Function() op) {
    final result = _tail.then((_) => op()).catchError((Object e) {
      _debugLog('operation failed: ${e.runtimeType}');
      return fallback;
    });
    _tail = result.then((_) {});
    return result;
  }

  static void _debugLog(String message) {
    if (kDebugMode) log('BookingAttemptStore: $message');
  }
}
