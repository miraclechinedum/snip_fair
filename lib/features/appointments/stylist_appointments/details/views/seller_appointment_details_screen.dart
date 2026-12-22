import 'package:flutter/material.dart';
import 'package:auto_route/auto_route.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:iconsax/iconsax.dart';
import 'package:snip_fair/features/account/face_verification/views/face_verification_required_dialog.dart';
import 'package:snip_fair/features/customer_reviews/customer_review_actions.dart';
import 'package:snip_fair/features/safety/widgets/appointment_messaging_section.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/utils/utils.dart';
import 'package:snip_fair/core/routing/routes.gr.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:snip_fair/core/presentation/widgets/dialogs.dart';
import 'package:snip_fair/core/presentation/theme/app_colors.dart';
import 'package:snip_fair/core/presentation/widgets/app_text.dart';
import 'package:snip_fair/core/presentation/widgets/modal_pill.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/domain/entities/appointment_lifecycle/appointment_lifecycle.dart';
import 'package:snip_fair/core/presentation/widgets/verified_badge.dart';
import 'package:snip_fair/features/appointments/lifecycle/cubit/appointment_lifecycle_cubit.dart';
import 'package:snip_fair/features/appointments/lifecycle/widgets/lifecycle_common.dart';
import 'package:snip_fair/features/appointments/lifecycle/widgets/stylist_lifecycle_section.dart';
import 'package:snip_fair/features/safety/widgets/appointment_safety_panel.dart';
import 'package:snip_fair/core/presentation/widgets/custom_appbar.dart';
import 'package:snip_fair/core/presentation/widgets/custom_text_field.dart';
import 'package:snip_fair/core/presentation/widgets/buttons/custom_button.dart';
import 'package:snip_fair/features/conversations/cubit/conversations_cubit.dart';
import 'package:snip_fair/features/stylists/onboard/views/seller_business_id_verify.dart';
import 'package:snip_fair/features/appointments/stylist_appointments/cubit/seller_appoint_mgt_cubit.dart';
import 'package:snip_fair/features/conversations/conversation/widgets/payment_request_form_bottom_sheet.dart';
import 'package:snip_fair/features/appointments/update_create_appointment/views/update_create_appointment_screen.dart';
import 'package:snip_fair/features/appointments/stylist_appointments/details/cubit/seller_appointment_details_cubit.dart';

@RoutePage()
class SellerAppointmentDetailsScreen extends StatelessWidget implements AutoRouteWrapper {
  const SellerAppointmentDetailsScreen({
    required this.appointmentId,
    super.key,
  });

  final String? appointmentId;

