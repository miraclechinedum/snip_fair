import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:snip_fair/core/domain/entities/appointment_lifecycle/appointment_lifecycle.dart';
import 'package:snip_fair/features/appointments/lifecycle/cubit/appointment_lifecycle_cubit.dart';
import 'package:snip_fair/features/appointments/lifecycle/widgets/lifecycle_common.dart';

/// Customer, completion requested: "Report a problem" — a service issue
/// (opens a dispute) or a safety concern (opens a safety case).
Future<bool> showReportProblemSheet(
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
      child: ReportProblemSheet(appointmentId: appointmentId),
    ),
  );
  return result ?? false;
}

class ReportProblemSheet extends StatefulWidget {
  const ReportProblemSheet({required this.appointmentId, super.key});

  final String appointmentId;

  static const minDescriptionLength = 10;

  @override
  State<ReportProblemSheet> createState() => _ReportProblemSheetState();
}

class _ReportProblemSheetState extends State<ReportProblemSheet> {
  final _description = TextEditingController();
  String? _type;
  String? _validation;
  late final int _errorRevisionAtOpen;

  @override
  void initState() {
    super.initState();
    _errorRevisionAtOpen =
        context.read<AppointmentLifecycleCubit>().state.errorRevision;
  }

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final cubit = context.read<AppointmentLifecycleCubit>();
    final type = _type;
    final text = _description.text.trim();
    if (type == null) {
      setState(() => _validation = 'Choose what kind of problem this is.');
      return;
    }
    if (text.length < ReportProblemSheet.minDescriptionLength) {
      setState(() => _validation = 'Please describe what happened.');
      return;
    }
    setState(() => _validation = null);
    final ok = await cubit.reportIssue(
      widget.appointmentId,
      type: type,
      description: text,
    );
    if (ok && mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
          child:
              BlocBuilder<AppointmentLifecycleCubit, AppointmentLifecycleState>(
            builder: (context, state) {
              final busy = state.isBusyWith(AppointmentAction.reportIssue);
              final error = state.errorRevision > _errorRevisionAtOpen
                  ? state.error
                  : null;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Report a problem',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
                  ),
                  const SizedBox(height: 8),
                  _IssueTypeOption(
                    key: const Key('issue-type-service'),
                    selected: _type == IssueType.serviceIssue,
                    enabled: !busy,
                    onTap: () => setState(() => _type = IssueType.serviceIssue),
                    title: 'Service issue',
                    subtitle:
                        'The service was not done as agreed. Our team will '
                        'review it before payment is released.',
                  ),
                  _IssueTypeOption(
                    key: const Key('issue-type-safety'),
                    selected: _type == IssueType.safetyConcern,
                    enabled: !busy,
                    onTap: () =>
                        setState(() => _type = IssueType.safetyConcern),
                    title: 'Safety concern',
                    subtitle:
                        'Something made you feel unsafe. If you are in danger '
                        'right now, call 10111 or 112.',
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('issue-description'),
                    controller: _description,
                    enabled: !busy,
                    maxLines: 5,
                    maxLength: 5000,
                    decoration: const InputDecoration(
                      labelText: 'What happened?',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (_validation != null || error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _validation ?? error!.message,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ],
                  const SizedBox(height: 12),
                  LifecycleActionButton(
                    label: 'Send report',
                    busy: busy,
                    onPressed: _submit,
                  ),
                  LifecycleActionButton(
                    label: 'Cancel',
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

class _IssueTypeOption extends StatelessWidget {
  const _IssueTypeOption({
    required this.selected,
    required this.enabled,
    required this.onTap,
    required this.title,
    required this.subtitle,
    super.key,
  });

  final bool selected;
  final bool enabled;
  final VoidCallback onTap;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      enabled: enabled,
      selected: selected,
      onTap: onTap,
      leading: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
      ),
      title: Text(title),
      subtitle: Text(subtitle),
    );
  }
}
