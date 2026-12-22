import 'package:equatable/equatable.dart';

/// Reviews written ABOUT a customer by stylists, and the stylist's
/// booking-scoped view of that customer (`GET /stylist/appointment/{id}/
/// customer-profile`). Reviews a customer wrote about stylists are a different
/// collection ([WrittenStylistReview]) and are never part of these models.
///
/// Parsing is tolerant: a missing or malformed field becomes null/empty, never
/// a crash.

Map<String, dynamic>? _map(Object? v) =>
    v is Map ? v.map((k, val) => MapEntry('$k', val)) : null;

int? _int(Object? v) => switch (v) {
      final int i => i,
      final num n => n.toInt(),
      final String s => int.tryParse(s),
      _ => null,
    };

double? _double(Object? v) => switch (v) {
      final num n => n.toDouble(),
      final String s => double.tryParse(s),
      _ => null,
    };

String? _string(Object? v) {
  if (v == null) return null;
  final s = '$v'.trim();
  return s.isEmpty ? null : s;
}

DateTime? _date(Object? v) {
  final s = _string(v);
  return s == null ? null : DateTime.tryParse(s);
}

/// The categories stylists rate a customer on.
abstract final class CustomerRatingCategory {
  static const respectfulness = 'respectfulness';
  static const punctuality = 'punctuality';
  static const communication = 'communication';
  static const overall = 'overall';

  static const all = [respectfulness, punctuality, communication, overall];

  static String label(String key) => switch (key) {
        respectfulness => 'Respectfulness',
        punctuality => 'Punctuality',
        communication => 'Communication',
        overall => 'Overall experience',
        _ => key,
      };
}

class CustomerRatingSummary extends Equatable {
  const CustomerRatingSummary({
    required this.average,
    required this.count,
    this.categories = const {},
  });

  factory CustomerRatingSummary.fromJson(Object? raw) {
    final json = _map(raw) ?? const {};
    final categories = _map(json['categories']) ?? const {};
    return CustomerRatingSummary(
      average: _double(json['average']),
      count: _int(json['count']) ?? 0,
      categories: {
        for (final key in CustomerRatingCategory.all)
          if (_double(categories[key]) != null) key: _double(categories[key])!,
      },
    );
  }

  static const empty = CustomerRatingSummary(average: null, count: 0);

  /// Null when there are no reviews.
  final double? average;
  final int count;
  final Map<String, double> categories;

  @override
  List<Object?> get props => [average, count, categories];
}

/// One review a stylist wrote about the customer. The reviewer is never
/// identified (always [reviewerLabel], e.g. "Verified stylist").
class CustomerReviewItem extends Equatable {
  const CustomerReviewItem({
    required this.rating,
    this.id,
    this.categories = const {},
    this.comment,
    this.reviewedAt,
    this.verifiedBooking = false,
    this.reviewerLabel = 'Verified stylist',
  });

  static CustomerReviewItem? tryParse(Object? raw) {
    final json = _map(raw);
    final rating = _int(json?['rating']);
    if (json == null || rating == null) return null;
    final categories = _map(json['categories']) ?? const {};
    return CustomerReviewItem(
      id: _int(json['id']),
      rating: rating,
      categories: {
        for (final key in CustomerRatingCategory.all)
          if (_int(categories[key]) != null) key: _int(categories[key])!,
      },
      comment: _string(json['comment']),
      reviewedAt: _date(json['reviewed_at']),
      verifiedBooking: json['verified_booking'] == true,
      reviewerLabel: _string(json['reviewer_label']) ?? 'Verified stylist',
    );
  }

  /// Present only in the customer's own list (needed to report a review).
  final int? id;
  final int rating;
  final Map<String, int> categories;
  final String? comment;
  final DateTime? reviewedAt;
  final bool verifiedBooking;
  final String reviewerLabel;

  @override
  List<Object?> get props =>
      [id, rating, categories, comment, reviewedAt, verifiedBooking];
}

class CustomerReviewPage extends Equatable {
  const CustomerReviewPage({
    required this.items,
    this.page = 1,
    this.hasMore = false,
  });

