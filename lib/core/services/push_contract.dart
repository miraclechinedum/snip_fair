import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';

/// Pure helpers for the FCM `data` contract
/// (SAFETY_ARCHITECTURE.md §5):
/// `{"type": "...", "type_identifier": "<id>", "event": "<dotted event>"}`,
/// optional `"silent": "1"` for data-only messages.
///
/// Kept free of Firebase, routing and cubits so the mapping is unit-tested.

/// The push `type`, trimmed; null when absent.
String? pushType(Map<String, dynamic> data) {
  final type = data['type']?.toString().trim();
  return (type == null || type.isEmpty) ? null : type;
}

/// The push `type_identifier`; blank / "null" / "0" count as absent.
String? pushIdentifier(Map<String, dynamic> data) =>
    _id(data['type_identifier']);

/// The dotted `event`, lower-cased; null when absent.
String? pushEvent(Map<String, dynamic> data) {
  final event = data['event']?.toString().trim().toLowerCase();
  return (event == null || event.isEmpty) ? null : event;
}

String? _id(Object? raw) {
  if (raw == null) return null;
  final value = raw.toString().trim();
  if (value.isEmpty || value == 'null' || value == '0') return null;
  return value;
}

/// True for a data-only message (`silent` = "1" / 1 / "true" / true).
bool isSilentPush(Map<String, dynamic> data) {
  final silent = data['silent'];
  if (silent == null) return false;
  if (silent is bool) return silent;
  if (silent is num) return silent == 1;
  final value = silent.toString().trim().toLowerCase();
  return value == '1' || value == 'true';
}

/// Whether a foreground push should be shown as a local notification:
/// never for silent pushes, and never when there is nothing to show.
bool shouldDisplayForegroundPush(Map<String, dynamic> data) {
  if (isSilentPush(data)) return false;
  final title = data['title']?.toString().trim() ?? '';
  final body = data['body']?.toString().trim() ?? '';
  return title.isNotEmpty || body.isNotEmpty;
}

/// Chat pushes: `chat` per the contract, `conversation` / `message` legacy.
bool isChatPushType(String? type) =>
    type == 'chat' || type == 'conversation' || type == 'message';

/// The change a push / realtime event describes. The backend puts the same
/// `change_id` in the FCM data and in the realtime `snipfair.changed` event,
/// so whichever arrives first refreshes and the other is skipped.
String? pushChangeId(Map<String, dynamic> data) => _id(data['change_id']);

/// Recently handled change ids (bounded), shared by FCM and realtime.
class SeenChanges {
  SeenChanges({this.capacity = 200});

  /// The one instance the app's push and realtime paths share.
  static final shared = SeenChanges();

  final int capacity;
  final _ids = <String>{};
  final _order = Queue<String>();

  /// True the first time [changeId] is seen (and for a null id, which cannot
  /// be de-duplicated); false for a repeat.
  bool firstTime(String? changeId) {
    if (changeId == null || changeId.isEmpty) return true;
    if (!_ids.add(changeId)) return false;
    _order.add(changeId);
    while (_order.length > capacity) {
      _ids.remove(_order.removeFirst());
    }
    return true;
  }

  @visibleForTesting
  void clear() {
    _ids.clear();
    _order.clear();
  }
}

/// Appointment events that move money (escrow release / refund / payment).
const _moneyMovingAppointmentEvents = {
  'appointment.completed',
  'appointment.canceled',
  'appointment.cancelled',
  'appointment.rejected',
  'appointment.payment_confirmed',
  'appointment.expired',
};

/// Appointment events that change the dashboards' figures (active / upcoming
/// bookings, earnings). Other appointment events (meet-up steps, check-ins)
/// leave the dashboard alone.
const _dashboardAppointmentEvents = {
  ..._moneyMovingAppointmentEvents,
  'appointment.booked',
  'appointment.approved',
  'appointment.started',
  'appointment.booking_moved',
  'appointment.reschedule_accepted',
};

