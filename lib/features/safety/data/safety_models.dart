import 'package:flutter/foundation.dart';

/// Entities for the safety endpoints (SAFETY_ARCHITECTURE.md §4).
///
/// Parsed by hand and fully tolerant: every field is optional, so a field the
/// backend drops never breaks parsing. None of these types carries a phone
/// number, email, meet-up/completion code or share token, except
/// [CreatedAppointmentShare.url], which is held in memory only.

String? safetyString(Object? raw) {
  if (raw == null) return null;
  final value = raw.toString().trim();
  return value.isEmpty || value == 'null' ? null : value;
}

int? safetyInt(Object? raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) {
    return int.tryParse(raw.trim()) ?? double.tryParse(raw.trim())?.toInt();
  }
  return null;
}

double? safetyDouble(Object? raw) {
  if (raw is num) return raw.toDouble();
  if (raw is String) return double.tryParse(raw.trim());
  return null;
}

bool safetyBool(Object? raw, {bool fallback = false}) {
  if (raw is bool) return raw;
  if (raw is num) return raw != 0;
  if (raw is String) {
    final value = raw.trim().toLowerCase();
    if (value == 'true' || value == '1') return true;
    if (value == 'false' || value == '0') return false;
  }
  return fallback;
}

DateTime? safetyDate(Object? raw) {
  final value = safetyString(raw);
  return value == null ? null : DateTime.tryParse(value);
}

Map<String, dynamic>? _map(Object? raw) => raw is Map
    ? raw.map((key, value) => MapEntry(key.toString(), value))
    : null;

/// The `data` object of a `{data: {...}}` body (or the body itself).
Map<String, dynamic> safetyDataObject(Object? body) {
  final map = _map(body) ?? const <String, dynamic>{};
  return _map(map['data']) ?? map;
}

/// The `data` list of a `{data: [...]}` body (or the body itself).
List<Map<String, dynamic>> safetyDataList(Object? body) {
  final raw = body is List ? body : _map(body)?['data'];
  if (raw is! List) return const [];
  return raw.map(_map).whereType<Map<String, dynamic>>().toList();
}

// ---------------------------------------------------------------------------
// Emergency info
// ---------------------------------------------------------------------------

@immutable
class EmergencyNumber {
  const EmergencyNumber({required this.label, required this.number});

  final String label;

  /// Dialable digits only (`+`, `*`, `#` allowed).
  final String number;

  /// Keeps what a dialler accepts; null when nothing dialable is left.
  static String? sanitize(String? raw) {
    if (raw == null) return null;
    final value = raw.replaceAll(RegExp('[^0-9+*#]'), '');
    return value.isEmpty ? null : value;
  }

  @override
  bool operator ==(Object other) =>
      other is EmergencyNumber &&
      other.label == label &&
      other.number == number;

  @override
  int get hashCode => Object.hash(label, number);
}

@immutable
class EmergencyInfo {
  const EmergencyInfo({
    required this.numbers,
    this.disclaimer,
    this.monitoringStaffed = false,
    this.fromServer = false,
  });

  factory EmergencyInfo.fromJson(Object? body) {
    final data = safetyDataObject(body);
    final numbers = <EmergencyNumber>[];
    final rawNumbers = data['numbers'];
    if (rawNumbers is List) {
      for (final item in rawNumbers) {
        final map = _map(item);
        final number = EmergencyNumber.sanitize(safetyString(map?['number']));
        if (number == null) continue;
        numbers.add(
          EmergencyNumber(
            label: safetyString(map?['label']) ?? number,
            number: number,
          ),
        );
      }
    }
    return EmergencyInfo(
      numbers: numbers.isEmpty ? fallback.numbers : numbers,
      disclaimer: safetyString(data['disclaimer']),
      monitoringStaffed: safetyBool(data['monitoring_staffed']),
      fromServer: true,
    );
  }

  /// Built-in numbers (South Africa), used offline or before the API answers.
  static const fallback = EmergencyInfo(
    numbers: [
      EmergencyNumber(label: 'SAPS (Police)', number: '10111'),
      EmergencyNumber(label: 'Mobile emergency', number: '112'),
      EmergencyNumber(label: 'Ambulance / Fire', number: '10177'),
    ],
  );

