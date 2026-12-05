import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/core/data/datasources/remote/snip_fair_backend_remote_source.dart';
import 'package:snip_fair/core/domain/entities/apointment/appointment.dart';
import 'package:snip_fair/core/domain/entities/appointment_lifecycle/appointment_lifecycle.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/customer_appointment.dart';
import 'package:snip_fair/core/domain/entities/identity_verification/identity_verification.dart';
import 'package:snip_fair/core/domain/entities/seller_details/seller_details.dart';
import 'package:snip_fair/core/domain/entities/stylist_profile/stylist_profile.dart';

import '../../../helpers/appointment_fixtures.dart';

void main() {
  group('old payload (no lifecycle block)', () {
    test('customer view parses as before; lifecycle is null', () {
      final a = CustomerAppointment.fromJson(oldAppointmentPayload());
      expect(a.id, 42);
      expect(a.stylistId, '7', reason: 'int stylist_id is coerced');
      expect(a.lifecycle, isNull);
      expect(a.counterpartyIdentityVerified, isNull);
      expect(a.appointmentCode, 'SF-012345');
      expect(a.completionCode, 'CP-0042AB');
      expect(a.tipAmount, 25.0, reason: 'decimal string tip_amount');
      expect(a.stylist?.country, 'Cape Town, South Africa');
      expect(a.stylist?.identityVerified, isNull);
    });

    test('stylist view parses as before', () {
      final a = StylistAppointment.fromJson(oldAppointmentPayload());
      expect(a.lifecycle, isNull);
      expect(a.customer?.email, 'thandi@example.com');
      expect(a.customer?.identityVerified, isNull);
    });
  });

  group('new v1 payload', () {
    test('keeps the customer codes and reads lifecycle version 1', () {
      final a = CustomerAppointment.fromJson(v1CustomerPayload());
      expect(a.lifecycle?.version, 1);
      expect(a.lifecycle?.isV2, isFalse);
      expect(a.lifecycle?.meetup, isNull);
      expect(a.lifecycle?.availableActions, ['dispute', 'share', 'safety']);
      expect(a.appointmentCode, 'SF-012345');
      expect(a.counterpartyIdentityVerified, isFalse);
      // Trimmed nested users: no email/phone/balance/country.
      expect(a.stylist?.email, isNull);
      expect(a.stylist?.country, isNull);
      expect(a.stylist?.balance, isNull);
      expect(a.stylist?.identityVerified, isTrue, reason: '1 → true');
      expect(a.stylist?.stylistProfile?.isAvailable, isTrue);
    });
  });

  group('new v2 payload', () {
    test('customer view: full lifecycle block, no codes', () {
      final a = CustomerAppointment.fromJson(
        v2CustomerPayload(
          status: 'reschedule_requested',
          meetupState: 'stylist_verified',
          actions: ['confirm_meetup', 'cancel', 'tip'],
          safetyHold: true,
          reschedule: {
            'proposed_date': '2026-11-30',
            'proposed_time': '9:00 AM',
            'requested_at': '2026-11-27T08:00:00Z',
          },
        ),
      );
      final lifecycle = a.lifecycle!;
      expect(lifecycle.version, 2);
      expect(lifecycle.isV2, isTrue);
      expect(lifecycle.meetup?.state, MeetupInfo.stylistVerified);
      expect(lifecycle.meetup?.isStylistVerified, isTrue);
      expect(
        lifecycle.meetup?.codeExpiresAt,
        DateTime.utc(2026, 11, 28, 12, 50),
      );
      expect(lifecycle.safetyHold, isTrue);
      expect(lifecycle.rescheduleRequest?.proposedDate, '2026-11-30');
      expect(lifecycle.rescheduleRequest?.proposedTime, '9:00 AM');
      expect(lifecycle.can(AppointmentAction.confirmMeetup), isTrue);
      expect(lifecycle.can(AppointmentAction.issueMeetupCode), isFalse);
      expect(a.appointmentCode, isNull);
      expect(a.completionCode, isNull);
      expect(a.counterpartyIdentityVerified, isTrue);
    });

    test('stylist view without codes and with a lock', () {
      final a = StylistAppointment.fromJson(
        v2StylistPayload(lockedUntil: '2026-11-28T13:00:00Z'),
      );
      expect(a.appointmentCode, isNull);
      expect(a.completionCode, isNull);
      expect(a.lifecycle?.meetup?.lockedUntil, DateTime.utc(2026, 11, 28, 13));
      expect(a.lifecycle?.can(AppointmentAction.verifyMeetupCode), isTrue);
      expect(a.customer?.firstName, 'Thandi');
      expect(a.customer?.email, isNull);
      expect(a.customer?.phone, isNull);
      expect(a.customer?.balance, isNull);
      expect(a.customer?.locationService, isNull);
      expect(a.customer?.identityVerified, isTrue);
      expect(a.counterpartyIdentityVerified, isTrue);
    });
  });

  group('tolerance', () {
    test('a malformed lifecycle never throws', () {
      for (final bad in <Object?>[
        'v2',
        42,
        <dynamic>[],
        {
          'version': '2',
          'meetup': 'x',
          'safety_hold': 'yes',
          'started_at': 'not a date',
          'reschedule_request': {'proposed_date': null},
          'available_actions': ['cancel', 3, null, ''],
        },
      ]) {
        final json = {...v2CustomerPayload(), 'lifecycle': bad};
        expect(() => CustomerAppointment.fromJson(json), returnsNormally);
      }
      final lifecycle = AppointmentLifecycle.tryParse({
        'version': '2',
        'meetup': 'x',
        'safety_hold': 'yes',
        'started_at': 'not a date',
        'reschedule_request': {'proposed_date': null},
        'available_actions': ['cancel', 3, null, ''],
      })!;
      expect(lifecycle.version, 2);
      expect(lifecycle.meetup, isNull);
      expect(lifecycle.safetyHold, isFalse);
      expect(lifecycle.startedAt, isNull);
      expect(lifecycle.rescheduleRequest, isNull);
      expect(lifecycle.availableActions, ['cancel']);
    });

    test('identity_verified accepts bool, int and string forms', () {
      expect(parseFlexibleBool(true), isTrue);
      expect(parseFlexibleBool(0), isFalse);
      expect(parseFlexibleBool('1'), isTrue);
      expect(parseFlexibleBool('false'), isFalse);
      expect(parseFlexibleBool('maybe'), isNull);
      expect(parseFlexibleBool(null), isNull);
    });

    test('seller details read identity_verified, not status', () {
      final seller = SellerDetails.fromJson({
        'id': 7,
        'status': 'verified',
        'identity_verified': false,
      });
      expect(seller.identityVerified, isFalse);
      expect(SellerDetails.fromJson({'id': 7}).identityVerified, isNull);
    });

    test('own stylist profile: masked ID and has_identity_document', () {
      final masked = StylistProfile.fromJson({
        'identification_id': '****1234',
      });
      expect(masked.hasSubmittedIdentityDocument, isTrue);
      final flagged = StylistProfile.fromJson({
        'identification_id': null,
        'has_identity_document': true,
      });
      expect(flagged.hasSubmittedIdentityDocument, isTrue);
      final none = StylistProfile.fromJson({'has_identity_document': false});
      expect(none.hasSubmittedIdentityDocument, isFalse);
      expect(StylistProfile.fromJson({}).hasSubmittedIdentityDocument, isFalse);
      const StylistProfile? missing = null;
      expect(missing.hasSubmittedIdentityDocument, isFalse);
    });
  });

  group('responses', () {
    test('AppointmentResource is read from {data: ...} or bare', () {
      final wrapped = SnipFairBackendRemoteSource.appointmentPayload({
        'data': v2StylistPayload(),
      });
      expect(wrapped?['id'], 42);
      final bare =
          SnipFairBackendRemoteSource.appointmentPayload(v2StylistPayload());
      expect(bare?['id'], 42);
      expect(
        SnipFairBackendRemoteSource.appointmentPayload({'data': null}),
        isNull,
      );
    });

    test('meet-up code: parsed once and never printed', () {
      final code = MeetupCode.tryParse({
        'data': {'code': '012345', 'expires_at': '2026-11-28T12:50:00Z'},
      })!;
      expect(code.code, '012345', reason: 'leading zero kept');
      expect(code.toString(), isNot(contains('012345')));
      expect(code.isExpiredAt(DateTime.utc(2026, 11, 28, 12, 49)), isFalse);
      expect(code.isExpiredAt(DateTime.utc(2026, 11, 28, 12, 50)), isTrue);
      expect(MeetupCode.tryParse({'data': <String, dynamic>{}}), isNull);
    });

    test('identity status and session', () {
      final status = IdentityVerificationStatus.fromJson({
        'data': {
          'status': 'manual_review',
          'provider_available': 1,
          'can_start': false,
          'consent_version': '2026-11-v1',
        },
      });
      expect(status.status, IdentityStatus.manualReview);
      expect(status.providerAvailable, isTrue);
      expect(status.consentVersion, '2026-11-v1');
      expect(IdentityStatus.parse('something_new'), IdentityStatus.unknown);
      expect(IdentityStatus.parse(null), IdentityStatus.unverified);

      final session = IdentityVerificationSession.fromJson({
        'data': {
          'reference': 'IDV-1',
          'provider': 'sandbox',
          'redirect_url': 'https://verify.example.com/s/abc',
          'sdk_token': 'secret-token',
          'status': 'pending',
          'reused': true,
        },
      });
      expect(session.redirectUri?.host, 'verify.example.com');
      expect(session.reused, isTrue);
      expect(session.status, IdentityStatus.pending);
      expect(session.toString(), isNot(contains('secret-token')));
      expect(
        IdentityVerificationSession.fromJson({
          'data': {'redirect_url': 'http://insecure.example.com'},
        }).redirectUri,
        isNull,
      );
    });
  });
}
