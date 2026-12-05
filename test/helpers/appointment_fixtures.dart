/// Appointment payloads as the backend sends them (SAFETY_ARCHITECTURE.md
/// §3), before and after the safety work.
library;

/// Old backend: no lifecycle block, full nested users, codes for everyone.
Map<String, dynamic> oldAppointmentPayload() => {
      'id': 42,
      'stylist_id': 7,
      'customer_id': 9,
      'booking_id': 'SNP-0042',
      'portfolio_id': 3,
      'amount': 350,
      'duration': '1 hour',
      'extra': 'Knotless braids',
      'appointment_code': 'SF-012345',
      'completion_code': 'CP-0042AB',
      'status': 'approved',
      'created_at': '2026-11-20T10:00:00.000000Z',
      'updated_at': '2026-11-20T10:00:00.000000Z',
      'appointment_date': '2026-11-28',
      'appointment_time': '14:30',
      'service_notes': '12 Long Street, Cape Town',
      'appointment_date_time': '2026-11-28T12:30:00.000000Z',
      'tip_amount': '25.00',
      'distance_from_stylist': null,
      'customer': {
        'id': 9,
        'name': 'Thandi Mokoena',
        'first_name': 'Thandi',
        'last_name': 'Mokoena',
        'email': 'thandi@example.com',
        'phone': '+27820000000',
        'country': 'South Africa',
        'balance': 1200,
        'location_service': {'id': 1},
      },
      'stylist': {
        'id': 7,
        'name': 'Lerato Dube',
        'first_name': 'Lerato',
        'last_name': 'Dube',
        'email': 'lerato@example.com',
        'phone': '+27830000000',
        'country': 'Cape Town, South Africa',
        'balance': 5000,
        'stylist_profile': {
          'id': 2,
          'user_id': 7,
          'business_name': 'Lerato Hair',
          'is_available': true,
        },
      },
    };

/// New backend, lifecycle v1 appointment, customer view (codes kept while
/// useful; nested users trimmed to the counterparty resource).
Map<String, dynamic> v1CustomerPayload() => {
      ..._trimmed(),
      'status': 'confirmed',
      'appointment_code': 'SF-012345',
      'completion_code': 'CP-0042AB',
      'lifecycle': {
        'version': 1,
        'meetup': null,
        'started_at': null,
        'expected_end_at': null,
        'completion_requested_at': null,
        'safety_hold': false,
        'reschedule_request': null,
        'available_actions': ['dispute', 'share', 'safety'],
      },
      'counterparty_identity_verified': false,
    };

/// New backend, lifecycle v2, customer view: no codes at all.
Map<String, dynamic> v2CustomerPayload({
  String status = 'approved',
  String meetupState = 'not_started',
  List<String> actions = const [
    'cancel',
    'reschedule',
    'issue_meetup_code',
    'share',
    'safety',
  ],
  bool safetyHold = false,
  Map<String, dynamic>? reschedule,
}) =>
    {
      ..._trimmed(),
      'status': status,
      'lifecycle': {
        'version': 2,
        'meetup': {
          'state': meetupState,
          'code_expires_at': '2026-11-28T12:50:00Z',
          'stylist_verified_at':
              meetupState == 'stylist_verified' ? '2026-11-28T12:40:00Z' : null,
          'customer_confirmed_at': null,
          'locked_until': null,
        },
        'started_at': null,
        'expected_end_at': null,
        'completion_requested_at': null,
        'safety_hold': safetyHold,
        'reschedule_request': reschedule,
        'available_actions': actions,
      },
      'counterparty_identity_verified': true,
    };

/// New backend, stylist view: never any codes; trimmed nested customer.
Map<String, dynamic> v2StylistPayload({
  String status = 'approved',
  String meetupState = 'not_started',
  List<String> actions = const ['verify_meetup_code', 'share', 'checkin'],
  String? lockedUntil,
  Map<String, dynamic>? reschedule,
}) {
  final json = {
    ..._trimmed(),
    'status': status,
    'lifecycle': {
      'version': 2,
      'meetup': {
        'state': meetupState,
        'code_expires_at': null,
        'stylist_verified_at': null,
        'customer_confirmed_at': null,
        'locked_until': lockedUntil,
      },
      'safety_hold': false,
      'reschedule_request': reschedule,
      'available_actions': actions,
    },
    'counterparty_identity_verified': true,
  }
    ..remove('appointment_code')
    ..remove('completion_code');
  return json;
}

Map<String, dynamic> _trimmed() => {
      'id': 42,
      'stylist_id': '7',
      'customer_id': 9,
      'booking_id': 'SNP-0042',
      'portfolio_id': 3,
      'amount': 350,
      'duration': '1 hour',
      'extra': null,
      'created_at': '2026-11-20T10:00:00Z',
      'updated_at': '2026-11-20T10:00:00Z',
      'appointment_date': '2026-11-28',
      'appointment_time': '2:30 PM',
      'service_notes': '12 Long Street, Cape Town',
      'appointment_date_time': '2026-11-28T12:30:00Z',
      'tip_amount': null,
      'distance_from_stylist': '3.4',
      'customer': {
        'id': 9,
        'name': 'Thandi Mokoena',
        'first_name': 'Thandi',
        'last_name': 'Mokoena',
        'avatar': null,
        'role': 'customer',
        'identity_verified': true,
      },
      'stylist': {
        'id': 7,
        'name': 'Lerato Dube',
        'first_name': 'Lerato',
        'last_name': 'Dube',
        'avatar': null,
        'role': 'stylist',
        'identity_verified': 1,
        'stylist_profile': {
          'id': 2,
          'user_id': 7,
          'business_name': 'Lerato Hair',
          'status': 'approved',
          'is_available': 1,
        },
      },
    };