  final List<EmergencyNumber> numbers;

  /// Server-provided disclaimer; the UI decides whether it may be shown
  /// (see `SafetyCopy.disclaimerFor`).
  final String? disclaimer;

  /// When false, nothing may imply that someone watches appointments live.
  final bool monitoringStaffed;
  final bool fromServer;
}

// ---------------------------------------------------------------------------
// Safety reports
// ---------------------------------------------------------------------------

/// Report categories accepted by `POST /safety/reports`.
enum SafetyReportCategory {
  harassment('harassment', 'Harassment'),
  threats('threats', 'Threats or intimidation'),
  misconduct('misconduct', 'Unprofessional or inappropriate conduct'),
  unsafeLocation('unsafe_location', 'Unsafe location'),
  physicalSafety('physical_safety', 'Physical safety'),
  identityConcern('identity_concern', 'Not who they said they were'),
  other('other', 'Something else');

  const SafetyReportCategory(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static SafetyReportCategory? fromApi(String? value) {
    for (final category in values) {
      if (category.apiValue == value) return category;
    }
    return null;
  }

  /// A friendly label for any category value, known or not.
  static String labelFor(String? value) =>
      fromApi(value)?.label ?? humanizeSafetyValue(value, fallback: 'Report');
}

/// `under_review` → `Under review`.
String humanizeSafetyValue(String? value, {String fallback = ''}) {
  final text = safetyString(value);
  if (text == null) return fallback;
  final words = text.replaceAll(RegExp('[_-]+'), ' ').trim().toLowerCase();
  if (words.isEmpty) return fallback;
  return words[0].toUpperCase() + words.substring(1);
}

/// Friendly label for a report status.
String safetyReportStatusLabel(String? status) {
  switch (status?.toLowerCase()) {
    case 'open':
    case 'new':
    case 'submitted':
    case 'received':
      return 'Received';
    case 'triage':
    case 'in_review':
    case 'under_review':
    case 'investigating':
    case 'in_progress':
      return 'Under review';
    case 'awaiting_info':
    case 'awaiting_reporter':
      return 'Waiting for more information';
    case 'resolved':
      return 'Resolved';
    case 'closed':
      return 'Closed';
    case 'dismissed':
      return 'Closed — no further action';
    default:
      return humanizeSafetyValue(status, fallback: 'Received');
  }
}

@immutable
class CreatedSafetyReport {
  const CreatedSafetyReport({
    this.reference,
    this.status,
    this.category,
    this.createdAt,
  });

  factory CreatedSafetyReport.fromJson(Object? body) {
    final data = safetyDataObject(body);
    return CreatedSafetyReport(
      reference: safetyString(data['reference']),
      status: safetyString(data['status']),
      category: safetyString(data['category']),
      createdAt: safetyDate(data['created_at']),
    );
  }

  final String? reference;
  final String? status;
  final String? category;
  final DateTime? createdAt;
}

@immutable
class SafetyReportSummary {
  const SafetyReportSummary({
    required this.reference,
    this.category,
    this.status,
    this.createdAt,
    this.appointmentId,
  });

  static SafetyReportSummary? fromJson(Map<String, dynamic> json) {
    final reference = safetyString(json['reference']);
    if (reference == null) return null;
    return SafetyReportSummary(
      reference: reference,
      category: safetyString(json['category']),
      status: safetyString(json['status']),
      createdAt: safetyDate(json['created_at']),
      appointmentId: safetyString(json['appointment_id']),
    );
  }

  final String reference;
  final String? category;
  final String? status;
  final DateTime? createdAt;
  final String? appointmentId;
}

@immutable
class SafetyReportDetail {
  const SafetyReportDetail({
    required this.reference,
    this.category,
    this.status,
    this.createdAt,
    this.updatedAt,
    this.outcomeMessage,
  });

  factory SafetyReportDetail.fromJson(
    Object? body, {
    required String reference,
  }) {
    final data = safetyDataObject(body);
    return SafetyReportDetail(
      reference: safetyString(data['reference']) ?? reference,
      category: safetyString(data['category']),
      status: safetyString(data['status']),
      createdAt: safetyDate(data['created_at']),
      updatedAt: safetyDate(data['updated_at']),
      outcomeMessage: safetyString(data['outcome_message']),
    );
  }

