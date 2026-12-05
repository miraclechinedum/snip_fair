import 'dart:async';

import 'package:flutter/material.dart';
import 'package:snip_fair/core/domain/entities/appointment_lifecycle/counterparty_block_state.dart';
import 'package:snip_fair/core/presentation/theme/app_colors.dart';
import 'package:snip_fair/core/presentation/widgets/buttons/custom_button.dart';
import 'package:snip_fair/features/safety/data/safety_copy.dart';
import 'package:snip_fair/features/safety/widgets/safety_common.dart';

/// The messaging action of an appointment details screen (customer and
/// stylist), from the backend's `counterparty_block_state`:
///  - none: Send a Message;
///  - blocked_by_me: why messaging is off, and Unblock (name);
///  - blocked_by_them: why messaging is off; no unblock (only they can);
///  - unknown (not sent): nothing.
///
/// After an unblock — here or anywhere else in the app (the Safety panel's
/// Block/Unblock, Account › Blocked users) — [onRefresh] reloads the
/// appointment so the state comes from the backend again.
class AppointmentMessagingSection extends StatefulWidget {
  const AppointmentMessagingSection({
    required this.blockState,
    required this.onMessage,
    required this.onRefresh,
    this.counterpartyUserId,
    this.counterpartyName,
    super.key,
  });

  final CounterpartyBlockState blockState;
  final String? counterpartyUserId;
  final String? counterpartyName;
  final VoidCallback onMessage;
  final Future<void> Function() onRefresh;

  @override
  State<AppointmentMessagingSection> createState() =>
      _AppointmentMessagingSectionState();
}

class _AppointmentMessagingSectionState
    extends State<AppointmentMessagingSection> {
  StreamSubscription<Object?>? _blockChanges;
  bool _unblocking = false;

  String get _name {
    final name = widget.counterpartyName?.trim();
    return name == null || name.isEmpty ? 'this user' : name;
  }

  @override
  void initState() {
    super.initState();
    // A block or unblock made elsewhere in the app: re-read the appointment.
    _blockChanges = SafetyDeps.blockedUsers.changes.listen((_) {
      final userId = widget.counterpartyUserId;
      if (!mounted || userId == null || _unblocking) return;
      final blockedByMeLocally = SafetyDeps.blockedUsers.isBlocked(userId);
      if (blockedByMeLocally == null) return;
      final shownAsBlockedByMe =
          widget.blockState == CounterpartyBlockState.blockedByMe;
      if (blockedByMeLocally != shownAsBlockedByMe) {
        unawaited(widget.onRefresh());
      }
    });
  }

  @override
  void dispose() {
    unawaited(_blockChanges?.cancel());
    super.dispose();
  }

  Future<void> _unblock() async {
    final userId = widget.counterpartyUserId;
    if (userId == null || userId.isEmpty || _unblocking) return;
    final confirmed = await confirmSafetyAction(
      context,
      title: 'Unblock $_name?',
      message: 'You will be able to book with and message each other again.',
      confirmLabel: 'Unblock',
    );
    if (!confirmed || !mounted) return;
    // Loading only while the request runs (not behind the dialog).
    setState(() => _unblocking = true);
    try {
      final result = await SafetyDeps.blockedUsers.unblock(userId);
      if (!mounted) return;
      showSafetySnack(
        context,
        result.ok
            ? 'Unblocked.'
            : result.message ?? "We couldn't unblock this user.",
      );
      // The backend decides what is allowed now (e.g. they may still block
      // you): re-read the appointment.
      if (result.ok) await widget.onRefresh();
    } finally {
      if (mounted) setState(() => _unblocking = false);
    }
  }

  Widget _explanation(String text, Key key) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.block, size: 18, color: AppColors.grey3),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                key: key,
                style: const TextStyle(color: AppColors.grey3, height: 1.4),
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    switch (widget.blockState) {
      case CounterpartyBlockState.none:
        return CustomButton(
          key: const ValueKey('appointment-send-message'),
          title: 'Send a Message',
          onPressed: widget.onMessage,
          gradient: null,
          background: const Color(0xff374757),
        );
      case CounterpartyBlockState.blockedByMe:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _explanation(
              SafetyCopy.blockedByMeMessage(_name),
              const ValueKey('appointment-blocked-by-me'),
            ),
            CustomButton(
              key: const ValueKey('appointment-unblock'),
              title: 'Unblock $_name',
              isLoading: _unblocking,
              onPressed: _unblocking ? null : _unblock,
              gradient: null,
              isOutline: true,
              background: Colors.white,
              textColor: AppColors.black,
              borderColor: AppColors.grey1,
            ),
          ],
        );
      case CounterpartyBlockState.blockedByThem:
        return _explanation(
          SafetyCopy.blockedByThemMessage,
          const ValueKey('appointment-blocked-by-them'),
        );
      case CounterpartyBlockState.unknown:
        return const SizedBox.shrink();
    }
  }
}
