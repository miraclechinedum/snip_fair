import 'package:flutter/material.dart';
import 'package:snip_fair/core/domain/entities/dispute_list/dispute.dart';

/// Values the backend stores (`appointment_disputes.status` / `.priority`).
const disputeStatuses = ['open', 'in_progress', 'resolved', 'closed'];
const disputePriorities = ['low', 'medium', 'high', 'risky'];

/// `in_progress` → `In Progress`; null or empty → `Unknown`.
String disputeLabel(String? value) {
  final text = value?.trim() ?? '';
  if (text.isEmpty) return 'Unknown';
  return text
      .split('_')
      .where((w) => w.isNotEmpty)
      .map((w) => w[0].toUpperCase() + w.substring(1).toLowerCase())
      .join(' ');
}

/// Same palette as the website's disputes page.
Color disputeStatusColor(String? status) => switch (status) {
      'open' => const Color(0xFF1E40AF),
      'in_progress' => const Color(0xFF92400E),
      'resolved' => const Color(0xFF166534),
      _ => const Color(0xFF374151),
    };

Color disputeStatusBackground(String? status) => switch (status) {
      'open' => const Color(0xFFDBEAFE),
      'in_progress' => const Color(0xFFFEF3C7),
      'resolved' => const Color(0xFFDCFCE7),
      _ => const Color(0xFFF3F4F6),
    };

Color disputePriorityColor(String? priority) => switch (priority) {
      'low' => const Color(0xFF3B82F6),
      'medium' => const Color(0xFFD97706),
      'high' => const Color(0xFFEA580C),
      'risky' => const Color(0xFFDC2626),
      _ => const Color(0xFF6B7280),
    };

/// The other participant of a dispute, as the backend decides it: the viewer
/// is the customer when `customer_id` is theirs, otherwise the stylist.
class DisputeCounterparty {
  const DisputeCounterparty({required this.role, this.name, this.avatar});

  /// `Customer` or `Stylist`.
  final String role;
  final String? name;
  final String? avatar;

  String get displayName {
    final n = name?.trim() ?? '';
    return n.isEmpty ? 'Unknown ${role.toLowerCase()}' : n;
  }
}

DisputeCounterparty disputeCounterparty(Dispute dispute, String? viewerId) {
  final viewerIsCustomer = viewerId != null &&
      dispute.customerId != null &&
      dispute.customerId == viewerId;
  final viewerIsStylist = viewerId != null &&
      dispute.stylistId != null &&
      dispute.stylistId == viewerId;
  if (viewerIsCustomer && !viewerIsStylist) {
    return DisputeCounterparty(
      role: 'Stylist',
      name: dispute.stylist?.name,
      avatar: dispute.stylist?.avatar,
    );
  }
  if (viewerIsStylist || dispute.customer != null) {
    return DisputeCounterparty(
      role: 'Customer',
      name: dispute.customer?.name,
      avatar: dispute.customer?.avatar?.toString(),
    );
  }
  return DisputeCounterparty(
    role: 'Stylist',
    name: dispute.stylist?.name,
    avatar: dispute.stylist?.avatar,
  );
}

/// Reference shown on the card (the website shows `Dispute {ref_id}`).
String disputeReference(Dispute dispute) {
  final ref = dispute.refId?.trim() ?? '';
  if (ref.isNotEmpty) return ref;
  return dispute.id != null ? '#${dispute.id}' : '—';
}

/// Client-side search and filters (the API takes none).
List<Dispute> filterDisputes(
  List<Dispute> disputes, {
  String query = '',
  String? status,
  String? priority,
  String? viewerId,
}) {
  final needle = query.trim().toLowerCase();
  return disputes.where((d) {
    if (status != null && d.status != status) return false;
    if (priority != null && d.priority != priority) return false;
    if (needle.isEmpty) return true;
    final haystack = [
      d.refId,
      d.id?.toString(),
      disputeCounterparty(d, viewerId).name,
      d.appointment?.portfolio?.title,
      d.appointment?.bookingId,
      d.comment,
      disputeLabel(d.status),
      d.priority,
    ].whereType<String>().join('\n').toLowerCase();
    return haystack.contains(needle);
  }).toList();
}
