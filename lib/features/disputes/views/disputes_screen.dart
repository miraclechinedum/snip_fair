import 'package:auto_route/auto_route.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:iconsax/iconsax.dart';
import 'package:intl/intl.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/domain/entities/dispute_list/dispute.dart';
import 'package:snip_fair/core/presentation/theme/app_colors.dart';
import 'package:snip_fair/core/presentation/widgets/app_text.dart';
import 'package:snip_fair/core/presentation/widgets/custom_appbar.dart';
import 'package:snip_fair/core/presentation/widgets/list_load_error.dart';
import 'package:snip_fair/core/presentation/widgets/support_webview_widget.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/core/utils/utils.dart';
import 'package:snip_fair/features/disputes/cubit/disputes_cubit.dart';
import 'package:snip_fair/features/disputes/dispute_presentation.dart';

/// The signed-in user's appointment disputes (customer or stylist).
///
/// The list, search and filters are native; a dispute's details and its
/// conversation with support stay on the website's dispute page, opened
/// signed in (one-time session code) exactly as before.
@RoutePage()
class DisputesScreen extends StatelessWidget implements AutoRouteWrapper {
  const DisputesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DisputesView(viewerId: registeredSessionStatus?.userId);
  }

  @override
  Widget wrappedRoute(BuildContext context) {
    return BlocProvider(
      create: (context) => getIt<DisputesCubit>()..fetchDisputes(),
      child: this,
    );
  }
}

/// Opens one dispute's details.
typedef OpenDispute = void Function(BuildContext context, Dispute dispute);

void _openDisputeOnWebsite(BuildContext context, Dispute dispute) {
  context.router.pushWidget(
    SupportWebViewWidget(
      title: 'Dispute ${disputeReference(dispute)}',
      webPath: 'disputes/${dispute.id}',
    ),
  );
}

class DisputesView extends StatefulWidget {
  const DisputesView({
    this.viewerId,
    this.onOpenDispute = _openDisputeOnWebsite,
    super.key,
  });

  /// The signed-in user's id: decides who the other party is.
  final String? viewerId;
  final OpenDispute onOpenDispute;

  @override
  State<DisputesView> createState() => _DisputesViewState();
}

