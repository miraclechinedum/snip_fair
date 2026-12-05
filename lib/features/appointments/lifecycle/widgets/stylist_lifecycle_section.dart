import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:snip_fair/core/domain/entities/apointment/appointment.dart';
import 'package:snip_fair/core/domain/entities/appointment_lifecycle/appointment_lifecycle.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/utils/app_extensions.dart';
import 'package:snip_fair/features/account/face_verification/views/face_verification_required_dialog.dart';
import 'package:snip_fair/features/appointments/lifecycle/cubit/appointment_lifecycle_cubit.dart';
import 'package:snip_fair/features/appointments/lifecycle/widgets/lifecycle_common.dart';
import 'package:snip_fair/features/appointments/lifecycle/widgets/meetup_code_widgets.dart';

/// The stylist's lifecycle v2 actions for an appointment whose payload has a
/// `lifecycle` block, strictly from `lifecycle.available_actions`.
/// Accept/reject and the legacy v1 code entry stay on the detail screen.
/// Renders nothing for older backends (no `lifecycle`).
class StylistLifecycleSection extends StatelessWidget {
  const StylistLifecycleSection({
    required this.appointment,
    this.clock,
    super.key,
  });

  final StylistAppointment appointment;
  final DateTime Function()? clock;

  /// Errors from these actions are shown in their own sheets.
  static const _actionsWithOwnErrorUi = {AppointmentAction.verifyMeetupCode};

  DateTime _now() => (clock ?? DateTime.now)();

