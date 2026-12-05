import 'dart:async';

import 'package:flutter/material.dart';
import 'package:snip_fair/features/safety/data/safety_copy.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';
import 'package:snip_fair/features/safety/views/safety_report_form_screen.dart';
import 'package:snip_fair/features/safety/widgets/safety_common.dart';

/// Asks for confirmation, then blocks [userId]. True when blocked.
Future<bool> confirmAndBlockUser(
  BuildContext context, {
  required String userId,
  String? name,
}) async {
  final who = (name == null || name.trim().isEmpty) ? 'This user' : name.trim();
  final confirmed = await confirmSafetyAction(
    context,
    title: 'Block $who?',
    message: SafetyCopy.blockExplanation(who),
    confirmLabel: 'Block',
    destructive: true,
  );
  if (!confirmed || !context.mounted) return false;
  final result = await SafetyDeps.blockedUsers.block(userId, name: name);
  if (!context.mounted) return result.ok;
  showSafetySnack(
    context,
    result.ok
        ? '$who is blocked. Existing bookings are not cancelled.'
        : result.message ?? "We couldn't block this user.",
  );
  return result.ok;
}

/// Asks for confirmation, then unblocks [userId]. True when unblocked.
Future<bool> confirmAndUnblockUser(
  BuildContext context, {
  required String userId,
  String? name,
}) async {
  final who = (name == null || name.trim().isEmpty) ? 'this user' : name.trim();
  final confirmed = await confirmSafetyAction(
    context,
    title: 'Unblock $who?',
    message: 'You will be able to book with and message each other again.',
    confirmLabel: 'Unblock',
  );
  if (!confirmed || !context.mounted) return false;
  final result = await SafetyDeps.blockedUsers.unblock(userId);
  if (!context.mounted) return result.ok;
  showSafetySnack(
    context,
    result.ok
        ? 'Unblocked.'
        : result.message ?? "We couldn't unblock this user.",
  );
  return result.ok;
}

Future<void> openSafetyReportForm(
  BuildContext context, {
  String? appointmentId,
  String? reportedUserId,
  String? reportedName,
}) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SafetyReportFormScreen(
        appointmentId: appointmentId,
        reportedUserId: reportedUserId,
        reportedName: reportedName,
      ),
    ),
  );
}

enum _UserSafetyAction { report, block, unblock }

/// "⋮" menu with Report / Block (or Unblock) for a user — used on the stylist
/// profile and in chat.
class SafetyUserMenu extends StatefulWidget {
  const SafetyUserMenu({
    required this.userId,
    this.userName,
    this.appointmentId,
    this.iconColor,
    super.key,
  });

  final String userId;
  final String? userName;
  final String? appointmentId;
  final Color? iconColor;

  @override
  State<SafetyUserMenu> createState() => _SafetyUserMenuState();
}

class _SafetyUserMenuState extends State<SafetyUserMenu> {
  StreamSubscription<List<BlockedUser>>? _sub;
  bool? _blocked;

  @override
  void initState() {
    super.initState();
    final store = SafetyDeps.blockedUsers;
    _blocked = store.isBlocked(widget.userId);
    _sub = store.changes.listen((_) {
      if (mounted) setState(() => _blocked = store.isBlocked(widget.userId));
    });
    unawaited(store.load());
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  Future<void> _onSelected(_UserSafetyAction action) async {
    switch (action) {
      case _UserSafetyAction.report:
        await openSafetyReportForm(
          context,
          appointmentId: widget.appointmentId,
          reportedUserId: widget.userId,
          reportedName: widget.userName,
        );
      case _UserSafetyAction.block:
        await confirmAndBlockUser(
          context,
          userId: widget.userId,
          name: widget.userName,
        );
      case _UserSafetyAction.unblock:
        await confirmAndUnblockUser(
          context,
          userId: widget.userId,
          name: widget.userName,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<_UserSafetyAction>(
      key: const ValueKey('safety-user-menu'),
      tooltip: 'Report or block',
      icon: Icon(Icons.more_vert, color: widget.iconColor),
      onSelected: _onSelected,
      itemBuilder: (context) => [
        const PopupMenuItem(
          value: _UserSafetyAction.report,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.flag_outlined),
            title: Text('Report'),
          ),
        ),
        if (_blocked ?? false)
          const PopupMenuItem(
            value: _UserSafetyAction.unblock,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.lock_open),
              title: Text('Unblock'),
            ),
          )
        else
          const PopupMenuItem(
            value: _UserSafetyAction.block,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.block, color: kSafetyRed),
              title: Text('Block user'),
            ),
          ),
      ],
    );
  }
}