class _DisputesViewState extends State<DisputesView> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearFilters(DisputesCubit cubit) {
    _searchController.clear();
    cubit.clearFilters();
    AppHelper.unfocus(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.grey5,
      appBar: const CustomAppBar(),
      body: BlocBuilder<DisputesCubit, DisputesState>(
        builder: (context, state) {
          final cubit = context.read<DisputesCubit>();
          Future<void> refresh() => cubit.fetchDisputes();

          final firstLoad =
              state.disputes.isEmpty && (state.isLoading || !state.hasLoaded);
          final failed = state.errorMessage != null;

          final header = _Header(
            total: state.disputes.length,
            loaded: !firstLoad && !(failed && state.disputes.isEmpty),
          );

          if (firstLoad) {
            return Column(
              children: [
                header,
                const Expanded(
                  child: Center(
                    child: CircularProgressIndicator(
                      key: Key('disputes-loading'),
                    ),
                  ),
                ),
              ],
            );
          }

          if (failed && state.disputes.isEmpty) {
            return RefreshIndicator(
              onRefresh: refresh,
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: ConstrainedBox(
                    constraints:
                        BoxConstraints(minHeight: constraints.maxHeight),
                    child: Column(
                      children: [
                        header,
                        _ErrorState(
                          message: state.errorMessage!,
                          onRetry: refresh,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }

          final visible = filterDisputes(
            state.disputes,
            query: state.query,
            status: state.status,
            priority: state.priority,
            viewerId: widget.viewerId,
          );

          final children = <Widget>[
            header,
            if (failed)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: ListRefreshFailedBanner(onRetry: refresh),
              ),
            if (state.disputes.isEmpty)
              const _EmptyState()
            else ...[
              _Filters(
                controller: _searchController,
                state: state,
                onClear: () => _clearFilters(cubit),
              ),
              if (state.hasFilters)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: AppText(
                    key: const Key('disputes-result-count'),
                    text: 'Showing ${visible.length} of '
                        '${state.disputes.length}',
                    fontSize: 12,
                    color: AppColors.grey3,
                  ),
                ),
              if (visible.isEmpty)
                _NoMatches(onClear: () => _clearFilters(cubit))
              else
                for (final dispute in visible)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: DisputeCard(
                      dispute: dispute,
                      viewerId: widget.viewerId,
                      onViewDetails: () =>
                          widget.onOpenDispute(context, dispute),
                    ),
                  ),
            ],
            const SizedBox(height: 24),
          ];

          return RefreshIndicator(
            onRefresh: refresh,
            child: ListView(
              key: const Key('disputes-list'),
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: children,
            ),
          );
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.total, required this.loaded});

  final int total;

  /// False while loading or failed: no count is shown (it is unknown).
  final bool loaded;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppText(
                  key: Key('disputes-title'),
                  text: 'Disputes',
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: AppColors.black,
                ),
                SizedBox(height: 4),
                AppText(
                  text: 'Manage and track your appointment disputes.',
                  fontSize: 13,
                  color: AppColors.grey3,
                ),
              ],
            ),
          ),
          if (loaded) ...[
            const SizedBox(width: 12),
            Container(
              key: const Key('disputes-total-count'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.primaryColor.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  AppText(
                    text: '$total',
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryColor,
                  ),
                  const AppText(
                    text: 'Total',
                    fontSize: 11,
                    color: AppColors.primaryColor,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Filters extends StatelessWidget {
  const _Filters({
    required this.controller,
    required this.state,
    required this.onClear,
  });

  final TextEditingController controller;
  final DisputesState state;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<DisputesCubit>();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        children: [
          TextField(
            key: const Key('disputes-search'),
            controller: controller,
            onChanged: cubit.search,
            textInputAction: TextInputAction.search,
            decoration: _inputDecoration(
              hint: 'Search by reference, name, service or reason',
            ).copyWith(
              prefixIcon: const Icon(
                Iconsax.search_normal_1,
                size: 18,
                color: AppColors.grey3,
              ),
              suffixIcon: state.query.isEmpty
                  ? null
                  : IconButton(
                      key: const Key('disputes-search-clear'),
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () {
                        controller.clear();
                        cubit.search('');
                      },
                    ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _FilterDropdown(
                  key: const Key('disputes-status-filter'),
                  label: 'Status',
                  allLabel: 'All statuses',
                  value: state.status,
                  values: disputeStatuses,
                  onChanged: cubit.filterStatus,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _FilterDropdown(
                  key: const Key('disputes-priority-filter'),
                  label: 'Priority',
                  allLabel: 'All priorities',
                  value: state.priority,
                  values: disputePriorities,
                  onChanged: cubit.filterPriority,
                ),
              ),
            ],
          ),
          if (state.hasFilters)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: const Key('disputes-clear-filters'),
                onPressed: onClear,
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Clear filters'),
              ),
            ),
        ],
      ),
    );
  }
}

InputDecoration _inputDecoration({String? hint, String? label}) {
  OutlineInputBorder border(Color color) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: color),
      );
  return InputDecoration(
    hintText: hint,
    labelText: label,
    isDense: true,
    filled: true,
    fillColor: Colors.white,
    hintStyle: const TextStyle(fontSize: 13, color: AppColors.grey2),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    border: border(AppColors.grey1),
    enabledBorder: border(AppColors.grey1),
    focusedBorder: border(AppColors.primaryColor),
  );
}

class _FilterDropdown extends StatelessWidget {
  const _FilterDropdown({
    required this.label,
    required this.allLabel,
    required this.value,
    required this.values,
    required this.onChanged,
    super.key,
  });

