import 'package:equatable/equatable.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/customer_appointment.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/utils/idempotency_key.dart';

/// The details of one `POST /customer/appointment/book` (wallet or card), as
/// sent. The backend fingerprints the same fields: same key + same details
/// replays the original answer; same key + different details is a 409
/// `IDEMPOTENCY_KEY_REUSED`.
class BookingRequest extends Equatable {
  const BookingRequest({
    required this.portfolioId,
    required this.date,
    required this.time,
    required this.paymentMethod,
    this.address,
    this.note,
  });

  final String portfolioId;
  final String date;
  final String time;
  final String paymentMethod;
  final String? address;
  final String? note;

  @override
  List<Object?> get props =>
      [portfolioId, date, time, paymentMethod, address, note];
}

/// One booking the customer confirmed, bound to the `Idempotency-Key` that
/// identifies it (same pattern as `WithdrawalAttempt`).
///
/// The key is made when the customer taps Book, reused for every resend of
/// the same details (timeout, lost connection, 5xx, tapping Retry), and
/// dropped once the server gave a definitive answer (success, or a refusal
/// that recorded nothing) or when any detail changes — so a new booking
/// never replays an old one, and a resend never books twice.
class BookingAttempt {
  const BookingAttempt({required this.idempotencyKey, required this.request});

  final String idempotencyKey;
  final BookingRequest request;

  /// 409: the key was already used for different details. A new key is
  /// made; the customer retries.
  static const keyReusedCode = 'IDEMPOTENCY_KEY_REUSED';

  /// 409: the first request with this key (a card checkout) is still being
  /// created. Resent with the SAME key after a short wait.
  static const inProgressCode = 'IDEMPOTENCY_REQUEST_IN_PROGRESS';

  /// 422: the key's format was refused (a client bug). Resent once with a
  /// new key; nothing was recorded.
  static const keyInvalidCode = 'IDEMPOTENCY_KEY_INVALID';

  /// The upper-cased backend code of [error], if any.
  static String? codeOf(Object? error) => error is RemoteException
      ? error.code?.trim().toUpperCase()
      : null;

  /// The key for [request]: the current attempt's when the details are the
  /// same, else a new attempt's (made with [newKey]).
  static BookingAttempt forRequest(
    BookingAttempt? current,
    BookingRequest request, {
    IdempotencyKeyGenerator newKey = generateUuidV4,
  }) {
    if (current != null && current.request == request) return current;
    return BookingAttempt(idempotencyKey: newKey(), request: request);
  }

  /// Whether a failed send may be resent with the same key: the outcome is
  /// unknown (no answer, timeout, 5xx) or the server asked to slow down
  /// (408/429). Any other answer is definitive, and a 409
  /// `IDEMPOTENCY_KEY_REUSED` means the key must never be sent again.
  static bool keepKeyAfter(RemoteException error) {
    switch (error.kind) {
      case RemoteExceptionKind.noInternet:
      case RemoteExceptionKind.network:
      case RemoteExceptionKind.timeout:
      case RemoteExceptionKind.cancellation:
      case RemoteExceptionKind.unexpected:
        return true;
      case RemoteExceptionKind.http:
      case RemoteExceptionKind.server:
        final status = error.statusCode;
        if (status == null) return true;
        final code = codeOf(error);
        if (code == inProgressCode) return true;
        if (code == keyReusedCode || code == keyInvalidCode) return false;
        return status >= 500 || status == 408 || status == 429;
    }
  }
}

/// What the server knows of one booking attempt
/// (`GET /customer/appointment/book/attempts/{key}`), the source of truth
/// when the app never saw a booking request's answer.
enum BookingAttemptState {
  /// No live booking holds the key (never received, refused, or released
  /// after a cancel/decline/expiry): the same key may be sent — it books.
  none,

  /// The card checkout for the key is still being created: the same key is
  /// sent again later, never a new one.
  inProgress,

  /// The key made [BookingAttemptStatus.appointment].
  booked,
}

class BookingAttemptStatus {
  const BookingAttemptStatus({
    required this.state,
    this.appointment,
    this.paymentMethod,
    this.paymentPending = false,
  });

  /// Throws [FormatException] for an unknown state or a booked answer
  /// without an appointment id (handled as a failed reconciliation: nothing
  /// is sent).
  factory BookingAttemptStatus.fromJson(Map<String, dynamic> json) {
    switch (json['state']) {
      case 'none':
        return const BookingAttemptStatus(state: BookingAttemptState.none);
      case 'in_progress':
        return const BookingAttemptStatus(
          state: BookingAttemptState.inProgress,
        );
      case 'booked':
        final appointment = json['appointment'];
        final parsed = appointment is Map<String, dynamic>
            ? CustomerAppointment.fromJson(appointment)
            : null;
        if (parsed?.id == null) {
          throw const FormatException('booked attempt without appointment');
        }
        return BookingAttemptStatus(
          state: BookingAttemptState.booked,
          appointment: parsed,
          paymentMethod: json['payment_method'] as String?,
          paymentPending: json['payment_pending'] == true,
        );
      default:
        throw const FormatException('unknown booking attempt state');
    }
  }

  final BookingAttemptState state;
  final CustomerAppointment? appointment;
  final String? paymentMethod;

  /// A card booking still awaiting its payment: its checkout is resumed by
  /// resending the SAME key (the server replays the stored checkout).
  final bool paymentPending;

  /// Whether a failed reconciliation means the endpoint does not exist
  /// (an older backend: 404/405). The same key may then be sent — the
  /// server's idempotency still replays — but never a new one.
  static bool endpointMissing(RemoteException error) {
    final status = error.statusCode;
    return (status == 404 || status == 405) &&
        BookingAttempt.codeOf(error) == null;
  }
}
