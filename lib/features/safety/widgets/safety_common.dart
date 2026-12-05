import 'package:flutter/material.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/presentation/theme/app_colors.dart';
import 'package:snip_fair/features/safety/cubit/blocked_users.dart';
import 'package:snip_fair/features/safety/data/safety_copy.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';
import 'package:snip_fair/features/safety/data/safety_repository.dart';
import 'package:snip_fair/features/safety/services/appointment_location_provider.dart';
import 'package:snip_fair/features/safety/services/appointment_location_sharing_service.dart';
import 'package:snip_fair/features/safety/services/safety_platform.dart';

/// Where safety widgets get their collaborators (registered in DI; tests
/// register fakes).
abstract final class SafetyDeps {
  static SafetyRepository get repository => getIt<SafetyRepository>();
  static SafetyLauncher get launcher => getIt<SafetyLauncher>();
  static SafetyShareSheet get shareSheet => getIt<SafetyShareSheet>();
  static AppointmentLocationProvider get locationProvider =>
      getIt<AppointmentLocationProvider>();
  static AppointmentLocationSharingService get locationSharing =>
      getIt<AppointmentLocationSharingService>();
  static BlockedUsersStore get blockedUsers => getIt<BlockedUsersStore>();
}

/// Minimum tap target for safety controls.
const kSafetyMinTapTarget = 48.0;

/// The on-screen rectangle of the widget at [context], used as the iPad
/// share-sheet popover anchor. Null when it has no laid-out box.
Rect? shareOriginOf(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

const kSafetyRed = Color(0xFFC62828);

void showSafetySnack(BuildContext context, String message) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
}

/// The one way the app dials an emergency number (the Safety sheet and the
/// "Report sent" dialog both use it through [EmergencyDialButtons]).
///
/// Opens the phone's dialer with the number filled in (`tel:` in an external
/// app): the call is never placed automatically — the user confirms it in
/// the dialer. Rapid repeat taps do not open the dialer twice. When the dialer
/// cannot be opened (e.g. a simulator or a tablet without telephony) a dialog
/// says so ON TOP of the sheet or dialog the button is in — a snack bar would
/// be hidden behind them, which looked like "nothing happens".
abstract final class EmergencyDialer {
  /// Repeat taps on the same number within this time are ignored.
  static const cooldown = Duration(milliseconds: 1500);

  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  static bool _launching = false;
  static final Map<String, DateTime> _lastLaunchAt = {};

  @visibleForTesting
  static void reset() {
    _launching = false;
    _lastLaunchAt.clear();
    clock = DateTime.now;
  }

  static Future<void> dial(BuildContext context, EmergencyNumber number) async {
    final now = clock();
    final last = _lastLaunchAt[number.number];
    // One launch at a time, and a double tap does not dial twice.
    if (_launching || (last != null && now.difference(last) < cooldown)) {
      return;
    }
    _launching = true;
    _lastLaunchAt[number.number] = now;
    bool opened;
    try {
      opened = await SafetyDeps.launcher.launch(telUri(number.number));
    } catch (error, stack) {
      // Reported (not swallowed); the user is told to dial manually below.
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'safety',
          context: ErrorDescription('while opening the phone dialer'),
        ),
      );
      opened = false;
    } finally {
      _launching = false;
    }
    if (!opened && context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          key: const ValueKey('safety-dial-failed'),
          title: const Text(SafetyCopy.dialerUnavailableTitle),
          content: Text(
            SafetyCopy.dialerUnavailable(number.number),
            style: const TextStyle(height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
  }
}

/// Opens the phone's dialer with [number] ([EmergencyDialer]).
Future<void> dialEmergencyNumber(
  BuildContext context,
  EmergencyNumber number,
) =>
    EmergencyDialer.dial(context, number);

/// One large, labelled call button per emergency number.
class EmergencyDialButtons extends StatelessWidget {
  const EmergencyDialButtons({required this.numbers, super.key});

  final List<EmergencyNumber> numbers;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final number in numbers)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Semantics(
              button: true,
              excludeSemantics: true,
              label: 'Call ${number.label}, ${number.number}',
              child: OutlinedButton.icon(
                key: ValueKey('safety-dial-${number.number}'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(kSafetyMinTapTarget + 4),
                  foregroundColor: kSafetyRed,
                  side: const BorderSide(color: kSafetyRed, width: 1.5),
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                ),
                onPressed: () => dialEmergencyNumber(context, number),
                icon: const Icon(Icons.call),
                label: Text(
                  'Call ${number.label} — ${number.number}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The honest confirmation after a help request: what happened (a report
/// was sent to Snipfair) and what to do in danger. Never implies dispatch
/// or live monitoring.
Future<void> showHelpConfirmation(
  BuildContext context, {
  required bool sent,
  required EmergencyInfo info,
  String? reference,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      key: const ValueKey('safety-help-confirmation'),
      title: Text(sent ? 'Report sent' : 'Not sent'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              sent
                  ? SafetyCopy.helpConfirmation(reference)
                  : SafetyCopy.helpFailed,
              key: const ValueKey('safety-help-confirmation-text'),
              style: const TextStyle(fontSize: 15, height: 1.4),
            ),
            const SizedBox(height: 16),
            EmergencyDialButtons(numbers: info.numbers),
          ],
        ),
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(kSafetyMinTapTarget, kSafetyMinTapTarget),
          ),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

/// A confirm dialog; true when confirmed.
Future<bool> confirmSafetyAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool destructive = false,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message, style: const TextStyle(height: 1.4)),
      actions: [
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(kSafetyMinTapTarget, kSafetyMinTapTarget),
          ),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(kSafetyMinTapTarget, kSafetyMinTapTarget),
            foregroundColor: destructive ? kSafetyRed : AppColors.primaryColor,
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// A short "N min ago" for an age in seconds.
String formatSafetyAge(int seconds) {
  if (seconds < 60) return 'less than a minute ago';
  final minutes = seconds ~/ 60;
  if (minutes < 60) return minutes == 1 ? '1 min ago' : '$minutes min ago';
  final hours = minutes ~/ 60;
  return hours == 1 ? '1 hour ago' : '$hours hours ago';
}
