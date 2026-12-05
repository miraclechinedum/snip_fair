import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:snip_fair/core/domain/entities/appointment_lifecycle/appointment_lifecycle.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/customer_appointment.dart';
import 'package:snip_fair/core/presentation/widgets/verified_badge.dart';
import 'package:snip_fair/core/utils/app_extensions.dart';
import 'package:snip_fair/features/appointments/lifecycle/cubit/appointment_lifecycle_cubit.dart';
import 'package:snip_fair/features/appointments/lifecycle/widgets/lifecycle_common.dart';
import 'package:snip_fair/features/appointments/lifecycle/widgets/meetup_code_widgets.dart';
import 'package:snip_fair/features/appointments/lifecycle/widgets/report_problem_sheet.dart';

/// The customer's lifecycle actions for a booking whose payload has a
/// `lifecycle` block. Every button comes strictly from
/// `lifecycle.available_actions`; nothing is inferred from the status.
/// Renders nothing for older backends (no `lifecycle`).
class CustomerLifecycleSection extends StatelessWidget {
  const CustomerLifecycleSection({
    required this.appointment,
    this.onReschedule,
    this.onCancel,
    this.cancelBusy = false,
    this.clock,
    super.key,
  });

  final CustomerAppointment appointment;

  /// Starts choosing a new date/time (the booking date/time pickers).
  final VoidCallback? onReschedule;

  /// Starts the existing cancel flow (confirmation + request).
  final VoidCallback? onCancel;
  final bool cancelBusy;
  final DateTime Function()? clock;

  /// Errors from these actions are shown in their own sheets.
  static const _actionsWithOwnErrorUi = {AppointmentAction.reportIssue};

