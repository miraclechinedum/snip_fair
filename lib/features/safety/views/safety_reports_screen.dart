import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:snip_fair/core/presentation/theme/app_colors.dart';
import 'package:snip_fair/core/presentation/widgets/list_load_error.dart';
import 'package:snip_fair/core/utils/base/process_state.dart';
import 'package:snip_fair/features/safety/cubit/safety_reports_cubit.dart';
import 'package:snip_fair/features/safety/data/safety_copy.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';
import 'package:snip_fair/features/safety/widgets/safety_common.dart';
import 'package:snip_fair/features/safety/widgets/safety_user_actions.dart';

String _formatDate(DateTime? date) =>
    date == null ? '' : DateFormat('d MMM yyyy, HH:mm').format(date.toLocal());

/// "My safety reports" (`GET /safety/reports`): the reporter's own only.
class SafetyReportsScreen extends StatelessWidget {
  const SafetyReportsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => SafetyReportsCubit(SafetyDeps.repository)..load(),
      child: const _SafetyReportsView(),
    );
  }
}

class _SafetyReportsView extends StatelessWidget {
  const _SafetyReportsView();

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SafetyReportsCubit>();
    return Scaffold(
      appBar: AppBar(title: const Text('My safety reports')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.primaryColor,
        foregroundColor: Colors.white,
        onPressed: () async {
          await openSafetyReportForm(context);
          await cubit.load(silent: true);
        },
        icon: const Icon(Icons.flag_outlined),
        label: const Text('New report'),
      ),
      body: BlocBuilder<SafetyReportsCubit,
          ProcessState<List<SafetyReportSummary>>>(
        builder: (context, state) {
          final reports = state.data;
          if (reports == null) {
            if (state.hasError) {
              return ListLoadError(
                error: state.error,
                title: "Couldn't load your reports",
                onRetry: cubit.load,
              );
            }
            return const Center(child: CircularProgressIndicator());
          }
          return RefreshIndicator(
            onRefresh: cubit.load,
            child: reports.isEmpty
                ? ListView(
                    padding: const EdgeInsets.all(24),
                    children: const [
                      Text(
                        "You haven't reported anything. If something feels "
                        'wrong, you can report it from an appointment, a '
                        "stylist's profile or a chat.",
                        textAlign: TextAlign.center,
                      ),
                      SizedBox(height: 16),
                      Text(
                        SafetyCopy.defaultDisclaimer,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.grey3),
                      ),
                    ],
                  )
                : ListView.separated(
                    padding: const EdgeInsets.only(bottom: 88),
                    itemCount: reports.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final report = reports[index];
                      return ListTile(
                        key: ValueKey('safety-report-${report.reference}'),
                        minVerticalPadding: 12,
                        title: Text(
                          SafetyReportCategory.labelFor(report.category),
                        ),
                        subtitle: Text(
                          'Ref ${report.reference} · '
                          '${_formatDate(report.createdAt)}',
                        ),
                        trailing: _StatusChip(status: report.status),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => SafetyReportDetailScreen(
                              reference: report.reference,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          );
        },
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({this.status});

  final String? status;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.grey5,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        safetyReportStatusLabel(status),
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// One report: status and the outcome message from the Snipfair team.
class SafetyReportDetailScreen extends StatelessWidget {
  const SafetyReportDetailScreen({required this.reference, super.key});

  final String reference;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => SafetyReportDetailCubit(
        SafetyDeps.repository,
        reference: reference,
      )..load(),
      child: Scaffold(
        appBar: AppBar(title: Text('Report $reference')),
        body: BlocBuilder<SafetyReportDetailCubit,
            ProcessState<SafetyReportDetail>>(
          builder: (context, state) {
            final report = state.data;
            if (report == null) {
              if (state.hasError) {
                return ListLoadError(
                  error: state.error,
                  title: "Couldn't load this report",
                  onRetry: context.read<SafetyReportDetailCubit>().load,
                );
              }
              return const Center(child: CircularProgressIndicator());
            }
            return RefreshIndicator(
              onRefresh: context.read<SafetyReportDetailCubit>().load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _Row(label: 'Reference', value: report.reference),
                  _Row(
                    label: 'About',
                    value: SafetyReportCategory.labelFor(report.category),
                  ),
                  _Row(
                    label: 'Status',
                    value: safetyReportStatusLabel(report.status),
                    valueKey: const ValueKey('safety-report-status'),
                  ),
                  _Row(label: 'Sent', value: _formatDate(report.createdAt)),
                  if (report.updatedAt != null)
                    _Row(
                      label: 'Last update',
                      value: _formatDate(report.updatedAt),
                    ),
                  const SizedBox(height: 16),
                  const Text(
                    'Update from Snipfair',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    report.outcomeMessage ??
                        'Our team will review your report. Updates will '
                            'appear here.',
                    key: const ValueKey('safety-report-outcome'),
                    style: const TextStyle(height: 1.4),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    SafetyCopy.defaultDisclaimer,
                    style: TextStyle(color: AppColors.grey3, fontSize: 13),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value, this.valueKey});

  final String label;
  final String value;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(label, style: const TextStyle(color: AppColors.grey3)),
          ),
          Expanded(child: Text(value, key: valueKey)),
        ],
      ),
    );
  }
}
