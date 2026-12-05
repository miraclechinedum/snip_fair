import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:snip_fair/core/presentation/theme/app_colors.dart';
import 'package:snip_fair/features/safety/cubit/safety_report_form_cubit.dart';
import 'package:snip_fair/features/safety/data/evidence_rules.dart';
import 'package:snip_fair/features/safety/data/safety_copy.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';
import 'package:snip_fair/features/safety/views/safety_reports_screen.dart';
import 'package:snip_fair/features/safety/widgets/safety_common.dart';

/// Picks evidence files; replaced in tests.
typedef EvidencePicker = Future<List<EvidenceCandidate>> Function(
  int maxFiles,
);

/// Photos from the gallery (image_picker). Location metadata is not
/// requested.
Future<List<EvidenceCandidate>> pickEvidenceImages(int maxFiles) async {
  if (maxFiles <= 0) return const [];
  final files = maxFiles == 1
      ? [
          await ImagePicker().pickImage(
            source: ImageSource.gallery,
            imageQuality: 85,
            requestFullMetadata: false,
          ),
        ].whereType<XFile>().toList()
      : await ImagePicker().pickMultiImage(
          imageQuality: 85,
          limit: maxFiles,
          requestFullMetadata: false,
        );
  final picked = <EvidenceCandidate>[];
  for (final file in files) {
    var size = 0;
    try {
      size = await File(file.path).length();
    } catch (_) {}
    picked.add(EvidenceCandidate(path: file.path, sizeBytes: size));
  }
  return picked;
}

/// Report a safety concern (`POST /safety/reports`).
class SafetyReportFormScreen extends StatelessWidget {
  const SafetyReportFormScreen({
    this.appointmentId,
    this.reportedUserId,
    this.reportedName,
    this.pickEvidence = pickEvidenceImages,
    super.key,
  });

  final String? appointmentId;
  final String? reportedUserId;
  final String? reportedName;
  final EvidencePicker pickEvidence;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => SafetyReportFormCubit(
        SafetyDeps.repository,
        appointmentId: appointmentId,
        reportedUserId: reportedUserId,
      ),
      child: _ReportFormView(
        reportedName: reportedName,
        pickEvidence: pickEvidence,
      ),
    );
  }
}

class _ReportFormView extends StatelessWidget {
  const _ReportFormView({required this.pickEvidence, this.reportedName});

  final String? reportedName;
  final EvidencePicker pickEvidence;