  @override
  Widget build(BuildContext context) {
    final lifecycle = appointment.lifecycle;
    if (lifecycle == null) return const SizedBox.shrink();
    final id = appointment.id?.toString() ?? '';
    final customer = appointment.customer;
    final firstName = customer?.firstName?.trim().isNotEmpty ?? false
        ? customer!.firstName!.trim()
        : 'the customer';

    return BlocConsumer<AppointmentLifecycleCubit, AppointmentLifecycleState>(
      listenWhen: (p, c) =>
          p.errorRevision != c.errorRevision ||
          p.successRevision != c.successRevision,
      listener: (context, state) {
        final messenger = ScaffoldMessenger.maybeOf(context);
        if (messenger == null) return;
        final error = state.error;
        // Accepting a new time needs a passed face check: guide, then retry.
        if (error != null &&
            state.errorRevision > 0 &&
            error.kind == DomainErrorKind.faceVerificationRequired) {
          showFaceVerificationRequiredDialog(
            context,
            action: FaceRequiredAction.acceptReschedule,
          );
          return;
        }
        if (error != null &&
            state.errorRevision > 0 &&
            !_actionsWithOwnErrorUi.contains(state.failedAction)) {
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(error.message)));
          return;
        }
        final message = switch (state.lastSuccess) {
          AppointmentAction.verifyMeetupCode =>
            'Code accepted. Waiting for $firstName to confirm.',
          AppointmentAction.requestCompletion =>
            'Completion requested. Waiting for $firstName to confirm.',
          AppointmentAction.respondReschedule => 'Response sent.',
          _ => null,
        };
        if (message != null) {
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(message)));
        }
      },
      builder: (context, state) {
        final cubit = context.read<AppointmentLifecycleCubit>();
        final busy = state.busyAction != null;
        final meetup = lifecycle.meetup;
        final lockedUntil = _laterOf(meetup?.lockedUntil, state.lockedUntil);
        final locked = lockedUntil != null && lockedUntil.isAfter(_now());
        final reschedule = lifecycle.rescheduleRequest;
        final waitingForCustomer = appointment.status.isApprovedStatus &&
            ((meetup?.isStylistVerified ?? false) || state.meetupVerified) &&
            !lifecycle.can(AppointmentAction.verifyMeetupCode);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (lifecycle.safetyHold) const SafetyHoldBanner(),

            if (lifecycle.can(AppointmentAction.respondReschedule) &&
                reschedule != null)
              LifecycleNotice(
                key: const Key('reschedule-request'),
                title: 'Reschedule requested',
                icon: Icons.event_repeat,
                color: Colors.orange,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Original: ${_original(appointment)}',
                      style: const TextStyle(
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Proposed: ${describeReschedule(reschedule)}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 12),
                    LifecycleActionButton(
                      key: const Key('action-accept-reschedule'),
                      label: 'Accept new time',
                      busy: state.isBusyWith(
                        AppointmentAction.respondReschedule,
                      ),
                      onPressed: busy
                          ? null
                          : () => cubit.respondReschedule(id, accept: true),
                    ),
                    LifecycleActionButton(
                      key: const Key('action-decline-reschedule'),
                      label: 'Decline',
                      outlined: true,
                      onPressed: busy
                          ? null
                          : () async {
                              final ok = await confirmLifecycleAction(
                                context,
                                title: 'Decline the new time?',
                                message: 'The booking stays at its original '
                                    'time. The customer may still cancel.',
                                confirmText: 'Decline',
                                cancelText: 'Back',
                              );
                              if (ok) {
                                await cubit.respondReschedule(
                                  id,
                                  accept: false,
                                );
                              }
                            },
                    ),
                  ],
                ),
              ),

            // Meet-up.
            if (lifecycle.can(AppointmentAction.verifyMeetupCode))
              if (locked)
                CountdownBuilder(
                  until: lockedUntil,
                  clock: clock,
                  builder: (context, left) => _verifyMeetup(
                    context,
                    cubit: cubit,
                    id: id,
                    busy: busy,
                    lockedFor: left > Duration.zero ? left : null,
                  ),
                )
              else
                _verifyMeetup(context, cubit: cubit, id: id, busy: busy),
            if (waitingForCustomer)
              LifecycleNotice(
                key: const Key('waiting-for-customer'),
                title: 'Waiting for $firstName to confirm',
                message: 'The code was correct. The appointment starts once '
                    '$firstName confirms you have met.',
                icon: Icons.hourglass_top,
                color: Colors.green,
              ),

            // Completion.
            if (lifecycle.can(AppointmentAction.requestCompletion))
              LifecycleActionButton(
                key: const Key('action-request-completion'),
                label: 'Request completion',
                busy: state.isBusyWith(AppointmentAction.requestCompletion),
                onPressed: busy
                    ? null
                    : () async {
                        final ok = await confirmLifecycleAction(
                          context,
                          title: 'Request completion?',
                          message: 'We will ask $firstName to confirm the '
                              'service is complete. Payment is released after '
                              'they confirm and the normal review window '
                              'passes.',
                          confirmText: 'Request',
                        );
                        if (ok) await cubit.requestCompletion(id);
                      },
              ),
            if (appointment.status.isCompletionRequestedStatus)
              LifecycleNotice(
                key: const Key('waiting-for-completion'),
                title: 'Waiting for $firstName',
                message: '$firstName has been asked to confirm the service '
                    'is complete.',
                icon: Icons.hourglass_top,
                color: Colors.teal,
              ),
          ],
        );
      },
    );
  }

  Widget _verifyMeetup(
    BuildContext context, {
    required AppointmentLifecycleCubit cubit,
    required String id,
    required bool busy,
    Duration? lockedFor,
  }) {
    final locked = lockedFor != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (locked)
          LifecycleNotice(
            key: const Key('meetup-locked-notice'),
            title: 'Code entry locked',
            message: 'Too many incorrect codes. Try again in '
                '${formatCountdown(lockedFor)}.',
            icon: Icons.lock_clock,
            color: Colors.red,
          )
        else
          const LifecycleNotice(
            title: 'When you meet the customer',
            message: 'Ask them to show you the meet-up code in their '
                'Snipfair app, then enter it here.',
            icon: Icons.handshake_outlined,
          ),
        LifecycleActionButton(
          key: const Key('action-verify-meetup-code'),
          label: "Enter the customer's meet-up code",
          onPressed: busy || locked
              ? null
              : () => showMeetupCodeEntrySheet(
                    context,
                    cubit: cubit,
                    appointmentId: id,
                  ),
        ),
      ],
    );
  }

  static DateTime? _laterOf(DateTime? a, DateTime? b) {
    if (a == null) return b;
    if (b == null) return a;
    return a.isAfter(b) ? a : b;
  }

  static String _original(StylistAppointment appointment) {
    final date = appointment.appointmentDate ?? '';
    final time = appointment.appointmentTime ?? '';
    if (date.isEmpty) return time;
    if (time.isEmpty) return date;
    return '$date at $time';
  }
}
