import 'dart:async';

import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/features/appointments/update_create_appointment/data/booking_attempt.dart';
import 'package:snip_fair/features/appointments/update_create_appointment/data/booking_attempt_store.dart';

/// What [BookingAttemptReconciler.reconcile] found.
class BookingReconcileSummary {
  const BookingReconcileSummary({this.unresolved = 0, this.booked = 0});

  /// The customer's unresolved attempts when the check started.
  final int unresolved;

  /// Of those, the ones the server confirmed booked (now resolved).
  final int booked;
}

/// At start-up and after sign-in: asks the server
/// (`GET /customer/appointment/book/attempts/{key}`) what became of the
/// signed-in customer's unresolved booking attempts (lost answer, app
/// killed, signed out mid-request). Never sends a booking.
///
/// - `booked` (wallet, or a paid card booking): the attempt is resolved;
///   the caller refreshes the appointments, where the booking shows.
/// - `booked` but an unpaid card booking: kept, so booking the same details
///   again reconciles to it and resumes its checkout (same key, replayed)
///   instead of making a second booking.
/// - `none`, `in_progress`, or no answer: kept. `none` is not resolved here
///   because a request from before a sign-out may still be in flight; the
///   next try of the same details reconciles again and reuses the key.
/// - `stillCurrent` false (the customer signed out meanwhile): stops
///   without resolving anything.
class BookingAttemptReconciler {
  BookingAttemptReconciler(this._repository, {BookingAttemptStore? store})
      : _store = store ?? BookingAttemptStore.shared;

  final AppointmentRepository _repository;
  final BookingAttemptStore _store;

  /// Running checks per customer: a launch and a resume never overlap.
  final Map<String, Future<BookingReconcileSummary>> _running = {};

  Future<BookingReconcileSummary> reconcile(
    String ownerId, {
    bool Function()? stillCurrent,
  }) =>
      _running[ownerId] ??= _reconcile(ownerId, stillCurrent ?? () => true)
          // Block body on purpose: `() => _running.remove(ownerId)` would
          // return the map's Future — this very future — and whenComplete
          // waits for a returned Future, so it would wait on itself forever.
          .whenComplete(() {
        _running.remove(ownerId);
      });

  Future<BookingReconcileSummary> _reconcile(
    String ownerId,
    bool Function() stillCurrent,
  ) async {
    final attempts = await _store.unresolvedOf(ownerId);
    var booked = 0;
    for (final attempt in attempts) {
      if (!stillCurrent()) break;
      final status = await _repository.bookingAttemptStatus(
        attempt.idempotencyKey,
      );
      if (!stillCurrent()) break;
      final done = status.when(
        success: (s) =>
            s.state == BookingAttemptState.booked &&
            !(s.paymentMethod == 'card' && s.paymentPending),
        failure: (_) => false,
      );
      if (done) {
        booked++;
        await _store.resolve(ownerId, attempt.idempotencyKey);
      }
    }
    return BookingReconcileSummary(
      unresolved: attempts.length,
      booked: booked,
    );
  }
}
