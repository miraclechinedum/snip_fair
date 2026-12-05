import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:snip_fair/core/presentation/theme/app_colors.dart';
import 'package:snip_fair/features/safety/cubit/appointment_safety_cubit.dart';
import 'package:snip_fair/features/safety/data/safety_copy.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';
import 'package:snip_fair/features/safety/widgets/safety_common.dart';

/// `15 minutes`, `1 hour`, `1 h 30 min`, `2 hours`.
String checkinExtensionLabel(int minutes) {
  if (minutes < 60) return '$minutes minutes';
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  if (rest != 0) return '$hours h $rest min';
  return hours == 1 ? '1 hour' : '$hours hours';
}

/// A discreet "are you OK?" card for one pending check-in.
class CheckinCard extends StatelessWidget {
  const CheckinCard({required this.checkin, super.key});

  final PendingCheckin checkin;

  Future<void> _respond(
    BuildContext context,
    CheckinResponseKind response, {
    int? extendMinutes,
  }) async {
    final cubit = context.read<AppointmentSafetyCubit>();
    final outcome = await cubit.respondToCheckin(
      checkin,
      response,
      extendMinutes: extendMinutes,
    );
    if (!context.mounted) return;
    switch (outcome) {
      case CheckinOutcome.answered:
        showSafetySnack(
          context,
          extendMinutes == null
              ? 'Thanks — check-in sent.'
              : 'Thanks — expected end moved by $extendMinutes minutes.',
        );
      case CheckinOutcome.needHelpSent:
        await showHelpConfirmation(
          context,
          sent: true,
          info: cubit.state.emergencyInfo,
        );
      case CheckinOutcome.alreadyAnswered:
        showSafetySnack(context, SafetyCopy.checkinAlreadyAnswered);
      case CheckinOutcome.failed:
        if (response == CheckinResponseKind.needHelp) {
          await showHelpConfirmation(
            context,
            sent: false,
            info: cubit.state.emergencyInfo,
          );
        } else {
          showSafetySnack(context, SafetyCopy.checkinFailed);
        }
    }
  }

  Future<void> _stillInProgress(BuildContext context) async {
    final minutes = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'How much longer will the appointment take?',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
            for (final choice in checkinExtensionChoices)
              ListTile(
                key: ValueKey('checkin-extend-$choice'),
                minTileHeight: kSafetyMinTapTarget,
                title: Text(checkinExtensionLabel(choice)),
                onTap: () => Navigator.of(context).pop(choice),
              ),
          ],
        ),
      ),
    );
    if (minutes == null || !context.mounted) return;
    await _respond(
      context,
      CheckinResponseKind.stillInProgress,
      extendMinutes: minutes,
    );
  }

  @override
  Widget build(BuildContext context) {
    final busy = context.select(
      (AppointmentSafetyCubit cubit) => cubit.state.busyCheckinId == checkin.id,
    );
    return Card(
      key: ValueKey('checkin-${checkin.id}'),
      color: AppColors.grey5,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: const Text(
                SafetyCopy.checkinTitle,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 8),
            if (busy) const LinearProgressIndicator(),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _CheckinButton(
                  key: const ValueKey('checkin-safe'),
                  label: SafetyCopy.checkinSafe,
                  semantics: "Check-in: I'm safe",
                  onPressed: busy
                      ? null
                      : () => _respond(context, CheckinResponseKind.safe),
                ),
                _CheckinButton(
                  key: const ValueKey('checkin-need-help'),
                  label: SafetyCopy.checkinNeedHelp,
                  semantics:
                      'Check-in: I need help. Sends a report to Snipfair',
                  danger: true,
                  onPressed: busy
                      ? null
                      : () => _respond(context, CheckinResponseKind.needHelp),
                ),
                if (checkin.canExtend)
                  _CheckinButton(
                    key: const ValueKey('checkin-still-in-progress'),
                    label: SafetyCopy.checkinStillInProgress,
                    semantics: 'Check-in: appointment still in progress. '
                        'Choose how much longer',
                    onPressed: busy ? null : () => _stillInProgress(context),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CheckinButton extends StatelessWidget {
  const _CheckinButton({
    required this.label,
    required this.semantics,
    required this.onPressed,
    this.danger = false,
    super.key,
  });

  final String label;
  final String semantics;
  final VoidCallback? onPressed;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      excludeSemantics: true,
      enabled: onPressed != null,
      label: semantics,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(kSafetyMinTapTarget * 2, kSafetyMinTapTarget),
          foregroundColor: danger ? kSafetyRed : AppColors.primaryColor,
          side: BorderSide(
            color: danger ? kSafetyRed : AppColors.primaryColor,
          ),
        ),
        onPressed: onPressed,
        child: Text(label),
      ),
    );
  }
}