  final String reference;
  final String? category;
  final String? status;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? outcomeMessage;
}

/// What the report form submits.
@immutable
class SafetyReportDraft {
  const SafetyReportDraft({
    required this.category,
    required this.description,
    this.appointmentId,
    this.reportedUserId,
    this.evidencePaths = const [],
  });

  final SafetyReportCategory category;
  final String description;
  final String? appointmentId;
  final String? reportedUserId;
  final List<String> evidencePaths;
}

// ---------------------------------------------------------------------------
// Share Appointment
// ---------------------------------------------------------------------------

/// A share link as just created. [url] carries the token: it is returned
/// once, kept in memory only and never written to disk or logs.
@immutable
class CreatedAppointmentShare {
  const CreatedAppointmentShare({
    required this.url,
    this.id,
    this.expiresAt,
  });

  static CreatedAppointmentShare? fromJson(Object? body) {
    final data = safetyDataObject(body);
    final url = safetyString(data['url']);
    if (url == null) return null;
    return CreatedAppointmentShare(
      url: url,
      id: safetyString(data['id']),
      expiresAt: safetyDate(data['expires_at']),
    );
  }

  /// Contains the token: keep in memory only, never log or persist it.
  final String url;
  final String? id;
  final DateTime? expiresAt;

  @override
  String toString() => 'CreatedAppointmentShare(id: $id)';
}

@immutable
class AppointmentShare {
  const AppointmentShare({
    required this.id,
    this.createdAt,
    this.expiresAt,
    this.revokedAt,
    this.viewCount = 0,
  });

  static AppointmentShare? fromJson(Map<String, dynamic> json) {
    final id = safetyString(json['id']);
    if (id == null) return null;
    return AppointmentShare(
      id: id,
      createdAt: safetyDate(json['created_at']),
      expiresAt: safetyDate(json['expires_at']),
      revokedAt: safetyDate(json['revoked_at']),
      viewCount: safetyInt(json['view_count']) ?? 0,
    );
  }

  final String id;
  final DateTime? createdAt;
  final DateTime? expiresAt;
  final DateTime? revokedAt;
  final int viewCount;

  bool get isRevoked => revokedAt != null;

  bool isExpired(DateTime now) => expiresAt != null && !expiresAt!.isAfter(now);

  bool isActive(DateTime now) => !isRevoked && !isExpired(now);
}

// ---------------------------------------------------------------------------
// Appointment-bound location
// ---------------------------------------------------------------------------

/// One position fix from the device.
@immutable
class LocationFix {
  const LocationFix({
    required this.latitude,
    required this.longitude,
    required this.recordedAt,
    this.accuracy,
  });

  final double latitude;
  final double longitude;
  final double? accuracy;
  final DateTime recordedAt;

  bool get isValid =>
      latitude.isFinite &&
      longitude.isFinite &&
      latitude.abs() <= 90 &&
      longitude.abs() <= 180 &&
      !(latitude == 0 && longitude == 0);

  Map<String, dynamic> toJson() => {
        'latitude': latitude,
        'longitude': longitude,
        if (accuracy != null && accuracy!.isFinite) 'accuracy': accuracy,
        'recorded_at': recordedAt.toUtc().toIso8601String(),
      };

  // Coordinates never appear in logs.
  @override
  String toString() => 'LocationFix(<redacted>)';
}

@immutable
class LocationParticipant {
  const LocationParticipant({
    this.role,
    this.sharing = false,
    this.latitude,
    this.longitude,
    this.accuracy,
    this.recordedAt,
    this.ageSeconds,
    this.stale = false,
  });

  factory LocationParticipant.fromJson(Map<String, dynamic> json) =>
      LocationParticipant(
        role: safetyString(json['role'])?.toLowerCase(),
        sharing: safetyBool(json['sharing']),
        latitude: safetyDouble(json['latitude']),
        longitude: safetyDouble(json['longitude']),
        accuracy: safetyDouble(json['accuracy']),
        recordedAt: safetyDate(json['recorded_at']),
        ageSeconds: safetyInt(json['age_seconds']),
        stale: safetyBool(json['stale']),
      );