  final String label;
  final String allLabel;
  final String? value;
  final List<String> values;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String?>(
      // Keyed on the value so "Clear filters" resets what it shows.
      key: ValueKey('$label-$value'),
      initialValue: value,
      isExpanded: true,
      icon: const Icon(Iconsax.arrow_down_1, size: 16),
      decoration: _inputDecoration(label: label),
      // Inherit the app's text style (font family); only size and colour
      // change.
      style: (Theme.of(context).textTheme.bodyMedium ?? const TextStyle())
          .copyWith(fontSize: 13, color: AppColors.black),
      items: [
        DropdownMenuItem<String?>(
          child: Text(allLabel, overflow: TextOverflow.ellipsis),
        ),
        for (final v in values)
          DropdownMenuItem<String?>(
            value: v,
            child: Text(disputeLabel(v), overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

/// One dispute in the list.
class DisputeCard extends StatelessWidget {
  const DisputeCard({
    required this.dispute,
    required this.onViewDetails,
    this.viewerId,
    super.key,
  });

  final Dispute dispute;
  final String? viewerId;
  final VoidCallback onViewDetails;

  static final _date = DateFormat('d MMM yyyy');

  @override
  Widget build(BuildContext context) {
    final party = disputeCounterparty(dispute, viewerId);
    final service = dispute.appointment?.portfolio?.title?.trim();
    final reason = dispute.comment?.trim();
    final created = dispute.createdAt;
    final id = dispute.id;

    return Container(
      key: Key('dispute-card-$id'),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.grey1),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const AppText(
                      text: 'Reference',
                      fontSize: 11,
                      color: AppColors.grey3,
                    ),
                    AppText(
                      key: Key('dispute-ref-$id'),
                      text: disputeReference(dispute),
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _Chip(
                key: Key('dispute-status-$id'),
                text: disputeLabel(dispute.status),
                color: disputeStatusColor(dispute.status),
                background: disputeStatusBackground(dispute.status),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _Avatar(name: party.displayName, avatar: party.avatar),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppText(
                      text: party.role,
                      fontSize: 11,
                      color: AppColors.grey3,
                    ),
                    AppText(
                      key: Key('dispute-party-$id'),
                      text: party.displayName,
                      fontWeight: FontWeight.w600,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _Detail(
            icon: Iconsax.scissor,
            label: 'Appointment',
            value: (service == null || service.isEmpty)
                ? 'Service not available'
                : service,
            valueKey: Key('dispute-service-$id'),
          ),
          const SizedBox(height: 8),
          _Detail(
            icon: Iconsax.message_text,
            label: 'Reason',
            value:
                (reason == null || reason.isEmpty) ? 'No reason given' : reason,
            valueKey: Key('dispute-reason-$id'),
            maxLines: 3,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Iconsax.calendar_1,
                    size: 14,
                    color: AppColors.grey3,
                  ),
                  const SizedBox(width: 4),
                  AppText(
                    key: Key('dispute-date-$id'),
                    text: created == null
                        ? 'Date unknown'
                        : 'Submitted ${_date.format(created.toLocal())}',
                    fontSize: 12,
                    color: AppColors.grey3,
                  ),
                ],
              ),
              _Chip(
                key: Key('dispute-priority-$id'),
                text: '${disputeLabel(dispute.priority)} priority',
                color: Colors.white,
                background: disputePriorityColor(dispute.priority),
                icon: Iconsax.flag,
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 42,
            child: OutlinedButton.icon(
              key: Key('dispute-view-details-$id'),
              onPressed: id == null ? null : onViewDetails,
              icon: const Icon(Iconsax.document_text, size: 18),
              label: const Text('View Details'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primaryColor,
                side: const BorderSide(color: AppColors.primaryColor),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail({
    required this.icon,
    required this.label,
    required this.value,
    required this.valueKey,
    this.maxLines = 2,
  });

  final IconData icon;
  final String label;
  final String value;
  final Key valueKey;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 16, color: AppColors.grey3),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppText(text: label, fontSize: 11, color: AppColors.grey3),
              AppText(
                key: valueKey,
                text: value,
                fontSize: 13,
                maxLines: maxLines,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.text,
    required this.color,
    required this.background,
    this.icon,
    super.key,
  });

  final String text;
  final Color color;
  final Color background;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          AppText(
            text: text,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ],
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.name, this.avatar});

  final String name;
  final String? avatar;

  @override
  Widget build(BuildContext context) {
    final url = avatar?.trim();
    final hasImage = url != null && url.isNotEmpty;
    final parts = name.split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    final initials = parts.take(2).map((p) => p[0].toUpperCase()).join();
    return CircleAvatar(
      radius: 18,
      backgroundColor: AppColors.primaryColor.withValues(alpha: 0.1),
      backgroundImage:
          hasImage ? CachedNetworkImageProvider(url.completeImagePath()) : null,
      child: hasImage
          ? null
          : AppText(
              text: initials.isEmpty ? '?' : initials,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.primaryColor,
            ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const Key('disputes-empty'),
      padding: const EdgeInsets.fromLTRB(32, 48, 32, 24),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.primaryColor.withValues(alpha: 0.08),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Iconsax.tick_circle,
              size: 40,
              color: AppColors.primaryColor,
            ),
          ),
          const SizedBox(height: 16),
          const AppText(
            text: "You're all caught up!",
            fontSize: 18,
            fontWeight: FontWeight.w700,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          const AppText(
            text: "You don't have any appointment disputes at the moment.",
            color: AppColors.grey3,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _NoMatches extends StatelessWidget {
  const _NoMatches({required this.onClear});

  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const Key('disputes-no-matches'),
      padding: const EdgeInsets.fromLTRB(32, 32, 32, 16),
      child: Column(
        children: [
          const Icon(
            Iconsax.search_status,
            size: 36,
            color: AppColors.grey3,
          ),
          const SizedBox(height: 12),
          const AppText(
            text: 'No disputes match your search',
            fontSize: 16,
            fontWeight: FontWeight.w600,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          const AppText(
            text: 'Try a different search or clear the filters.',
            color: AppColors.grey3,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          TextButton(onPressed: onClear, child: const Text('Clear filters')),
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const Key('disputes-error'),
      padding: const EdgeInsets.fromLTRB(32, 48, 32, 24),
      child: Column(
        children: [
          const Icon(Icons.cloud_off, size: 40, color: AppColors.grey3),
          const SizedBox(height: 12),
          const AppText(
            text: "Couldn't load your disputes",
            fontSize: 16,
            fontWeight: FontWeight.w600,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          AppText(
            key: const Key('disputes-error-message'),
            text: message,
            color: AppColors.grey3,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          TextButton(
            key: const Key('disputes-retry'),
            onPressed: onRetry,
            child: const Text('Try again'),
          ),
        ],
      ),
    );
  }
}
