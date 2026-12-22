import 'package:snip_fair/core/domain/entities/seller_details/seller_details.dart';
import 'package:snip_fair/core/utils/app_extensions.dart';

/// Display text for a LOADED stylist profile. A value the backend did not send
/// is shown as unknown ([unknown]) or hidden, never as an invented figure
/// (`N/A`, `0+`, `null - null`).
abstract final class StylistProfileDisplay {
  /// Shown for a statistic the profile does not have.
  static const unknown = '—';

  static const historicalLabel = 'Historical profile';

  static const noLongerBookableNotice =
      'This stylist is no longer accepting bookings.';

  /// The backend's explicit `profile_access: historical` (a customer's limited
  /// profile of a stylist they booked). Never inferred from missing fields.
  static bool isHistorical(SellerDetails? seller) =>
      seller?.profileAccess?.trim().toLowerCase() == 'historical';

  /// Whether a booking may start from this profile: not historical and not
  /// explicitly `bookable: false`. Null (older responses) keeps booking.
  static bool canBook(SellerDetails? seller) =>
      !isHistorical(seller) && (seller?.bookable ?? true);

  /// `6+ years experience` on a historical profile, or null when not returned.
  static String? historicalExperience(SellerDetails seller) {
    final years =
        seller.stylistProfile?.yearsOfExperience ?? seller.yearsOfExperience;
    if (years == null) return null;
    return '$years+ ${years == 1 ? 'year' : 'years'} experience';
  }

  static String name(SellerDetails seller) {
    final name = seller.name?.trim();
    if (name != null && name.isNotEmpty) return name;
    return [seller.firstName, seller.lastName]
        .whereType<String>()
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .join(' ');
  }

  /// Initials for the avatar placeholder; empty when there is no name.
  static String initials(SellerDetails seller) {
    final parts = name(seller).split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    return parts.take(2).map((p) => p[0].toUpperCase()).join();
  }

  /// The location line, or null to hide it.
  static String? location(SellerDetails seller) => _text(seller.country);

  static String servicesCompleted(SellerDetails seller) {
    final count = seller.completedAppointmentsCount;
    return count == null ? unknown : '$count+';
  }

  static String experience(SellerDetails seller) {
    final years =
        seller.stylistProfile?.yearsOfExperience ?? seller.yearsOfExperience;
    if (years == null) return unknown;
    return '$years+ ${years == 1 ? 'year' : 'years'}';
  }

  static String responseTime(SellerDetails seller) =>
      _text(seller.responseTime) ?? unknown;

  /// `R100.00 - R250.00`, a single price when only one end is known, or
  /// `Not listed`.
  static String priceRange(SellerDetails seller) {
    final min = seller.minPrice;
    final max = seller.maxPrice;
    if (min != null && max != null && min != max) {
      return '${min.formatAmount()} - ${max.formatAmount()}';
    }
    final single = min ?? max;
    return single == null ? 'Not listed' : single.formatAmount();
  }

  /// The next-available line, or null to hide it.
  static String? nextAvailable(SellerDetails seller) =>
      _text(seller.nextAvailable);

  static String? _text(String? value) {
    final text = value?.trim();
    return text == null || text.isEmpty || text.toLowerCase() == 'null'
        ? null
        : text;
  }
}