/// The data a push makes stale. Every push refreshes notifications.
Set<RefreshTopic> topicsForPush(Map<String, dynamic> data) {
  final type = pushType(data);
  final id = pushIdentifier(data);
  final event = pushEvent(data);
  final appointmentId = _id(data['appointment_id']);
  final topics = <RefreshTopic>{const RefreshTopic.notifications()};

  void money() => topics
    ..add(const RefreshTopic.wallet())
    ..add(const RefreshTopic.earnings());

  switch (type) {
    case 'appointment':
      topics.add(RefreshTopic.appointments(id));
      if (id != null) topics.add(RefreshTopic.appointmentDetail(id));
      if (event != null && _moneyMovingAppointmentEvents.contains(event)) {
        money();
      }
      if (event != null && _dashboardAppointmentEvents.contains(event)) {
        topics.add(const RefreshTopic.dashboard());
      }
      if (event == 'appointment.disputed') {
        topics.add(const RefreshTopic.disputes());
      }
    case 'booking':
      topics.add(const RefreshTopic.appointments());
    case 'chat':
    case 'conversation':
    case 'message':
      topics.add(const RefreshTopic.conversations());
      if (id != null) topics.add(RefreshTopic.chatMessages(id));
    case 'payment_request':
      topics.add(RefreshTopic.paymentRequests(id));
      money();
      final conversationId = _id(data['conversation_id']);
      if (conversationId != null) {
        topics
          ..add(const RefreshTopic.conversations())
          ..add(RefreshTopic.chatMessages(conversationId));
      }
    case 'wallet':
    case 'payment':
      money();
    case 'dispute':
      // Under review or resolved; a resolution moves escrow money (refund
      // to the wallet, release to earnings).
      topics
        ..add(const RefreshTopic.disputes())
        ..add(RefreshTopic.appointments(appointmentId));
      money();
      if (appointmentId != null) {
        topics.add(RefreshTopic.appointmentDetail(appointmentId));
      }
    case 'safety_checkin':
    case 'safety_case':
      topics.add(RefreshTopic.safety(appointmentId));
      if (appointmentId != null) {
        topics.add(RefreshTopic.appointmentDetail(appointmentId));
      }
      // A case update also refreshes the reporter's reports list/detail.
      if (type == 'safety_case') topics.add(const RefreshTopic.safety());
    case 'identity':
      topics.add(const RefreshTopic.profile());
    case 'profile':
      topics
        ..add(const RefreshTopic.profile())
        ..add(const RefreshTopic.dashboard());
    case 'stylist_approved':
      topics
        ..add(const RefreshTopic.profile())
        ..add(const RefreshTopic.dashboard());
  }
  return topics;
}

/// Where tapping a push takes the user.
enum PushDestinationKind {
  conversation,
  conversationList,
  appointment,
  appointmentList,
  wallet,
  dispute,
  profile,

  /// Stylist approval: back to the main app (availability now reads ON).
  home,
  notifications,

  /// One safety report; [PushDestination.id] is the case reference.
  safetyReport,

  /// The reporter's safety reports list.
  safetyReports,
}

@immutable
class PushDestination {
  const PushDestination(this.kind, [this.id]);

  final PushDestinationKind kind;

  /// Conversation id, appointment id or safety case reference, when the
  /// destination has one.
  final String? id;

  @override
  bool operator ==(Object other) =>
      other is PushDestination && other.kind == kind && other.id == id;

  @override
  int get hashCode => Object.hash(kind, id);

  @override
  String toString() => 'PushDestination(${kind.name}, $id)';
}

/// Maps a tapped push onto a destination. Routes are those the app already
/// had; `chat`, `message` and legacy `conversation` all open the thread.
PushDestination resolvePushDestination(Map<String, dynamic> data) {
  final type = pushType(data);
  final id = pushIdentifier(data);
  final appointmentId = _id(data['appointment_id']);

  switch (type) {
    case 'chat':
    case 'conversation':
    case 'message':
      return id == null
          ? const PushDestination(PushDestinationKind.conversationList)
          : PushDestination(PushDestinationKind.conversation, id);
    case 'payment_request':
      // type_identifier is the payment request id; the thread comes from
      // conversation_id when the backend includes it.
      final conversationId = _id(data['conversation_id']);
      return conversationId == null
          ? const PushDestination(PushDestinationKind.conversationList)
          : PushDestination(PushDestinationKind.conversation, conversationId);
    case 'appointment':
      return id == null
          ? const PushDestination(PushDestinationKind.appointmentList)
          : PushDestination(PushDestinationKind.appointment, id);
    case 'booking':
      return const PushDestination(PushDestinationKind.appointmentList);
    case 'payment':
    case 'wallet':
      return const PushDestination(PushDestinationKind.wallet);
    case 'dispute':
      return const PushDestination(PushDestinationKind.dispute);
    case 'safety_checkin':
      // The appointment screen shows the check-in in its safety panel.
      return appointmentId == null
          ? const PushDestination(PushDestinationKind.notifications)
          : PushDestination(PushDestinationKind.appointment, appointmentId);
    case 'safety_case':
      // type_identifier is the case reference.
      return id == null
          ? const PushDestination(PushDestinationKind.safetyReports)
          : PushDestination(PushDestinationKind.safetyReport, id);
    case 'identity':
      return const PushDestination(PushDestinationKind.profile);
    case 'stylist_approved':
      return const PushDestination(PushDestinationKind.home);
    default:
      return const PushDestination(PushDestinationKind.notifications);
  }
}
