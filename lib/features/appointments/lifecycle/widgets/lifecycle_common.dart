import 'dart:async';

import 'package:flutter/material.dart';
import 'package:snip_fair/core/domain/entities/appointment_lifecycle/appointment_lifecycle.dart';
import 'package:snip_fair/core/errors/domain_error.dart';

/// "mm:ss" (or "h:mm:ss" from an hour up) for a countdown; never negative.
String formatCountdown(Duration left) {
  final d = left.isNegative ? Duration.zero : left;
  final hours = d.inHours;
  final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
}

/// The part of a legacy code after its prefix: `SF-123456` → `123456`,
/// `CP-0042AB` → `0042AB`. Exactly what the stylist types — unlike picking
/// the first run of digits, it keeps leading zeros and letters. Empty when
/// there is no code.
String codeSuffix(String? code) {
  final value = code?.trim() ?? '';
  if (value.isEmpty) return '';
  final dash = value.lastIndexOf('-');
  return (dash >= 0 ? value.substring(dash + 1) : value).trim();
}

/// Rebuilds every second until [until], then calls [onDone] once.
class CountdownBuilder extends StatefulWidget {
  const CountdownBuilder({
    required this.until,
    required this.builder,
    this.onDone,
    this.clock,
    super.key,
  });

  final DateTime until;
  final Widget Function(BuildContext context, Duration left) builder;
  final VoidCallback? onDone;
  final DateTime Function()? clock;

  @override
  State<CountdownBuilder> createState() => _CountdownBuilderState();
}

class _CountdownBuilderState extends State<CountdownBuilder> {
  Timer? _timer;
  bool _done = false;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  Duration get _left => widget.until.difference(_now());

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(covariant CountdownBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.until != widget.until) {
      _done = false;
      _start();
    }
  }

  void _start() {
    _timer?.cancel();
    if (_left <= Duration.zero) {
      _finish();
      return;
    }
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_left <= Duration.zero) {
        _timer?.cancel();
        _finish();
      }
      setState(() {});
    });
  }

  void _finish() {
    if (_done) return;
    _done = true;
    final onDone = widget.onDone;
    if (onDone != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) onDone();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _left);
}

/// A tinted card with an icon, a title and a message.
class LifecycleNotice extends StatelessWidget {
  const LifecycleNotice({
    required this.title,
    this.message,
    this.icon = Icons.info_outline,
    this.color = Colors.blueGrey,
    this.child,
    super.key,
  });

  final String title;
  final String? message;
  final IconData icon;
  final Color color;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                if (message != null) ...[
                  const SizedBox(height: 4),
                  Text(message!, style: const TextStyle(fontSize: 13)),
                ],
                if (child != null) ...[
                  const SizedBox(height: 8),
                  child!,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown while `lifecycle.safety_hold` is true.
class SafetyHoldBanner extends StatelessWidget {
  const SafetyHoldBanner({super.key});

  @override
  Widget build(BuildContext context) => const LifecycleNotice(
        title: 'On hold',
        message: DomainError.safetyHoldMessage,
        icon: Icons.shield_outlined,
        color: Colors.deepOrange,
      );
}

/// A full-width action button with a busy state.
class LifecycleActionButton extends StatelessWidget {
  const LifecycleActionButton({
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.outlined = false,
    this.destructive = false,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final bool outlined;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final child = busy
        ? const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Text(label, textAlign: TextAlign.center);
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size.fromHeight(48)),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
    final outlinedStyle = destructive
        ? style.copyWith(
            foregroundColor: const WidgetStatePropertyAll(Colors.red),
          )
        : style;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: outlined
          ? OutlinedButton(
              onPressed: busy ? null : onPressed,
              style: outlinedStyle,
              child: child,
            )
          : FilledButton(
              onPressed: busy ? null : onPressed,
              style: style,
              child: child,
            ),
    );
  }
}

/// A yes/no confirmation; resolves to true only on [confirmText].
Future<bool> confirmLifecycleAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmText,
  String cancelText = 'Not yet',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(cancelText),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(confirmText),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// The proposed date/time of a reschedule request, for display.
String describeReschedule(RescheduleRequest request) {
  final date = request.proposedDate ?? '';
  final time = request.proposedTime ?? '';
  if (date.isEmpty) return time;
  if (time.isEmpty) return date;
  return '$date at $time';
}

/// Whether [lifecycle] asks for the safety panel.
bool showsSafetyPanel(AppointmentLifecycle? lifecycle) =>
    lifecycle?.canAny(AppointmentAction.safetyPanelActions) ?? false;
