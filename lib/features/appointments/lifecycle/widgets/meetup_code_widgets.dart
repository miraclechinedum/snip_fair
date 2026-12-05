import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pinput/pinput.dart';
import 'package:snip_fair/core/domain/entities/appointment_lifecycle/appointment_lifecycle.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/features/appointments/lifecycle/cubit/appointment_lifecycle_cubit.dart';
import 'package:snip_fair/features/appointments/lifecycle/widgets/lifecycle_common.dart';

/// Customer: the meet-up code, large, with its expiry countdown.
///
/// There is deliberately no copy button: the code is shown to the stylist
/// in person, never sent. When the countdown ends [onExpired] clears it.
class MeetupCodeCard extends StatelessWidget {
  const MeetupCodeCard({
    required this.code,
    required this.onExpired,
    this.onNewCode,
    this.clock,
    super.key,
  });

  final MeetupCode code;
  final VoidCallback onExpired;

  /// Issues a new code (invalidating this one).
  final VoidCallback? onNewCode;
  final DateTime Function()? clock;

  static const instructions =
      'Show this to your stylist when you meet. Never share it before you '
      'meet.';

  @override
  Widget build(BuildContext context) {
    final expiresAt = code.expiresAt;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xffE8FAF0),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          const Text(
            'Your meet-up code',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
          ),
          const SizedBox(height: 12),
          Semantics(
            label: 'Meet-up code',
            child: Text(
              code.code.split('').join(' '),
              key: const Key('meetup-code-value'),
              style: const TextStyle(
                fontSize: 36,
                fontWeight: FontWeight.bold,
                letterSpacing: 4,
                color: Color(0xff15B55A),
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (expiresAt != null)
            CountdownBuilder(
              until: expiresAt,
              clock: clock,
              onDone: onExpired,
              builder: (context, left) => Text(
                'Expires in ${formatCountdown(left)}',
                key: const Key('meetup-code-countdown'),
                style: const TextStyle(fontSize: 13),
              ),
            ),
          const SizedBox(height: 8),
          const Text(
            instructions,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13),
          ),
          if (onNewCode != null) ...[
            const SizedBox(height: 4),
            TextButton(
              onPressed: onNewCode,
              child: const Text('Get a new code'),
            ),
          ],
        ],
      ),
    );
  }
}

/// Stylist: enter the customer's 6-digit meet-up code.
///
/// Resolves to true once the code was accepted. Errors (wrong code with
/// attempts left, expired code, lockout, wrong state) are shown in the
/// sheet.
Future<bool> showMeetupCodeEntrySheet(
  BuildContext context, {
  required AppointmentLifecycleCubit cubit,
  required String appointmentId,
}) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
    ),
    builder: (_) => BlocProvider.value(
      value: cubit,
      child: MeetupCodeEntrySheet(appointmentId: appointmentId),
    ),
  );
  return result ?? false;
}

class MeetupCodeEntrySheet extends StatefulWidget {
  const MeetupCodeEntrySheet({
    required this.appointmentId,
    this.clock,
    super.key,
  });

  final String appointmentId;
  final DateTime Function()? clock;

  @override
  State<MeetupCodeEntrySheet> createState() => _MeetupCodeEntrySheetState();
}

class _MeetupCodeEntrySheetState extends State<MeetupCodeEntrySheet> {
  final _controller = TextEditingController();
  int _errorRevisionAtOpen = 0;

  @override
  void initState() {
    super.initState();
    _errorRevisionAtOpen =
        context.read<AppointmentLifecycleCubit>().state.errorRevision;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  DateTime _now() => (widget.clock ?? DateTime.now)();

  Future<void> _submit() async {
    final cubit = context.read<AppointmentLifecycleCubit>();
    final code = _controller.text.trim();
    if (code.length != 6 || cubit.isBusy) return;
    final ok = await cubit.verifyMeetupCode(widget.appointmentId, code);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      _controller.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
          child:
              BlocBuilder<AppointmentLifecycleCubit, AppointmentLifecycleState>(
            builder: (context, state) {
              final lockedUntil = state.lockedUntil;
              final locked = lockedUntil != null && lockedUntil.isAfter(_now());
              final busy = state.isBusyWith(AppointmentAction.verifyMeetupCode);
              // Only errors from this sheet's own attempts.
              final error = state.errorRevision > _errorRevisionAtOpen
                  ? state.error
                  : null;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    "Enter the customer's meet-up code",
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Ask the customer to show you the 6-digit code in their '
                    'Snipfair app when you meet.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  Pinput(
                    key: const Key('meetup-code-input'),
                    controller: _controller,
                    length: 6,
                    enabled: !locked && !busy,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    autofocus: true,
                    onCompleted: (_) => _submit(),
                  ),
                  const SizedBox(height: 12),
                  if (locked)
                    CountdownBuilder(
                      until: lockedUntil,
                      clock: widget.clock,
                      onDone: () => setState(() {}),
                      builder: (context, left) => Text(
                        '${DomainError.meetupLockedMessage} Try again in '
                        '${formatCountdown(left)}.',
                        key: const Key('meetup-locked'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.red),
                      ),
                    )
                  else if (error != null)
                    Text(
                      error.message,
                      key: const Key('meetup-code-error'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.red),
                    ),
                  const SizedBox(height: 12),
                  LifecycleActionButton(
                    label: 'Verify code',
                    busy: busy,
                    onPressed: locked ? null : _submit,
                  ),
                  LifecycleActionButton(
                    label: 'Close',
                    outlined: true,
                    onPressed:
                        busy ? null : () => Navigator.of(context).pop(false),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
