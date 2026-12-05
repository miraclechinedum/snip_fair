import 'package:snip_fair/core/domain/entities/user/user.dart';
import 'package:snip_fair/core/domain/entities/stylist_account/stylist_account_status.dart';

class LoginResponse {
  LoginResponse({
    this.token,
    this.role,
    this.user,
    this.stylistAccount,
    this.emailVerificationSent,
    this.message,
  });

  LoginResponse.fromJson(Map<String, dynamic> json) {
    token = json['token'] as String?;
    role = json['role'] as String?;
    user = json['user'] != null
        ? User.fromJson(json['user'] as Map<String, dynamic>)
        : null;
    // Stylists only (login and stylist registration). `GET /user` never
    // carries it, so this is the activation status right after sign-in.
    stylistAccount = StylistAccountStatus.tryParse(json['stylist_account']);
    // Registration only: false when the account was created but its
    // verification email could not be sent (then [message] says so).
    final sent = json['email_verification_sent'];
    emailVerificationSent = sent is bool
        ? sent
        : sent == 1 || sent == '1' || sent == 'true'
            ? true
            : sent == 0 || sent == '0' || sent == 'false'
                ? false
                : null;
    final rawMessage = json['message'];
    message = rawMessage is String ? rawMessage : null;
  }
  String? token;
  String? role;
  User? user;
  StylistAccountStatus? stylistAccount;
  bool? emailVerificationSent;
  String? message;

  Map<String, dynamic> toJson() {
    final data = <String, dynamic>{};
    data['token'] = token;
    data['role'] = role;
    if (user != null) {
      data['user'] = user!.toJson();
    }
    return data;
  }
}