  factory CustomerReviewPage.fromJson(Object? raw) {
    final json = _map(raw) ?? const {};
    final data = json['data'];
    return CustomerReviewPage(
      items: data is List
          ? data
              .map(CustomerReviewItem.tryParse)
              .whereType<CustomerReviewItem>()
              .toList()
          : const [],
      page: _int(json['page']) ?? 1,
      hasMore: json['has_more'] == true,
    );
  }

  final List<CustomerReviewItem> items;
  final int page;
  final bool hasMore;

  @override
  List<Object?> get props => [items, page, hasMore];
}

/// Objective history from records only. Stylist and platform cancellations
/// are listed apart and never count against the customer; no-shows are not
/// recorded by the platform ([noShowsTracked] false, [verifiedNoShows] null).
class CustomerBookingHistory extends Equatable {
  const CustomerBookingHistory({
    this.completed = 0,
    this.customerCancellations = 0,
    this.stylistCancellations = 0,
    this.platformCancellations = 0,
    this.unattributedCancellations = 0,
    this.verifiedNoShows,
    this.noShowsTracked = false,
  });

  factory CustomerBookingHistory.fromJson(Object? raw) {
    final json = _map(raw) ?? const {};
    return CustomerBookingHistory(
      completed: _int(json['completed']) ?? 0,
      customerCancellations: _int(json['customer_cancellations']) ?? 0,
      stylistCancellations: _int(json['stylist_cancellations']) ?? 0,
      platformCancellations: _int(json['platform_cancellations']) ?? 0,
      unattributedCancellations: _int(json['unattributed_cancellations']) ?? 0,
      verifiedNoShows: _int(json['verified_no_shows']),
      noShowsTracked: json['no_shows_tracked'] == true,
    );
  }

  final int completed;
  final int customerCancellations;
  final int stylistCancellations;
  final int platformCancellations;
  final int unattributedCancellations;
  final int? verifiedNoShows;
  final bool noShowsTracked;

  @override
  List<Object?> get props => [
        completed,
        customerCancellations,
        stylistCancellations,
        platformCancellations,
        unattributedCancellations,
        verifiedNoShows,
        noShowsTracked,
      ];
}

/// This booking's own details, as the stylist may see them.
class CustomerProfileBooking extends Equatable {
  const CustomerProfileBooking({
    this.id,
    this.status,
    this.service,
    this.category,
    this.date,
    this.time,
    this.duration,
    this.notes,
    this.address,
    this.addressNote,
  });

  factory CustomerProfileBooking.fromJson(Object? raw) {
    final json = _map(raw) ?? const {};
    return CustomerProfileBooking(
      id: _int(json['id']),
      status: _string(json['status']),
      service: _string(json['service']),
      category: _string(json['category']),
      date: _string(json['date']),
      time: _string(json['time']),
      duration: _string(json['duration']),
      notes: _string(json['notes']),
      address: _string(json['address']),
      addressNote: _string(json['address_note']),
    );
  }

  final int? id;
  final String? status;
  final String? service;
  final String? category;
  final String? date;
  final String? time;
  final String? duration;
  final String? notes;

  /// Only once the stylist may see it (accepted bookings); else null with
  /// [addressNote].
  final String? address;
  final String? addressNote;

  @override
  List<Object?> get props =>
      [id, status, service, category, date, time, duration, notes, address];
}

class StylistCustomerProfile extends Equatable {
  const StylistCustomerProfile({
    required this.displayName,
    required this.ratingSummary,
    required this.reviews,
    required this.history,
    required this.booking,
    this.avatar,
    this.memberSince,
    this.identityVerified = false,
    this.accessEndsAt,
  });

  /// Null when the response is not a customer profile.
  static StylistCustomerProfile? tryParse(Object? raw) {
    final root = _map(raw);
    final json = _map(root?['data']) ?? root;
    final customer = _map(json?['customer']);
    if (json == null || customer == null) return null;
    return StylistCustomerProfile(
      displayName: _string(customer['display_name']) ?? 'Customer',
      avatar: _string(customer['avatar']),
      memberSince: _string(customer['member_since']),
      identityVerified: customer['identity_verified'] == true,
      ratingSummary: CustomerRatingSummary.fromJson(json['rating_summary']),
      reviews: CustomerReviewPage.fromJson(json['reviews']),
      history: CustomerBookingHistory.fromJson(json['booking_history']),
      booking: CustomerProfileBooking.fromJson(json['current_booking']),
      accessEndsAt: _date(json['access_ends_at']),
    );
  }

