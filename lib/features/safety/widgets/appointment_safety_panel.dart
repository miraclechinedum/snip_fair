import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:snip_fair/core/presentation/theme/app_colors.dart';
import 'package:snip_fair/features/safety/cubit/appointment_safety_cubit.dart';
import 'package:snip_fair/features/safety/cubit/appointment_share_cubit.dart';
import 'package:snip_fair/features/safety/data/safety_copy.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';
import 'package:snip_fair/features/safety/widgets/checkin_card.dart';
import 'package:snip_fair/features/safety/widgets/location_sharing_section.dart';
import 'package:snip_fair/features/safety/widgets/safety_common.dart';
import 'package:snip_fair/features/safety/widgets/safety_sheet.dart';
import 'package:snip_fair/features/safety/widgets/safety_user_actions.dart';

/// `available_actions` values this panel acts on (SAFETY_ARCHITECTURE.md §3).
abstract final class SafetyActions {
  static const safety = 'safety';
  static const share = 'share';
  static const shareLocation = 'share_location';
  static const checkin = 'checkin';
}

/// The safety section of an appointment detail screen (customer and
/// stylist). Embedded by the appointment detail screens; owns its own
/// cubit.
///
/// Shows pending check-ins, the Safety button (`safety`), location sharing
/// (`share_location`), Share appointment (`share`: one tap opens the native
/// share sheet with a link), Stop sharing (when the user has live links),
/// Report and Block.
class AppointmentSafetyPanel extends StatelessWidget {
  const AppointmentSafetyPanel({
    required this.appointmentId,
    required this.viewerRole,
    required this.status,
    required this.availableActions,
    this.counterpartyUserId,
    this.counterpartyName,
    super.key,
  });

  final String appointmentId;

  /// 'customer' | 'stylist'.
  final String viewerRole;
  final String status;
  final List<String> availableActions;
  final String? counterpartyUserId;
  final String? counterpartyName;

  @override
  Widget build(BuildContext context) {
    if (appointmentId.trim().isEmpty) return const SizedBox.shrink();
    return MultiBlocProvider(
      key: ValueKey('safety-panel-$appointmentId'),
      providers: [
        BlocProvider(
          create: (_) => AppointmentSafetyCubit(
            appointmentId: appointmentId,
            viewerRole: viewerRole,
            repository: SafetyDeps.repository,
            sharingService: SafetyDeps.locationSharing,
            canPoll: () =>
                _PanelBodyState.visiblePanels.contains(appointmentId),
          ),
        ),
        BlocProvider(
          create: (_) => AppointmentShareCubit(
            SafetyDeps.repository,
            SafetyDeps.shareSheet,
            appointmentId: appointmentId,
          ),
        ),
      ],
      child: _PanelBody(panel: this),
    );
  }
}

class _PanelBody extends StatefulWidget {
  const _PanelBody({required this.panel});

  final AppointmentSafetyPanel panel;

  @override
  State<_PanelBody> createState() => _PanelBodyState();
}

class _PanelBodyState extends State<_PanelBody> {
  /// Appointment ids whose panel is on the top-most route (polling gate).
  static final Set<String> visiblePanels = {};

  AppointmentSafetyPanel get panel => widget.panel;

  bool get _locationEnabled =>
      panel.availableActions.contains(SafetyActions.shareLocation);

  /// Statuses after which links the user already sent can still be live
  /// (they expire after the appointment, not at completion).
  static const _linksOutliveSharing = {'completed', 'escalated'};

  String get _counterpartyName {
    final name = panel.counterpartyName?.trim();
    if (name != null && name.isNotEmpty) return name;
    return panel.viewerRole == 'stylist' ? 'your client' : 'your stylist';
  }

  @override
  void initState() {
    super.initState();
    unawaited(
      context.read<AppointmentSafetyCubit>().start(
            status: panel.status,
            locationEnabled: _locationEnabled,
          ),
    );
    final counterpartyId = panel.counterpartyUserId;
    if (counterpartyId != null && counterpartyId.isNotEmpty) {
      unawaited(SafetyDeps.blockedUsers.load());
    }
    if (panel.availableActions.contains(SafetyActions.share) ||
        _linksOutliveSharing.contains(panel.status)) {
      unawaited(context.read<AppointmentShareCubit>().loadActiveLinks());
    }
  }

