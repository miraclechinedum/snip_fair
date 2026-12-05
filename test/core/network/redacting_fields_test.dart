import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/core/network/redacting_log_interceptor.dart';

void main() {
  test('one-time codes, tokens, contact data and location are redacted', () {
    for (final field in [
      'code',
      'meetup_code',
      'completion_code',
      'confirmation_code',
      'session_code',
      'token',
      'id_token',
      'access_token',
      'fcm_token',
      'email',
      'phone',
      'phone_number',
      'latitude',
      'longitude',
      'lat',
      'lng',
    ]) {
      expect(
        RedactingLogInterceptor.isSensitiveField(field),
        isTrue,
        reason: field,
      );
    }
  });

  test('face verification (Veris) launch values and results are redacted', () {
    for (final field in [
      'token', // the session nonce
      'nonce',
      'init_nonce',
      'sdk_key',
      'license_key',
      'signed_result',
    ]) {
      expect(
        RedactingLogInterceptor.isSensitiveField(field),
        isTrue,
        reason: field,
      );
    }
    // Non-secret parts of the session stay readable.
    for (final field in ['reference', 'provider', 'environment', 'monkey']) {
      expect(
        RedactingLogInterceptor.isSensitiveField(field),
        isFalse,
        reason: field,
      );
    }
  });

  test('ordinary fields stay readable', () {
    for (final field in [
      'id',
      'status',
      'amount',
      'title',
      'codename',
      'type',
    ]) {
      expect(
        RedactingLogInterceptor.isSensitiveField(field),
        isFalse,
        reason: field,
      );
    }
  });
}