  @override
  Widget build(BuildContext context) {
    final lifecycle = appointment.lifecycle;
    if (lifecycle == null) return const SizedBox.shrink();
    final id = appointment.id?.toString() ?? '';
    final stylist = appointment.stylist;
    final stylistName = stylist?.name?.trim().isNotEmpty ?? false
        ? stylist!.name!.trim()
        : stylist?.firstName ?? 'your stylist';
    final verified =
        appointment.counterpartyIdentityVerified ?? stylist?.identityVerified;

    return BlocConsumer<AppointmentLifecycleCubit, AppointmentLifecycleState>(
      listenWhen: (p, c) =>
          p.errorRevision != c.errorRevision ||
          p.successRevision != c.successRevision,
      listener: (context, state) {
        final messenger = ScaffoldMessenger.maybeOf(context);
        if (messenger == null) return;
        final error = state.error;
        if (error != null &&
            state.errorRevision > 0 &&
            !_actionsWithOwnErrorUi.contains(state.failedAction)) {
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(error.message)));
          return;
        }
        final message = _successMessage(state.lastSuccess, stylistName);
        if (message != null) {
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(message)));
        }
      },
      builder: (context, state) {
        final cubit = context.read<AppointmentLifecycleCubit>();
        final busy = state.busyAction != null;
        final code = state.meetupCode;
        final reschedule = lifecycle.rescheduleRequest;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (lifecycle.safetyHold) const SafetyHoldBanner(),
            if (appointment.status.isRescheduleRequestedStatus &&
                reschedule != null)
              LifecycleNotice(
                title: 'Reschedule requested',
                message: 'You asked to move this booking to '
                    '${describeReschedule(reschedule)}. Waiting for your '
                    'stylist to respond.',
                icon: Icons.event_repeat,
                color: Colors.orange,
              ),

            // Meet-up: show the code, then confirm the stylist in person.
            if (code != null)
              MeetupCodeCard(
                code: code,
                clock: clock,
                onExpired: cubit.clearMeetupCode,
                onNewCode:
                    lifecycle.can(AppointmentAction.issueMeetupCode) && !busy
                        ? () => cubit.issueMeetupCode(id)
                        : null,
              )
            else if (lifecycle.can(AppointmentAction.issueMeetupCode)) ...[
              const LifecycleNotice(
                title: 'When you meet your stylist',
                message: MeetupCodeCard.instructions,
                icon: Icons.handshake_outlined,
              ),
              LifecycleActionButton(
                key: const Key('action-issue-meetup-code'),
                label: 'Show meet-up code',
                busy: state.isBusyWith(AppointmentAction.issueMeetupCode),
                onPressed: busy ? null : () => cubit.issueMeetupCode(id),
              ),
            ],
            if (lifecycle.can(AppointmentAction.confirmMeetup))
              _ConfirmMeetupCard(
                stylistName: stylistName,
                avatar: stylist?.avatar,
                verified: verified,
                busy: state.isBusyWith(AppointmentAction.confirmMeetup),
                onConfirm: busy ? null : () => cubit.confirmMeetup(id),
              ),

            if (appointment.status.isInProgressStatus &&
                !lifecycle.can(AppointmentAction.confirmCompletion))
              const LifecycleNotice(
                title: 'Your appointment is in progress',
                message: 'Your stylist will ask you to confirm when the '
                    'service is finished.',
                icon: Icons.content_cut,
                color: Colors.green,
              ),

            // Completion.
            if (lifecycle.can(AppointmentAction.confirmCompletion)) ...[
              const LifecycleNotice(
                title: 'Is the service finished?',
                message: 'Your stylist asked you to confirm the service is '
                    'complete.',
                icon: Icons.task_alt,
                color: Colors.teal,
              ),
              LifecycleActionButton(
                key: const Key('action-confirm-completion'),
                label: 'Confirm service completed',
                busy: state.isBusyWith(AppointmentAction.confirmCompletion),
                onPressed: busy
                    ? null
                    : () async {
                        final ok = await confirmLifecycleAction(
                          context,
                          title: 'Confirm service completed?',
                          message: 'Only confirm if you are happy with the '
                              'service. Payment is released to your stylist '
                              'after the normal review window.',
                          confirmText: 'Confirm',
                        );
                        if (ok) await cubit.confirmCompletion(id);
                      },
              ),
            ],
            if (lifecycle.can(AppointmentAction.reportIssue))
              LifecycleActionButton(
                key: const Key('action-report-issue'),
                label: 'Report a problem',
                outlined: true,
                onPressed: busy
                    ? null
                    : () => showReportProblemSheet(
                          context,
                          cubit: cubit,
                          appointmentId: id,
                        ),
              ),

            // Changing the booking.
            if (lifecycle.can(AppointmentAction.reschedule) &&
                onReschedule != null)
              LifecycleActionButton(
                key: const Key('action-reschedule'),
                label: 'Reschedule',
                outlined: true,
                onPressed: busy ? null : onReschedule,
              ),
            if (lifecycle.can(AppointmentAction.cancel) && onCancel != null)
              LifecycleActionButton(
                key: const Key('action-cancel'),
                label: 'Cancel Booking',
                outlined: true,
                destructive: true,
                busy: cancelBusy,
                onPressed: busy ? null : onCancel,
              ),
          ],
        );
      },
    );
  }

  static String? _successMessage(String? action, String stylistName) =>
      switch (action) {
        AppointmentAction.confirmMeetup =>
          "You've confirmed you met $stylistName. Your appointment has "
              'started.',
        AppointmentAction.confirmCompletion =>
          'Thanks! The service is marked as completed.',
        AppointmentAction.reportIssue =>
          "Thanks for telling us. We'll review your report and be in touch.",
        AppointmentAction.reschedule =>
          'Reschedule request sent to your stylist.',
        _ => null,
      };
}

class _ConfirmMeetupCard extends StatelessWidget {
  const _ConfirmMeetupCard({
    required this.stylistName,
    required this.avatar,
    required this.verified,
    required this.busy,
    required this.onConfirm,
  });

  final String stylistName;
  final String? avatar;
  final bool? verified;
  final bool busy;
  final VoidCallback? onConfirm;

  @override
  Widget build(BuildContext context) {
    final image = avatar;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.green.shade200),
        color: Colors.green.withValues(alpha: 0.05),
      ),
      child: Column(
        children: [
          CircleAvatar(
            radius: 32,
            backgroundImage: image != null && image.isNotEmpty
                ? CachedNetworkImageProvider(image.completeImagePath())
                : null,
            child: image == null || image.isEmpty
                ? const Icon(Icons.person, size: 32)
                : null,
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  stylistName,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              VerifiedBadge(verified: verified),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Your stylist entered your code. Only confirm if the person '
            'with you is $stylistName.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          LifecycleActionButton(
            key: const Key('action-confirm-meetup'),
            label: "Confirm you've met $stylistName",
            busy: busy,
            onPressed: onConfirm,
          ),
        ],
      ),
    );
  }
}
