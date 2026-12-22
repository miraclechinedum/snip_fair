import 'package:flutter/material.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/utils/utils.dart';
import 'package:snip_fair/features/customer_reviews/views/chat_customer_profile_screen.dart';
import 'package:snip_fair/features/customer_reviews/views/stylist_customer_profile_screen.dart';
import 'package:snip_fair/features/customer_reviews/widgets/review_customer_sheet.dart';

/// Stylist-side two-way review entry points, shared by the appointment list
/// cards, the appointment details screen and the chats.
///
/// Callers decide WHEN to offer these from the booking's
/// `lifecycle.available_actions` (`view_customer_profile`, `review_customer`);
/// the backend authorizes every request again, so nothing here widens access.
abstract final class CustomerReviewActions {
  /// Opens the existing Customer Profile screen for this booking's customer.
  static Future<void> openCustomerProfile(
    BuildContext context, {
    required String appointmentId,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StylistCustomerProfileScreen(
          appointmentId: appointmentId,
        ),
      ),
    );
  }

  /// Opens the same Customer Profile screen from a chat with [customerId],
  /// through the stylist's booking with them (see
  /// [ChatCustomerProfileScreen]); the backend still decides access.
  static Future<void> openCustomerProfileFromChat(
    BuildContext context, {
    required String customerId,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatCustomerProfileScreen(customerId: customerId),
      ),
    );
  }

  /// The stylist reviews this booking's customer. Returns true when a review
  /// was submitted (the caller then refreshes its booking data).
  static Future<bool> reviewCustomer(
    BuildContext context, {
    required String appointmentId,
  }) async {
    final repository = getIt<AppointmentRepository>();
    final done = await AppHelper.showCustomModalBottomSheet<bool>(
      context: context,
      isDarkMode: false,
      modal: ReviewCustomerSheet(
        onSubmit: (input) async {
          final result =
              await repository.reviewCustomerAsStylist(appointmentId, input);
          return result.when(
            success: (_) => null,
            failure: (error) => DomainError.from(
              error,
              fallback: 'Your review could not be submitted. Please try again.',
            ).message,
          );
        },
      ),
    );
    if (done != true || !context.mounted) return false;
    AppHelper.showSnackBar(
      context,
      message: 'Review submitted. It is shared when your customer has '
          'reviewed you too, or after 14 days.',
    );
    return true;
  }
}