  /// `customer` or `stylist`.
  final String? role;
  final bool sharing;
  final double? latitude;
  final double? longitude;
  final double? accuracy;
  final DateTime? recordedAt;
  final int? ageSeconds;
  final bool stale;

  bool get hasPosition => latitude != null && longitude != null;

  @override
  String toString() => 'LocationParticipant(role: $role, sharing: $sharing)';
}

/// `GET /appointments/{id}/location`, stamped with when it was fetched so the
/// age keeps counting up between polls.
@immutable
class AppointmentLocationSnapshot {
  const AppointmentLocationSnapshot({
    required this.participants,
    required this.fetchedAt,
  });

  factory AppointmentLocationSnapshot.fromJson(
    Object? body, {
    required DateTime fetchedAt,
  }) {
    final data = safetyDataObject(body);
    final raw = data['participants'];
    final participants = raw is List
        ? raw
            .map(_map)
            .whereType<Map<String, dynamic>>()
            .map(LocationParticipant.fromJson)
            .toList()
        : const <LocationParticipant>[];
    return AppointmentLocationSnapshot(
      participants: participants,
      fetchedAt: fetchedAt,
    );
  }

  final List<LocationParticipant> participants;
  final DateTime fetchedAt;

  LocationParticipant? forRole(String role) {
    for (final participant in participants) {
      if (participant.role == role) return participant;
    }
    return null;
  }
}

// ---------------------------------------------------------------------------
// Check-ins
// ---------------------------------------------------------------------------

@immutable
class PendingCheckin {
  const PendingCheckin({
    required this.id,
    this.kind = 'midpoint',
    this.dueAt,
    this.options = const [],
  });

  static PendingCheckin? fromJson(Map<String, dynamic> json) {
    final id = safetyString(json['id']);
    if (id == null) return null;
    final options = json['options'];
    return PendingCheckin(
      id: id,
      kind: safetyString(json['kind'])?.toLowerCase() ?? 'midpoint',
      dueAt: safetyDate(json['due_at']),
      options: options is List
          ? options.map(safetyString).whereType<String>().toList()
          : const [],
    );
  }

  final String id;

  /// `midpoint`, `end` or `overdue`.
  final String kind;
  final DateTime? dueAt;
  final List<String> options;

  /// End-of-appointment check-ins may extend the appointment.
  bool get canExtend =>
      kind == 'end' ||
      kind == 'overdue' ||
      options.contains(CheckinResponseKind.stillInProgress.apiValue);
}

enum CheckinResponseKind {
  safe('safe'),
  needHelp('need_help'),
  stillInProgress('still_in_progress');

  const CheckinResponseKind(this.apiValue);
  final String apiValue;
}

/// Extension choices offered for "Still in progress" (minutes).
const checkinExtensionChoices = [15, 30, 60, 90, 120];

@immutable
class CheckinResult {
  const CheckinResult({
    this.id,
    this.response,
    this.respondedAt,
    this.expectedEndAt,
  });

  factory CheckinResult.fromJson(Object? body) {
    final data = safetyDataObject(body);
    return CheckinResult(
      id: safetyString(data['id']),
      response: safetyString(data['response']),
      respondedAt: safetyDate(data['responded_at']),
      expectedEndAt: safetyDate(data['expected_end_at']),
    );
  }

  final String? id;
  final String? response;
  final DateTime? respondedAt;
  final DateTime? expectedEndAt;
}

// ---------------------------------------------------------------------------
// Blocking
// ---------------------------------------------------------------------------

@immutable
class BlockedUser {
  const BlockedUser({
    required this.userId,
    this.name,
    this.avatar,
    this.createdAt,
  });

  static BlockedUser? fromJson(Map<String, dynamic> json) {
    final userId = safetyString(json['user_id']);
    if (userId == null) return null;
    return BlockedUser(
      userId: userId,
      name: safetyString(json['name']),
      avatar: safetyString(json['avatar']),
      createdAt: safetyDate(json['created_at']),
    );
  }

  final String userId;
  final String? name;
  final String? avatar;
  final DateTime? createdAt;
}