  void _navigateToConversation(BuildContext context, String customerId) {
    context.read<ConversationsCubit>().startConversation(customerId).then((conversation) {
      if (!context.mounted || conversation == null) return;
      context.router.push(ConversationListRoute(chatConversation: conversation));
    });
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SellerAppointmentDetailsCubit>();
    return Scaffold(
      appBar: const CustomAppBar(
        title: 'Appointment Details',
      ),
      body: BlocListener<SellerAppointmentDetailsCubit, SellerAppointmentDetailsState>(
        listenWhen: (previous, current) =>
            previous.updateAppointmentState != current.updateAppointmentState,
        listener: (context, state) {
          if (state.updateAppointmentState.hasError) {
            final error = DomainError.from(
              state.updateAppointmentState.error,
              fallback: 'Something went wrong, please try again.',
            );
            // Accepting needs a passed face check: guide, then accept again.
            if (error.kind == DomainErrorKind.faceVerificationRequired) {
              showFaceVerificationRequiredDialog(
                context,
                action: FaceRequiredAction.accept,
              );
              return;
            }
            AppHelper.showAppDialog<void>(
              context,
              OnFailDialogContent(
                // One mapping for every domain refusal (STYLIST_NOT_ELIGIBLE,
                // LEGACY_CODE_LOCKED, SAFETY_HOLD, ...).
                subtext: DomainError.from(
                  state.updateAppointmentState.error,
                  fallback: 'Something went wrong, please try again.',
                ).message,
                onDoneCallback: (_) {},
              ),
            );
          }

          if (state.updateAppointmentState.hasSuccess) {
            context.read<SellerAppointMgtCubit>().getAppointments();
          }
        },
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: () async {
              await cubit.getAppointmentDetails(appointmentId!);
            },
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: BlocBuilder<SellerAppointmentDetailsCubit, SellerAppointmentDetailsState>(
                builder: (context, state) {
                  if (state.fetchAppointmentDetailsState.isLoading) {
                    return const Center(
                      child: CircularProgressIndicator(),
                    );
                  } else if (state.fetchAppointmentDetailsState.hasError) {
                    // A readable message and a retry, never the raw exception.
                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(height: 48),
                          Text(
                            DomainError.from(
                              state.fetchAppointmentDetailsState.error,
                              fallback: "We couldn't load this appointment. "
                                  'Check your connection and try again.',
                            ).message,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                          TextButton(
                            onPressed: () =>
                                cubit.getAppointmentDetails(appointmentId!),
                            child: const Text('Try again'),
                          ),
                        ],
                      ),
                    );
                  } else if (state.fetchAppointmentDetailsState.data == null) {
                    return const Center(
                      child: Text('No appointment details available.'),
                    );
                  }

                  final appointment = state.fetchAppointmentDetailsState.data!;
                  final lifecycle = appointment.lifecycle;
                  final status = appointment.status;
                  // Actions come strictly from lifecycle.available_actions
                  // (the backend's status AND time policy). Without that
                  // block nothing is offered: never decided from status.
                  bool allows(String action) =>
                      lifecycleAllows(lifecycle, action);

                  return Column(
                    children: [
                      if (state.updateAppointmentState.isLoading) ...[
                        const LinearProgressIndicator(),
                        16.verticalSpace,
                      ],
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const AppText(
                              text: 'Appointment Details',
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                            const Divider(),
                            12.verticalSpace,
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const AppText(
                                  text: 'Order Time: ',
                                  fontWeight: FontWeight.w600,
                                ),
                                80.horizontalSpace,
                                Expanded(
                                  child: AppText(
                                    text: appointment.createdAt.toShortDateString(),
                                    textAlign: TextAlign.end,
                                  ),
                                ),
                              ],
                            ),
                            8.verticalSpace,
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const AppText(
                                  text: 'Booking ID: ',
                                  fontWeight: FontWeight.w600,
                                ),
                                16.horizontalSpace,
                                // Full id: wraps when narrow,
                                // selectable and copyable.
                                Expanded(
                                  child: Row(
                                    key: const Key('booking-id-row'),
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Flexible(
                                        child: SelectableText(
                                          appointment.bookingId?.toString() ?? 'N/A',
                                          key: const Key('booking-id-text'),
                                          textAlign: TextAlign.end,
                                        ),
                                      ),
                                      4.horizontalSpace,
                                      GestureDetector(
                                        key: const Key('booking-id-copy'),
                                        onTap: () {
                                          AppHelper.copyToClipboard(
                                            context,
                                            appointment.bookingId?.toString() ?? 'N/A',
                                          );
                                        },
                                        child: const Icon(
                                          Icons.copy,
                                          size: 16,
                                          color: Colors.blue,
                                          semanticLabel: 'Copy booking ID',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            16.verticalSpace,
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                GestureDetector(
                                  onTap: () {
                                    AppHelper.showImagePreview(
                                      context,
                                      imageUrl: appointment.customer?.avatar
                                          ?.toString()
                                          .completeImagePath(),
                                    );
                                  },
                                  child: CircleAvatar(
                                    radius: 20,
                                    backgroundImage: appointment.customer?.avatar != null
                                        ? CachedNetworkImageProvider(
                                            appointment.customer!.avatar!
                                                .toString()
                                                .completeImagePath(),
                                          )
                                        : null,
                                    child: appointment.customer?.avatar != null
                                        ? null
                                        : AppText(
                                            text: appointment.customer?.firstName != null &&
                                                    appointment.customer?.lastName != null
                                                ? AppHelper.initialsFromName(
                                                    appointment.customer!.firstName!,
                                                    appointment.customer!.lastName!,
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
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: AppText(
                                              text:
                                                  appointment.customer?.name ??
                                                      '',
                                              color: AppColors.primaryColor,
                                              fontWeight: FontWeight.w600,
                                              fontSize: 12,
                                            ),
                                          ),
                                          4.horizontalSpace,
                                          VerifiedBadge(
                                            verified: appointment
                                                    .counterpartyIdentityVerified ??
                                                appointment
                                                    .customer?.identityVerified,
                                            size: 14,
                                          ),
                                        ],
                                      ),
                                      const AppText(
                                        text: 'Customer',
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ],
                                  ),
                                ),
                                12.horizontalSpace,
                                // Narrow: the status wraps, the
                                // name keeps its place.
                                Flexible(
                                  child: Container(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(23),
                                      color: appointment.status?.toStatusColor().withOpacity(0.1),
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    child: AppText(
                                      text: appointment.status
                                          .toStylistStatusText(),
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: appointment.status.toStatusColor(),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            12.verticalSpace,
                            // Two-way reviews: offered by the backend for THIS
                            // booking only (status and time); never a search.
                            if (allows(AppointmentAction.viewCustomerProfile) ||
                                allows(AppointmentAction.reviewCustomer))
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  if (allows(
                                    AppointmentAction.viewCustomerProfile,
                                  ))
                                    OutlinedButton.icon(
                                      key: const Key('view-customer-profile'),
                                      icon: const Icon(
                                        Iconsax.profile_circle,
                                        size: 18,
                                      ),
                                      label: const Text(
                                        'View Customer Profile',
                                      ),
                                      onPressed: () =>
                                          CustomerReviewActions
                                              .openCustomerProfile(
                                        context,
                                        appointmentId: appointmentId!,
                                      ),
                                    ),
                                  if (allows(AppointmentAction.reviewCustomer))
                                    OutlinedButton.icon(
                                      key: const Key('review-customer'),
                                      icon: const Icon(Iconsax.star, size: 18),
                                      label: const Text('Review customer'),
                                      onPressed: () =>
                                          _reviewCustomer(context, cubit),
                                    ),
                                ],
                              ),
                          ],
                        ),
                      ),
                      16.verticalSpace,
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const AppText(
                              text: 'Service & Pricing',
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                            const Divider(),
                            12.verticalSpace,
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                AppText(
                                  text: appointment.portfolio?.title != null
                                      ? appointment.portfolio!.title!
                                      : 'Service Title: ',
                                  fontWeight: FontWeight.w600,
                                ),
                                40.horizontalSpace,
                                Expanded(
                                  child: AppText(
                                    text: appointment.portfolio?.price?.formatAmount() ?? 'N/A',
                                    textAlign: TextAlign.end,
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                            8.verticalSpace,
                          ],
                        ),
                      ),
                      16.verticalSpace,
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const AppText(
                              text: 'Appointment Date & Time',
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                            const Divider(),
                            12.verticalSpace,
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const AppText(
                                  text: 'Date: ',
                                  fontWeight: FontWeight.w600,
                                ),
                                100.horizontalSpace,
                                Expanded(
                                  child: AppText(
                                    text: appointment.appointmentDate ?? 'N/A',
                                    textAlign: TextAlign.end,
                                    color: AppColors.black,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                            8.verticalSpace,
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const AppText(
                                  text: 'Time: ',
                                  fontWeight: FontWeight.w600,
                                ),
                                100.horizontalSpace,
                                Expanded(
                                  child: AppText(
                                    text: _formatTime(
                                        context, appointment.appointmentTime),
                                    textAlign: TextAlign.end,
                                    color: AppColors.black,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                            8.verticalSpace,
                          ],
                        ),
                      ),
                      16.verticalSpace,
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const AppText(
                              text: 'Appointment notes',
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                            const Divider(),
                            12.verticalSpace,
                            AppText(
                              text: appointment.extra != null
                                  ? appointment.extra!.toString()
                                  : 'No notes available',
                            ),
                            8.verticalSpace,
                          ],
                        ),
                      ),
                      16.verticalSpace,
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          color: state.fetchAppointmentDetailsState.data!.status
                              .toStatusColor()
                              .withOpacity(0.1),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                        child: Center(
                          child: AppText(
                            text: state
                                .fetchAppointmentDetailsState.data!.status
                                .toStylistStatusText(),
                            fontWeight: FontWeight.w600,
                            color: state.fetchAppointmentDetailsState.data!.status.toStatusColor(),
                          ),
                        ),
                      ),
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const AppText(
                              text: 'Appointment Actions',
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                            const Divider(),
                            12.verticalSpace,
                            if (allows(AppointmentAction.approve)) ...[
                              CustomButton(
                                title: 'Accept Appointment',
                                isLoading:
                                    state.updateAppointmentState.isLoading,
                                onPressed: state
                                        .updateAppointmentState.isLoading
                                    ? null
                                    : () async {
                                        // A double tap must not open two
                                        // dialogs or send two verdicts.
                                        if (!cubit.beginDecision()) return;
                                        bool? wantsPayment;
                                        try {
                                          wantsPayment = await showDialog<bool>(
                                            context: context,
                                            builder: (dialogContext) =>
                                                AlertDialog(
                                              title: const Text(
                                                  'Request Additional Payment?'),
                                              content: const Text(
                                                'Would you like to send a payment request to your customer?',
                                              ),
                                              actions: [
                                                TextButton(
                                                  onPressed: () => Navigator.of(
                                                          dialogContext)
                                                      .pop(false),
                                                  child: const Text('No'),
                                                ),
                                                TextButton(
                                                  onPressed: () => Navigator.of(
                                                          dialogContext)
                                                      .pop(true),
                                                  child: const Text('Yes'),
                                                ),
                                              ],
                                            ),
                                          );
                                          if (wantsPayment == null ||
                                              !context.mounted) return;
                                          await cubit.acceptAppointment();
                                        } finally {
                                          cubit.endDecision();
                                        }
                                        if (!context.mounted) return;
                                        if (wantsPayment &&
                                            cubit.state.updateAppointmentState
                                                .hasSuccess) {
                                          showPaymentRequestForm(
                                            context,
                                            recipientId: int.parse(appointment
                                                .customerId!
                                                .toString()),
                                            conversationId: '',
                                            appointmentId: appointment.id,
                                            onSuccess: () =>
                                                _navigateToConversation(
                                              context,
                                              appointment.customerId!
                                                  .toString(),
                                            ),
                                          );
                                        }
                                      },
                              ),
                              12.verticalSpace,
                            ],
                            if (allows(AppointmentAction.reject)) ...[
                              CustomButton(
                                title: 'Reject Appointment',
                                isLoading:
                                    state.updateAppointmentState.isLoading,
                                onPressed: state
                                        .updateAppointmentState.isLoading
                                    ? null
                                    : () async {
                                        if (!cubit.beginDecision()) return;
                                        try {
                                          final confirmed =
                                              await showDialog<bool>(
                                            context: context,
                                            builder: (dialogContext) =>
                                                AlertDialog(
                                              title: const Text(
                                                  'Reject Appointment?'),
                                              content: const Text(
                                                'The customer will be told you declined this '
                                                "booking. This can't be undone.",
                                              ),
                                              actions: [
                                                TextButton(
                                                  onPressed: () => Navigator.of(
                                                          dialogContext)
                                                      .pop(false),
                                                  child: const Text('Keep'),
                                                ),
                                                TextButton(
                                                  onPressed: () => Navigator.of(
                                                          dialogContext)
                                                      .pop(true),
                                                  child: const Text(
                                                    'Reject',
                                                    style: TextStyle(
                                                        color: Colors.red),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          );
                                          if (confirmed != true ||
                                              !context.mounted) return;
                                          await cubit.rejectAppointment();
                                        } finally {
                                          cubit.endDecision();
                                        }
                                      },
                                gradient: null,
                                background: Colors.red,
                              ),
                              12.verticalSpace,
                            ],
                            // Legacy v1: the customer's appointment code.
                            if (allows(
                                AppointmentAction.legacyConfirmCode)) ...[
                              CustomButton(
                                title: 'Verify Appointment',
                                onPressed: () {
                                  showCodeEntryBottomSheet(
                                    context,
                                    title: 'Enter Verification Code',
                                    hint: 'XXXXXX',
                                    onSubmit: cubit.confirmAppointment,
                                  );
                                },
                              ),
                              12.verticalSpace,
                            ],
                            StylistLifecycleSection(appointment: appointment),
                            if (allows(AppointmentAction.requestPayment)) ...[
                              CustomButton(
                                title: 'Request Additional Payment',
                                onPressed: () => showPaymentRequestForm(
                                  context,
                                  recipientId: int.parse(appointment.customerId!.toString()),
                                  conversationId: '',
                                  appointmentId: appointment.id,
                                  onSuccess: () => _navigateToConversation(
                                    context,
                                    appointment.customerId!.toString(),
                                  ),
                                ),
                              ),
                              12.verticalSpace,
                            ],
                            // Legacy v1: the customer's completion code.
                            if (allows(
                                AppointmentAction.legacyCompleteCode)) ...[
                              CustomButton(
                                title: 'Mark as Completed',
                                onPressed: () {
                                  showCodeEntryBottomSheet(
                                    context,
                                    title: 'Enter Completion Code',
                                    hint: 'XXXXXX',
                                    onSubmit: cubit.completeAppointment,
                                  );
                                },
                              ),
                              12.verticalSpace,
                            ],
                            if (state
                                .fetchAppointmentDetailsState.data!.status.isCompletedStatus) ...[
                              CustomButton(
                                title: 'Upload Proof of Completion',
                                onPressed: () {
                                  AppHelper.showCustomModalBottomSheet<void>(
                                    context: context,
                                    modal: SubmitProofBottomSheet(
                                      onSubmit: (comment, images) {
                                        return context
                                            .read<SellerAppointmentDetailsCubit>()
                                            .submitAppointmentProof(
                                              images: images,
                                              comment: comment,
                                            );
                                      },
                                    ),
                                    isDarkMode: false,
                                  );
                                },
                              ),
                              12.verticalSpace,
                            ],
                            if (showsSafetyPanel(lifecycle)) ...[
                              AppointmentSafetyPanel(
                                appointmentId: appointment.id?.toString() ?? '',
                                viewerRole: 'stylist',
                                status: status ?? '',
                                availableActions: lifecycle!.availableActions,
                                counterpartyUserId:
                                    appointment.customerId?.toString(),
                                counterpartyName:
                                    appointment.customer?.firstName ??
                                        appointment.customer?.name,
                              ),
                              12.verticalSpace,
                            ],
                            // The backend's block state decides between Send a
                            // Message, Unblock and an explanation.
                            AppointmentMessagingSection(
                              blockState: appointment.blockState,
                              counterpartyUserId:
                                  appointment.customerId?.toString(),
                              counterpartyName:
                                  appointment.customer?.firstName ??
                                      appointment.customer?.name,
                              onMessage: () {
                                final customerId =
                                    appointment.customerId?.toString();
                                if (customerId == null) return;
                                context
                                    .read<ConversationsCubit>()
                                    .startConversation(
                                      customerId,
                                      // Blocked since the page loaded: re-read the state.
                                      onBlocked: () =>
                                          cubit.getAppointmentDetails(
                                        appointment.id.toString(),
                                        silent: true,
                                      ),
                                    )
                                    .then((conversation) {
                                  if (conversation == null || !context.mounted)
                                    return;
                                  context.router.push(
                                    ConversationListRoute(
                                        chatConversation: conversation),
                                  );
                                });
                              },
                              onRefresh: () => cubit.getAppointmentDetails(
                                appointment.id.toString(),
                                silent: true,
                              ),
                            ),
                            12.verticalSpace,
                            if (allows(AppointmentAction.dispute))
                              Center(
                                child: GestureDetector(
                                  onTap: () {
                                    AppHelper.showCustomModalBottomSheet<void>(
                                      context: context,
                                      modal: SubmitDisputeBottomSheet(
                                        onSubmit: (comment, images) {
                                          return context
                                              .read<
                                                  SellerAppointmentDetailsCubit>()
                                              .submitDispute(
                                                images: images,
                                                comment: comment,
                                              );
                                        },
                                      ),
                                      isDarkMode: false,
                                    );
                                  },
                                  child: const AppText(
                                    text:
                                        'Report dispute with this Appointment',
                                    textAlign: TextAlign.center,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.blue,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The stylist reviews this booking's customer (two-way reviews).
  Future<void> _reviewCustomer(
    BuildContext context,
    SellerAppointmentDetailsCubit cubit,
  ) async {
    final submitted = await CustomerReviewActions.reviewCustomer(
      context,
      appointmentId: appointmentId!,
    );
    if (!submitted) return;
    await cubit.getAppointmentDetails(appointmentId!, silent: true);
  }

  @override
  Widget wrappedRoute(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (context) => getIt<SellerAppointmentDetailsCubit>()
            ..getAppointmentDetails(appointmentId!),
        ),
        // Lifecycle v2 actions; it publishes refresh topics that the details
        // cubit above listens to.
        BlocProvider(create: (context) => getIt<AppointmentLifecycleCubit>()),
      ],
      child: this,
    );
  }

  /// `appointment_time` ("14:30", "14:30:00" or "2:30 PM") for display;
  /// the raw value when it cannot be read, never a crash.
  static String _formatTime(BuildContext context, String? raw) {
    final value = raw?.trim() ?? '';
    final match = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(value);
    if (match == null) return value.isEmpty ? 'N/A' : value;
    var hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);
    final upper = value.toUpperCase();
    if (upper.endsWith('PM') && hour < 12) hour += 12;
    if (upper.endsWith('AM') && hour == 12) hour = 0;
    if (hour > 23 || minute > 59) return value;
    return AppHelper.timeOfDayToString(
      context,
      TimeOfDay(hour: hour, minute: minute),
    );
  }
}

class CodeEntryBottomSheet extends StatefulWidget {
  const CodeEntryBottomSheet({
    required this.title,
    required this.hint,
    required this.onSubmit,
    super.key,
  });

  final String title;
  final String hint;
  final Future<void> Function(String code) onSubmit;

  @override
  State<CodeEntryBottomSheet> createState() => _CodeEntryBottomSheetState();
}

class _CodeEntryBottomSheetState extends State<CodeEntryBottomSheet> {
  final TextEditingController _controller = TextEditingController();
  String? _error;
  bool _isLoading = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit() async {
    final code = _controller.text.trim();
    if (code.isEmpty) {
      setState(() => _error = 'Please enter the code.');
      return;
    }

    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      await widget.onSubmit(code);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      // The server's message or a friendly fallback, never the exception.
      if (mounted) {
        setState(
          () => _error = DomainError.from(
            e,
            fallback: "That code couldn't be checked. Please try again.",
          ).message,
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ModalPill(),
              12.verticalSpace,
              AppText(
                text: widget.title,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
              5.verticalSpace,
              const AppText(
                text: 'Please enter the code provided by the customer',
                textAlign: TextAlign.center,
              ),
              12.verticalSpace,
              TextField(
                controller: _controller,
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.done,
                decoration: AppColors.inputDecoration.copyWith(
                  hintText: widget.hint,
                  errorText: _error,
                ),
                onSubmitted: (_) => _handleSubmit(),
              ),
              16.verticalSpace,
              Column(
                children: [
                  CustomButton(
                    title: _isLoading ? 'Submitting...' : 'Submit',
                    onPressed: _isLoading ? null : _handleSubmit,
                  ),
                  12.verticalSpace,
                  TextButton(
                    onPressed: _isLoading
                        ? null
                        : () {
                            Navigator.of(context).pop(false);
                          },
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      backgroundColor: Colors.grey.shade200,
                      minimumSize: const Size(double.infinity, 48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: const AppText(
                      text: 'Cancel',
                      color: Colors.black,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Helper to show the bottom sheet. Returns true if submission succeeded, false or null otherwise.
Future<bool?> showCodeEntryBottomSheet(
  BuildContext context, {
  required String title,
  required String hint,
  required Future<void> Function(String code) onSubmit,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
    ),
    builder: (ctx) => CodeEntryBottomSheet(
      title: title,
      hint: hint,
      onSubmit: onSubmit,
    ),
  );
}

class SubmitProofBottomSheet extends StatefulWidget {
  const SubmitProofBottomSheet({
    required this.onSubmit,
    super.key,
  });

  final Future<void> Function(String comment, List<String> imagePaths) onSubmit;

  @override
  State<SubmitProofBottomSheet> createState() => _SubmitProofBottomSheetState();
}

class _SubmitProofBottomSheetState extends State<SubmitProofBottomSheet> {
  String _comment = '';
  final List<String> _imagePaths = [];
  bool _isSubmitting = false;

  Future<void> _handleSubmit() async {
    if (_comment.trim().isEmpty && _imagePaths.isEmpty) {
      AppHelper.showSnackBar(
        context,
        message: 'Please provide a comment or attach at least one image',
      );
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      await widget.onSubmit(_comment.trim(), _imagePaths);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      AppHelper.showSnackBar(
        context,
        message: DomainError.from(
          e,
          fallback: 'Failed to submit proof. Please try again.',
        ).message,
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Widget _buildPickedList() {
    if (_imagePaths.isEmpty) {
      return const AppText(
        text: 'No images attached',
        color: AppColors.grey3,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: _imagePaths.map((p) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              const Icon(Icons.image, size: 18, color: AppColors.grey3),
              8.horizontalSpace,
              Expanded(
                child: AppText(
                  text: p.split(RegExp(r'[\\/]').toString()).isNotEmpty ? p.split('/').last : p,
                ),
              ),
              GestureDetector(
                onTap: () {
                  setState(() => _imagePaths.remove(p));
                },
                child: const Icon(Icons.close, size: 18, color: Colors.red),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              const ModalPill(),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const AppText(
                      text: 'Submit Proof of Completion',
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                    ),
                    12.verticalSpace,
                    CustomTextField(
                      label: 'Comment',
                      onChanged: (v) => _comment = v,
                      textInputAction: TextInputAction.done,
                      maxLines: 5,
                    ),
                    12.verticalSpace,
                    ImageTakerWidget(
                      label: 'Attach a photo',
                      onSelected: (image) {
                        setState(() {
                          _imagePaths
                            ..clear()
                            ..add(image);
                        });
                      },
                    ),
                    12.verticalSpace,
                    _buildPickedList(),
                    16.verticalSpace,
                    CustomButton(
                      title: 'Submit Proof',
                      isLoading: _isSubmitting,
                      onPressed: _isSubmitting ? null : _handleSubmit,
                    ),
                    12.verticalSpace,
                    CustomButton(
                      title: 'Cancel',
                      onPressed: () => Navigator.of(context).pop(false),
                      gradient: null,
                      background: const Color(0xff374757),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
