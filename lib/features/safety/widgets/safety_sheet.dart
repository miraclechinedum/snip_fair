import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:snip_fair/core/presentation/theme/app_colors.dart';
import 'package:snip_fair/features/safety/cubit/appointment_safety_cubit.dart';
import 'package:snip_fair/features/safety/data/safety_copy.dart';
import 'package:snip_fair/features/safety/widgets/safety_common.dart';

/// Opens the safety sheet for the panel's appointment. [onShare] (null when
/// the appointment can't be shared) runs the panel's one-tap share after the
/// sheet closes.
Future<void> showAppointmentSafetySheet(
  BuildContext context, {
  required AppointmentSafetyCubit cubit,
  Future<void> Function({Rect? origin})? onShare,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => BlocProvider.value(
      value: cubit,
      child: SafetySheet(onShare: onShare),
    ),
  );
}

/// Emergency numbers, "Report a safety concern to Snipfair", sharing, and an
/// honest disclaimer. Works offline (built-in numbers).
class SafetySheet extends StatelessWidget {
  const SafetySheet({this.onShare, super.key});

  final Future<void> Function({Rect? origin})? onShare;

  Future<void> _requestHelp(BuildContext context) async {
    final cubit = context.read<AppointmentSafetyCubit>();
    final message = await showDialog<String>(
      context: context,
      builder: (_) => const _HelpMessageDialog(),
    );
    if (message == null || !context.mounted) return;
    final result = await cubit.requestHelp(message: message);
    if (!context.mounted) return;
    await showHelpConfirmation(
      context,
      sent: result.sent,
      reference: result.reference,
      info: cubit.state.emergencyInfo,
    );
  }

  @override
  Widget build(BuildContext context) {
    final info = context.select(
      (AppointmentSafetyCubit cubit) => cubit.state.emergencyInfo,
    );
    return SingleChildScrollView(
      key: const ValueKey('safety-sheet'),
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: const Text(
              SafetyCopy.sheetTitle,
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            SafetyCopy.emergencyHeading,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          EmergencyDialButtons(numbers: info.numbers),
          const Divider(height: 32),
          _SheetAction(
            key: const ValueKey('safety-report-to-snipfair'),
            icon: Icons.support_agent,
            title: SafetyCopy.reportToSnipfairTitle,
            subtitle: SafetyCopy.reportToSnipfairSubtitle,
            onTap: () => _requestHelp(context),
          ),
          if (onShare != null)
            _SheetAction(
              key: const ValueKey('safety-share-details'),
              icon: Icons.ios_share,
              title: SafetyCopy.shareDetailsTitle,
              subtitle: SafetyCopy.shareDetailsSubtitle,
              onTap: () {
                // Close the sheet first so the native share sheet is not
                // stacked over it; the panel shows any error.
                Navigator.of(context).pop();
                unawaited(onShare!());
              },
            ),
          const SizedBox(height: 16),
          Text(
            SafetyCopy.disclaimerFor(info),
            key: const ValueKey('safety-disclaimer'),
            style: const TextStyle(color: AppColors.grey3, height: 1.4),
          ),
        ],
      ),
    );
  }
}

class _SheetAction extends StatelessWidget {
  const _SheetAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: kSafetyMinTapTarget),
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        minVerticalPadding: 12,
        leading: Icon(icon, color: AppColors.primaryColor),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}

class _HelpMessageDialog extends StatefulWidget {
  const _HelpMessageDialog();

  @override
  State<_HelpMessageDialog> createState() => _HelpMessageDialogState();
}

class _HelpMessageDialogState extends State<_HelpMessageDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(SafetyCopy.reportToSnipfairTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Snipfair is not an emergency service. If you are in danger, '
            'call 10111 or 112 first.',
            style: TextStyle(height: 1.4),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('safety-help-message'),
            controller: _controller,
            maxLines: 3,
            maxLength: 1000,
            decoration: const InputDecoration(
              hintText: SafetyCopy.reportToSnipfairHint,
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(kSafetyMinTapTarget, kSafetyMinTapTarget),
          ),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('safety-help-send'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(kSafetyMinTapTarget, kSafetyMinTapTarget),
            backgroundColor: kSafetyRed,
          ),
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Send to Snipfair'),
        ),
      ],
    );
  }
}
