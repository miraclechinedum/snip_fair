import 'package:auto_route/auto_route.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:iconsax/iconsax.dart';
import 'package:intl/intl.dart';
// ignore: unused_import
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/customer_appointment.dart';
import 'package:snip_fair/core/presentation/theme/app_colors.dart';
import 'package:snip_fair/core/presentation/widgets/app_text.dart';
import 'package:snip_fair/core/presentation/widgets/list_load_error.dart';
import 'package:snip_fair/core/presentation/widgets/verified_badge.dart';
import 'package:snip_fair/core/presentation/widgets/buttons/buttons.dart';
import 'package:snip_fair/core/routing/routes.gr.dart';
import 'package:snip_fair/core/utils/app_extensions.dart';
import 'package:snip_fair/core/utils/app_helper.dart';
import 'package:snip_fair/core/utils/distance_format.dart';
import 'package:snip_fair/features/appointments/customer_appointments/cubit/customer_appointments_cubit.dart';
import 'package:very_good_infinite_list/very_good_infinite_list.dart';

@RoutePage()
class AppointementsMainScreen extends StatelessWidget {
  const AppointementsMainScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          context.read<CustomerAppointmentsCubit>().getCalendarAppointment();
          context.router.push(const CustomerAppointmentsCalendarRoute());
        },
        icon: const Icon(Icons.calendar_month),
        label: const Text('Calendar'),
      ),
      body: BlocBuilder<CustomerAppointmentsCubit, CustomerAppointmentsState>(
        builder: (context, state) {
          final appointments =
              state.appointments.data ?? <CustomerAppointment>[];

          // A failed fetch is an error, never "No Appointments found".
          final failed = state.appointments.hasError;
          void retry() =>
              context.read<CustomerAppointmentsCubit>().getAppointments();

          return Column(
            children: [
              if (state.appointments.isLoading) const LinearProgressIndicator(),
              if (failed && appointments.isNotEmpty)
                ListRefreshFailedBanner(onRetry: retry),
              Expanded(
                child: failed && appointments.isEmpty
                    ? RefreshIndicator(
                        onRefresh: () => context
                            .read<CustomerAppointmentsCubit>()
                            .getAppointments(),
                        child: ListLoadError(
                          title: "Couldn't load your appointments",
                          error: state.appointments.error,
                          onRetry: retry,
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: () async {
                          context
                              .read<CustomerAppointmentsCubit>()
                              .getAppointments();
                        },
                        child: InfiniteList(
                          physics: const AlwaysScrollableScrollPhysics(),
                          emptyBuilder: (context) => const Center(
                            child: Padding(
                              padding: EdgeInsets.symmetric(horizontal: 16),
                              child: AppText(
                                text: 'No Appointments found',
                                fontSize: 16,
                                color: AppColors.grey3,
                              ),
                            ),
                          ),
                          shrinkWrap: true,
                          centerEmpty: true,
                          centerLoading: true,
                          onFetchData: () => context
                              .read<CustomerAppointmentsCubit>()
                              .getAppointments(loadMore: true),
                          hasReachedMax: state.paginationData.hasReachedMax,
                          isLoading: state.appointments.isLoading ||
                              state.paginationData.isLoadingMore,
                          itemBuilder: (context, index) {
                            return AppointmentCard(
                              appointment: appointments[index],
                            );
                          },
                          separatorBuilder: (context, index) =>
                              12.verticalSpace,
                          itemCount: appointments.length,
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class AppointmentCard extends StatelessWidget {
  const AppointmentCard({
    required this.appointment,
    super.key,
  });

  final CustomerAppointment appointment;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: Colors.white,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: () {
                  context.router.push(
                    StylistSellerDetailsRoute(id: stylistUserIdOf(appointment)),
                  );
                },
                child: CircleAvatar(
                  radius: 20,
                  backgroundImage: appointment.stylist?.avatar != null
                      ? CachedNetworkImageProvider(
                          appointment.stylist!.avatar!.completeImagePath(),
                        )
                      : null,
                  child: appointment.stylist?.avatar != null
                      ? null
                      : AppText(
                          text: appointment.stylist?.firstName != null &&
                                  appointment.stylist?.lastName != null
                              ? AppHelper.initialsFromName(
                                  appointment.stylist!.firstName!,
                                  appointment.stylist!.lastName!,
                                )
                              : 'N/A',
                          color: AppColors.grey3,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                ),
              ),
              8.horizontalSpace,
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    context.router.push(
                      StylistSellerDetailsRoute(id: stylistUserIdOf(appointment)),
                    );
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppText(
                        text:
                            appointment.stylist?.stylistProfile?.businessName ??
                                '',
                        fontWeight: FontWeight.w600,
                      ),
                      Row(
                        children: [
                          Flexible(
                            child: AppText(
                              text: appointment.stylist?.name ?? '',
                              color: AppColors.primaryColor,
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          ),
                          4.horizontalSpace,
                          VerifiedBadge(
                            size: 14,
                            verified:
                                appointment.counterpartyIdentityVerified ??
                                    appointment.stylist?.identityVerified,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              12.horizontalSpace,
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(23),
                  color: appointment.status.toStatusColor().withOpacity(0.1),
                ),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                child: AppText(
                  text: appointment.cardPayment?.statusLabel ??
                      appointment.status?.toStatusText() ??
                      '',
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: appointment.status.toStatusColor(),
                ),
              ),
            ],
          ),
          12.verticalSpace,
          AppText(
            text: appointment.portfolio?.title ?? '',
            fontWeight: FontWeight.w600,
          ),
          if (customerAppointmentLocation(appointment) case final where?)
            Row(
              children: [
                const Icon(
                  Iconsax.location,
                  size: 15,
                  color: AppColors.grey3,
                ),
                4.horizontalSpace,
                Expanded(
                  child: AppText(
                    text: where,
                    fontSize: 12,
                    color: AppColors.grey3,
                  ),
                ),
              ],
            ),
          Row(
            children: [
              const Icon(
                Iconsax.calendar,
                size: 15,
                color: AppColors.grey3,
              ),
              4.horizontalSpace,
              Expanded(
                child: AppText(
                  text: _formatAppointmentDate(appointment.appointmentDate),
                  fontSize: 12,
                  color: AppColors.grey3,
                ),
              ),
            ],
          ),
          Row(
            children: [
              const Icon(
                Iconsax.clock,
                size: 15,
                color: AppColors.grey3,
              ),
              4.horizontalSpace,
              AppText(
                text: _formatAppointmentTime(appointment.appointmentTime),
                fontSize: 12,
                color: AppColors.grey3,
              ),
            ],
          ),
          12.verticalSpace,
          AppText(
            text: appointment.portfolio?.price != null
                ? appointment.portfolio!.price!.formatAmount()
                : 'Price not available',
            fontWeight: FontWeight.w600,
            color: AppColors.primaryColor,
          ),
          12.verticalSpace,
          SizedBox(
            height: 40,
            child: CustomButton(
              title: 'View Details',
              icon: const Icon(Iconsax.document),
              onPressed: () {
                context.pushRoute(
                  UpdateCreateAppointmentRoute(
                    appointmentId: appointment.id.toString(),
                  ),
                );
              },
              background: AppColors.grey1,
              textColor: AppColors.black,
              gradient: null,
              isOutline: true,
            ),
          ),
          // 8.verticalSpace,
          // if (appointment.status?.isPendingStatus ?? false)
          //   SizedBox(
          //     height: 40,
          //     child: CustomButton(
          //       title: 'Cancel',
          //       onPressed: () {},
          //       textColor: AppColors.primaryColor,
          //       gradient: null,
          //       isOutline: true,
          //     ),
          //   ),
        ],
      ),
    );
  }
}

/// Formats an appointment date such as `2026-10-13` as
/// `13 Oct 2026 (in 8 days)`. The bracketed part describes the appointment's
/// calendar date relative to today, not when it was booked. Falls back to the
/// raw value when it cannot be parsed.
String _formatAppointmentDate(String? raw) {
  if (raw == null || raw.isEmpty) return '';
  final parsed = DateTime.tryParse(raw);
  if (parsed == null) return raw;
  final date = DateTime(parsed.year, parsed.month, parsed.day);
  final formatted = DateFormat('d MMM yyyy').format(date);
  return '$formatted (${_relativeAppointmentDay(date)})';
}

/// Calendar-day distance from today: Today / Tomorrow / Yesterday, then
/// days, weeks, whole calendar months, and years.
String _relativeAppointmentDay(DateTime date) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  // UTC dates so a daylight-saving shift can't skew the day count.
  final days = DateTime.utc(date.year, date.month, date.day)
      .difference(DateTime.utc(today.year, today.month, today.day))
      .inDays;
  if (days == 0) return 'Today';
  if (days == 1) return 'Tomorrow';
  if (days == -1) return 'Yesterday';

  final isFuture = days > 0;
  final earlier = isFuture ? today : date;
  final later = isFuture ? date : today;
  var months = (later.year - earlier.year) * 12 + (later.month - earlier.month);
  if (later.day < earlier.day) months--;

  final String span;
  if (days.abs() < 14) {
    span = _plural(days.abs(), 'day');
  } else if (months < 1) {
    span = _plural(days.abs() ~/ 7, 'week');
  } else if (months < 12) {
    span = _plural(months, 'month');
  } else {
    span = _plural(months ~/ 12, 'year');
  }
  return isFuture ? 'in $span' : '$span ago';
}

String _plural(int count, String unit) =>
    '$count ${count == 1 ? unit : '${unit}s'}';

/// Drops the seconds from a 24-hour time such as `14:51:00` -> `14:51`.
/// Falls back to the raw value when it is not in that shape.
String _formatAppointmentTime(String? raw) {
  if (raw == null || raw.isEmpty) return '';
  final match =
      RegExp(r'^(\d{1,2}):(\d{2})(:\d{2}(\.\d+)?)?$').firstMatch(raw.trim());
  if (match == null) return raw;
  return '${match.group(1)!.padLeft(2, '0')}:${match.group(2)}';
}

/// Where a customer's booking is, for the list: the stylist's distance when
/// known, else the booking address the customer entered (`service_notes`),
/// else nothing. (The stylist's `country` is no longer sent with
/// appointments; never show "null".)
String? customerAppointmentLocation(CustomerAppointment appointment) {
  final distance = formatDistanceAway(appointment.distanceFromStylist);
  if (distance != null) return distance;
  final address = appointment.serviceNotes?.trim() ?? '';
  if (address.isEmpty || address.toLowerCase() == 'null') return null;
  return address;
}

/// The stylist's user id for [appointment]: `stylist_id`, else the loaded
/// stylist's `id` (the same user; both are what the profile endpoint expects).
String? stylistUserIdOf(CustomerAppointment appointment) {
  final id = appointment.stylistId?.trim();
  if (id != null && id.isNotEmpty) return id;
  return appointment.stylist?.id?.toString();
}