  final String displayName;
  final String? avatar;

  /// `YYYY-MM`.
  final String? memberSince;
  final bool identityVerified;
  final CustomerRatingSummary ratingSummary;
  final CustomerReviewPage reviews;
  final CustomerBookingHistory history;
  final CustomerProfileBooking booking;
  final DateTime? accessEndsAt;

  @override
  List<Object?> get props => [
        displayName,
        avatar,
        memberSince,
        identityVerified,
        ratingSummary,
        reviews,
        history,
        booking,
        accessEndsAt,
      ];
}

/// `GET /customer/reviews/received`: what stylists wrote about me.
class ReceivedCustomerReviews extends Equatable {
  const ReceivedCustomerReviews({required this.summary, required this.reviews});

  factory ReceivedCustomerReviews.fromJson(Object? raw) {
    final root = _map(raw) ?? const {};
    final json = _map(root['data']) ?? root;
    return ReceivedCustomerReviews(
      summary: CustomerRatingSummary.fromJson(json['rating_summary']),
      reviews: CustomerReviewPage.fromJson(json['reviews']),
    );
  }

  final CustomerRatingSummary summary;
  final CustomerReviewPage reviews;

  @override
  List<Object?> get props => [summary, reviews];
}

/// One review I (a customer) wrote about a stylist.
class WrittenStylistReview extends Equatable {
  const WrittenStylistReview({
    required this.rating,
    this.id,
    this.appointmentId,
    this.comment,
    this.stylistName,
    this.businessName,
    this.service,
    this.reviewedAt,
    this.published = true,
    this.visibleFrom,
  });

  static WrittenStylistReview? tryParse(Object? raw) {
    final json = _map(raw);
    final rating = _int(json?['rating']);
    if (json == null || rating == null) return null;
    return WrittenStylistReview(
      id: _int(json['id']),
      appointmentId: _int(json['appointment_id']),
      rating: rating,
      comment: _string(json['comment']),
      stylistName: _string(json['stylist_name']),
      businessName: _string(json['business_name']),
      service: _string(json['service']),
      reviewedAt: _date(json['reviewed_at']),
      published: json['published'] != false,
      visibleFrom: _date(json['visible_from']),
    );
  }

  final int? id;
  final int? appointmentId;
  final int rating;
  final String? comment;
  final String? stylistName;
  final String? businessName;
  final String? service;
  final DateTime? reviewedAt;

  /// False while it waits for the stylist's review or the review window.
  final bool published;
  final DateTime? visibleFrom;

  @override
  List<Object?> get props => [id, rating, comment, published, visibleFrom];
}

/// `GET /customer/reviews/written`.
class WrittenStylistReviewPage extends Equatable {
  const WrittenStylistReviewPage({required this.items, this.hasMore = false});

  factory WrittenStylistReviewPage.fromJson(Object? raw) {
    final root = _map(raw) ?? const {};
    final json = _map(root['data']) ?? root;
    final reviews = _map(json['reviews']) ?? const {};
    final data = reviews['data'];
    return WrittenStylistReviewPage(
      items: data is List
          ? data
              .map(WrittenStylistReview.tryParse)
              .whereType<WrittenStylistReview>()
              .toList()
          : const [],
      hasMore: reviews['has_more'] == true,
    );
  }

  final List<WrittenStylistReview> items;
  final bool hasMore;

  @override
  List<Object?> get props => [items, hasMore];
}

/// The ratings a stylist gives a customer (each 1-5).
class StylistCustomerReviewInput {
  const StylistCustomerReviewInput({
    required this.overall,
    required this.respectfulness,
    required this.punctuality,
    required this.communication,
    this.comment,
  });

  final int overall;
  final int respectfulness;
  final int punctuality;
  final int communication;
  final String? comment;

  Map<String, dynamic> toJson() => {
        'rating': overall,
        'respectfulness': respectfulness,
        'punctuality': punctuality,
        'communication': communication,
        if (comment != null && comment!.trim().isNotEmpty)
          'comment': comment!.trim(),
      };
}