  Future<void> _addEvidence(BuildContext context) async {
    final cubit = context.read<SafetyReportFormCubit>();
    final remaining = EvidenceRules.maxFiles - cubit.state.evidence.length;
    if (remaining <= 0) return;
    try {
      final picked = await pickEvidence(remaining);
      cubit.addEvidence(picked);
    } catch (_) {
      if (context.mounted) {
        showSafetySnack(context, "Couldn't open your photos.");
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Report a safety concern')),
      body: BlocBuilder<SafetyReportFormCubit, SafetyReportFormState>(
        builder: (context, state) {
          final created = state.created;
          if (created != null) {
            return _ReportSent(reference: created.reference);
          }
          final cubit = context.read<SafetyReportFormCubit>();
          return SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (reportedName != null && reportedName!.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      'About ${reportedName!.trim()}. They will not see your '
                      'name or the details of your report.',
                      style: const TextStyle(color: AppColors.grey3),
                    ),
                  )
                else
                  const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: Text(
                      'Your report goes to the Snipfair team. The person you '
                      'report will not see your name or the details.',
                      style: TextStyle(color: AppColors.grey3),
                    ),
                  ),
                const Text(
                  'What is this about?',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
                ),
                RadioGroup<SafetyReportCategory>(
                  groupValue: state.category,
                  onChanged: (value) {
                    if (value != null) cubit.selectCategory(value);
                  },
                  child: Column(
                    children: [
                      for (final category in SafetyReportCategory.values)
                        RadioListTile<SafetyReportCategory>(
                          key: ValueKey(
                            'safety-category-${category.apiValue}',
                          ),
                          value: category,
                          contentPadding: EdgeInsets.zero,
                          title: Text(category.label),
                        ),
                    ],
                  ),
                ),
                if (state.categoryError != null)
                  Text(
                    state.categoryError!,
                    style: const TextStyle(color: kSafetyRed),
                  ),
                const SizedBox(height: 16),
                TextFormField(
                  key: const ValueKey('safety-report-description'),
                  initialValue: state.description,
                  maxLines: 6,
                  minLines: 4,
                  maxLength: ReportFormRules.maxDescription,
                  onChanged: cubit.setDescription,
                  decoration: InputDecoration(
                    labelText: 'What happened?',
                    alignLabelWithHint: true,
                    border: const OutlineInputBorder(),
                    errorText: state.descriptionError,
                  ),
                ),
                const SizedBox(height: 8),
                _EvidenceSection(
                  state: state,
                  onAdd: () => _addEvidence(context),
                ),
                if (state.submitError != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    state.submitError!,
                    style: const TextStyle(color: kSafetyRed),
                  ),
                ],
                const SizedBox(height: 16),
                const Text(
                  SafetyCopy.defaultDisclaimer,
                  style: TextStyle(color: AppColors.grey3, fontSize: 13),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  key: const ValueKey('safety-report-submit'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(kSafetyMinTapTarget + 4),
                    backgroundColor: AppColors.primaryColor,
                  ),
                  onPressed: state.submitting ? null : cubit.submit,
                  child: state.submitting
                      ? const SizedBox.square(
                          dimension: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Send report'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _EvidenceSection extends StatelessWidget {
  const _EvidenceSection({required this.state, required this.onAdd});

  final SafetyReportFormState state;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SafetyReportFormCubit>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Evidence (optional)',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
        ),
        const Text(
          EvidenceRules.summary,
          style: TextStyle(color: AppColors.grey3, fontSize: 13),
        ),
        const SizedBox(height: 8),
        for (final file in state.evidence)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              EvidenceRules.extensionOf(file.path) == 'pdf'
                  ? Icons.picture_as_pdf
                  : Icons.image_outlined,
            ),
            title:
                Text(file.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              '${(file.sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB',
            ),
            trailing: IconButton(
              tooltip: 'Remove ${file.name}',
              icon: const Icon(Icons.close),
              onPressed: () => cubit.removeEvidence(file.path),
            ),
          ),
        for (final message in state.rejections)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(message, style: const TextStyle(color: kSafetyRed)),
          ),
        OutlinedButton.icon(
          key: const ValueKey('safety-report-add-evidence'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(kSafetyMinTapTarget),
          ),
          onPressed: state.canAddEvidence ? onAdd : null,
          icon: const Icon(Icons.attach_file),
          label: Text(
            state.canAddEvidence
                ? 'Add photos'
                : 'Maximum ${EvidenceRules.maxFiles} files',
          ),
        ),
      ],
    );
  }
}

class _ReportSent extends StatelessWidget {
  const _ReportSent({this.reference});

  final String? reference;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Icon(Icons.check_circle, color: AppColors.success, size: 56),
          const SizedBox(height: 16),
          Text(
            SafetyCopy.reportConfirmation(reference),
            key: const ValueKey('safety-report-confirmation'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, height: 1.4),
          ),
          const SizedBox(height: 24),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(kSafetyMinTapTarget),
              backgroundColor: AppColors.primaryColor,
            ),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Done'),
          ),
          const SizedBox(height: 8),
          TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size.fromHeight(kSafetyMinTapTarget),
            ),
            onPressed: () => Navigator.of(context).pushReplacement(
              MaterialPageRoute<void>(
                builder: (_) => const SafetyReportsScreen(),
              ),
            ),
            child: const Text('View my safety reports'),
          ),
        ],
      ),
    );
  }
}
