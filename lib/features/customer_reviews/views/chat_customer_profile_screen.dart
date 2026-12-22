import 'package:flutter/material.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/domain/entities/apointment/appointment.dart';
import 'package:snip_fair/core/domain/entities/appointment_lifecycle/appointment_lifecycle.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/theme/app_colors.dart';
import 'package:snip_fair/core/presentation/widgets/app_text.dart';
import 'package:snip_fair/features/customer_reviews/views/stylist_customer_profile_screen.dart';
import 'package:snip_fair/features/customer_reviews/widgets/review_widgets.dart';

/// Shown when this stylist has no booking at all with the customer: the
/// profile is only ever reachable through one of the stylist's bookings.
const noBookingForCustomerProfileMessage =
    "You can view this customer's profile while you have an active booking "
    'with them.';

/// How many pages of this customer's bookings to look through (newest
/// first); an eligible booking is a recent one, so this is generous.
const _maxBookingPages = 4;
const _bookingPageSize = 50;

/// The booking to open this customer's profile through, from the stylist's
/// own bookings with them (`GET /stylist/appointment/list?customer_id=`):
///  - the newest booking for which the backend OFFERS `view_customer_profile`;
///  - otherwise their newest booking, so the profile endpoint answers with its
///    own refusal (e.g. "only available while this booking is active");
///  - `null` when there is no booking with them at all.
/// The profile endpoint authorizes again whatever is chosen here: chatting
/// with someone never grants access to their profile.
Future<ApiResult<String?>> findCustomerProfileBooking(
  AppointmentRepository repository,
  String customerId,
) async {
  String? newest;
  String? cursor;
  final seen = <String>{};
  for (var page = 0; page < _maxBookingPages; page++) {
    final result = await repository.getStylistAppointments(
      customerId: customerId,
      perPage: _bookingPageSize,
      page: cursor,
    );
    switch (result) {
      case Failure(:final error):
        return ApiResult.failure(error: error);
      case Success(:final data):
        for (final booking in data.data ?? const <StylistAppointment>[]) {
          final id = booking.id;
          final bookedBy = booking.customer?.id;
          // The list is filtered server-side; never use another customer's
          // booking if a row ever disagrees.
          if (id == null ||
              (bookedBy != null && bookedBy.toString() != customerId)) {
            continue;
          }
          newest ??= id.toString();
          if (lifecycleAllows(
            booking.lifecycle,
            AppointmentAction.viewCustomerProfile,
          )) {
            return ApiResult.success(data: id.toString());
          }
        }
        final next = data.nextCursor;
        if (next == null || next.isEmpty || !seen.add(next)) {
          return ApiResult.success(data: newest);
        }
        cursor = next;
    }
  }
  return ApiResult.success(data: newest);
}

/// "Customer profile" opened from a chat with a customer. Conversations are
/// not tied to a booking, so this first finds the stylist's booking with the
/// customer ([findCustomerProfileBooking]), then shows the existing
/// [StylistCustomerProfileScreen] for it: the same screen, endpoint and
/// booking-scoped authorization as from an appointment.
class ChatCustomerProfileScreen extends StatefulWidget {
  const ChatCustomerProfileScreen({
    required this.customerId,
    this.repository,
    super.key,
  });

  final String customerId;

  /// For tests; the app's repository otherwise.
  final AppointmentRepository? repository;

  @override
  State<ChatCustomerProfileScreen> createState() =>
      _ChatCustomerProfileScreenState();
}

class _ChatCustomerProfileScreenState extends State<ChatCustomerProfileScreen> {
  late final AppointmentRepository _repository =
      widget.repository ?? getIt<AppointmentRepository>();

  bool _loading = true;
  String? _appointmentId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _find();
  }

  Future<void> _find() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final result =
        await findCustomerProfileBooking(_repository, widget.customerId);
    if (!mounted) return;
    setState(() {
      _loading = false;
      switch (result) {
        case Success(:final data):
          _appointmentId = data;
          _error = data == null ? noBookingForCustomerProfileMessage : null;
        case Failure(:final error):
          _error = DomainError.from(
            error,
            fallback: "We couldn't load this profile. Please try again.",
          ).message;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final appointmentId = _appointmentId;
    if (!_loading && appointmentId != null) {
      return StylistCustomerProfileScreen(
        appointmentId: appointmentId,
        repository: widget.repository,
      );
    }
    return Scaffold(
      backgroundColor: AppColors.grey5,
      appBar: AppBar(
        backgroundColor: AppColors.grey5,
        surfaceTintColor: Colors.transparent,
        title: const AppText(
          text: 'Customer profile',
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(
                key: Key('chat-customer-profile-loading'),
              ),
            )
          : ReviewsLoadError(
              key: const Key('chat-customer-profile-unavailable'),
              message: _error!,
              onRetry: _find,
            ),
    );
  }
}
