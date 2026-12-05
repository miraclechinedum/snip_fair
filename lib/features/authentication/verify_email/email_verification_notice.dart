import 'package:snip_fair/core/data/models/remote/login_response.dart';
import 'package:snip_fair/core/utils/input/email_input.dart';

/// The account was created but its verification email could not be sent
/// (`email_verification_sent: false` from `POST /register/*`). The verify
/// screen then shows the server's message and points at "Resend code"
/// instead of saying an email was sent. Not a failure: the user is signed
/// in and can resend.
class EmailVerificationNotice {
  EmailVerificationNotice._();

  static final Map<String, String> _pending = {};

  static const fallbackMessage =
      "Your account was created, but we couldn't send the verification "
      'email. Tap "Resend code" to get a new one.';

  /// Records the outcome of a registration [response] for [email].
  static void recordRegistration(String? email, LoginResponse response) {
    final address = email ?? response.user?.email;
    if (address == null || address.trim().isEmpty) return;
    final key = EmailInput.normalize(address);
    if (response.emailVerificationSent == false) {
      final message = response.message?.trim();
      _pending[key] =
          message == null || message.isEmpty ? fallbackMessage : message;
    } else {
      _pending.remove(key);
    }
  }

  /// The message to show for [email], or null when the email was sent.
  static String? forEmail(String email) =>
      _pending[EmailInput.normalize(email)];

  /// A code was resent (or the email verified): the notice no longer
  /// applies.
  static void clear(String email) =>
      _pending.remove(EmailInput.normalize(email));

  static void clearAll() => _pending.clear();
}