  Future<void> _share({Rect? origin}) async {
    // From the Safety sheet (already closed) there is no tapped control: the
    // panel anchors the iPad popover instead.
    final result = await context
        .read<AppointmentShareCubit>()
        .share(origin: origin ?? shareOriginOf(context));
    if (!mounted) return;
    final message = result.message;
    if (message != null) showSafetySnack(context, message);
  }

  Future<void> _stopSharing() async {
    final confirmed = await confirmSafetyAction(
      context,
      title: SafetyCopy.stopSharingTitle,
      message: SafetyCopy.stopSharingMessage,
      confirmLabel: SafetyCopy.stopSharingLabel,
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    final result = await context.read<AppointmentShareCubit>().stopSharing();
    if (!mounted) return;
    final message = result.message;
    if (message != null) showSafetySnack(context, message);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateVisibility();
  }

  @override
  void didUpdateWidget(covariant _PanelBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateVisibility();
    if (oldWidget.panel.status != panel.status ||
        oldWidget.panel.availableActions.contains(
              SafetyActions.shareLocation,
            ) !=
            _locationEnabled) {
      context.read<AppointmentSafetyCubit>().updateAppointment(
            status: panel.status,
            locationEnabled: _locationEnabled,
          );
    }
  }

  void _updateVisibility() {
    final route = ModalRoute.of(context);
    if (route == null || route.isCurrent) {
      visiblePanels.add(panel.appointmentId);
    } else {
      visiblePanels.remove(panel.appointmentId);
    }
  }

  @override
  void dispose() {
    visiblePanels.remove(panel.appointmentId);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Re-evaluated on every build, which happens when routes change above.
    _updateVisibility();
    final actions = panel.availableActions;
    final checkins = context.select(
      (AppointmentSafetyCubit cubit) => cubit.state.checkins,
    );
    final hasSafety = actions.contains(SafetyActions.safety);
    final hasShare = actions.contains(SafetyActions.share);
    final hasLiveLinks = context.select(
      (AppointmentShareCubit cubit) => cubit.state.hasActiveLinks,
    );
    final counterpartyId = panel.counterpartyUserId;
    final hasCounterparty = counterpartyId != null && counterpartyId.isNotEmpty;

    if (!hasSafety &&
        !hasShare &&
        !hasLiveLinks &&
        !_locationEnabled &&
        checkins.isEmpty &&
        !hasCounterparty) {
      return const SizedBox.shrink();
    }

    return Container(
      key: const ValueKey('appointment-safety-panel'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.grey1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final checkin in checkins) CheckinCard(checkin: checkin),
          if (checkins.isNotEmpty) const SizedBox(height: 8),
          if (hasSafety) ...[
            _SafetyButton(
              onPressed: () => showAppointmentSafetySheet(
                context,
                cubit: context.read<AppointmentSafetyCubit>(),
                onShare: hasShare ? _share : null,
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (_locationEnabled) ...[
            LocationSharingSection(counterpartyName: _counterpartyName),
            const SizedBox(height: 12),
          ],
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              if (hasShare) _ShareAppointmentLink(onShare: _share),
              if (hasLiveLinks)
                _StopSharingLink(onPressed: _stopSharing),
              _PanelLink(
                key: const ValueKey('safety-panel-report'),
                icon: Icons.flag_outlined,
                label: 'Report a concern',
                onPressed: () => openSafetyReportForm(
                  context,
                  appointmentId: panel.appointmentId,
                  reportedUserId: counterpartyId,
                  reportedName: panel.counterpartyName,
                ),
              ),
              if (hasCounterparty)
                _BlockLink(
                  userId: counterpartyId,
                  name: panel.counterpartyName,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The prominent Safety button.
class _SafetyButton extends StatelessWidget {
  const _SafetyButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: SafetyCopy.safetyButtonSemantics,
      child: FilledButton.icon(
        key: const ValueKey('safety-button'),
        style: FilledButton.styleFrom(
          backgroundColor: kSafetyRed,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(56),
          textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        onPressed: onPressed,
        icon: const Icon(Icons.shield_outlined, size: 26),
        label: const Text(SafetyCopy.safetyButtonLabel),
      ),
    );
  }
}

/// "Share appointment": one tap opens the native share sheet. Shows a
/// spinner and ignores taps while the link is being prepared.
class _ShareAppointmentLink extends StatelessWidget {
  const _ShareAppointmentLink({required this.onShare});

  final Future<void> Function({Rect? origin}) onShare;

  @override
  Widget build(BuildContext context) {
    final sharing = context.select(
      (AppointmentShareCubit cubit) => cubit.state.sharing,
    );
    return TextButton.icon(
      key: const ValueKey('safety-panel-share'),
      style: TextButton.styleFrom(
        minimumSize: const Size(kSafetyMinTapTarget, kSafetyMinTapTarget),
        foregroundColor: AppColors.primaryColor,
      ),
      onPressed: sharing ? null : () => onShare(origin: shareOriginOf(context)),
      icon: sharing
          ? const SizedBox.square(
              key: ValueKey('safety-panel-share-loading'),
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.ios_share, size: 20),
      label: Text(
        sharing
            ? SafetyCopy.sharingInProgressLabel
            : SafetyCopy.shareAppointmentLabel,
      ),
    );
  }
}

class _StopSharingLink extends StatelessWidget {
  const _StopSharingLink({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final stopping = context.select(
      (AppointmentShareCubit cubit) => cubit.state.stopping,
    );
    return TextButton.icon(
      key: const ValueKey('safety-panel-stop-sharing'),
      style: TextButton.styleFrom(
        minimumSize: const Size(kSafetyMinTapTarget, kSafetyMinTapTarget),
        foregroundColor: kSafetyRed,
      ),
      onPressed: stopping ? null : onPressed,
      icon: const Icon(Icons.link_off, size: 20),
      label: const Text(SafetyCopy.stopSharingLabel),
    );
  }
}

class _PanelLink extends StatelessWidget {
  const _PanelLink({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.color,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      style: TextButton.styleFrom(
        minimumSize: const Size(kSafetyMinTapTarget, kSafetyMinTapTarget),
        foregroundColor: color ?? AppColors.primaryColor,
      ),
      onPressed: onPressed,
      icon: Icon(icon, size: 20),
      label: Text(label),
    );
  }
}

class _BlockLink extends StatefulWidget {
  const _BlockLink({required this.userId, this.name});

  final String userId;
  final String? name;

  @override
  State<_BlockLink> createState() => _BlockLinkState();
}

class _BlockLinkState extends State<_BlockLink> {
  StreamSubscription<List<BlockedUser>>? _sub;
  bool _blocked = false;

  @override
  void initState() {
    super.initState();
    final store = SafetyDeps.blockedUsers;
    _blocked = store.isBlocked(widget.userId) ?? false;
    _sub = store.changes.listen((_) {
      if (!mounted) return;
      setState(() => _blocked = store.isBlocked(widget.userId) ?? false);
    });
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.name?.trim();
    final who = name == null || name.isEmpty ? 'user' : name;
    return _blocked
        ? _PanelLink(
            key: const ValueKey('safety-panel-unblock'),
            icon: Icons.lock_open,
            label: 'Unblock $who',
            onPressed: () => confirmAndUnblockUser(
              context,
              userId: widget.userId,
              name: widget.name,
            ),
          )
        : _PanelLink(
            key: const ValueKey('safety-panel-block'),
            icon: Icons.block,
            label: 'Block $who',
            color: kSafetyRed,
            onPressed: () => confirmAndBlockUser(
              context,
              userId: widget.userId,
              name: widget.name,
            ),
          );
  }
}
