import 'package:flutter/material.dart';
import 'package:snip_fair/features/account/face_verification/liveness_launcher.dart';
import 'package:snip_fair/features/account/face_verification/views/face_verification_screen.dart';

/// What the user was doing when the server answered
/// `FACE_VERIFICATION_REQUIRED`.
enum FaceRequiredAction {
  book,
  accept,
  acceptReschedule;

  /// The dialog's message.
  String get message => switch (this) {
        FaceRequiredAction.book =>
          'Please complete face verification before booking. Open the '
              'Snipfair mobile app, go to Account > Face verification, then '
              'come back to book.',
        FaceRequiredAction.accept =>
          'Please complete face verification before accepting bookings. Open '
              'the Snipfair mobile app, go to Account > Face verification, '
              'then come back to accept.',
        FaceRequiredAction.acceptReschedule =>
          'Please complete face verification before accepting a new time. '
              'Open the Snipfair mobile app, go to Account > Face '
              'verification, then come back to accept.',
      };
}

/// Starts the face check (replaced in tests).
typedef StartFaceVerification = Future<FaceVerificationFlowResult> Function(
  BuildContext context,
);

/// Shown when face verification cannot run in this build (the provider SDK
/// is not integrated yet). Not an "update the app" message: no version can
/// do it yet.
const faceVerificationUnavailableInBuildMessage =
    "Face verification is not available yet. We're preparing this feature "
    "and will notify you when it's ready.";

/// Shown after a successful check, back on the screen the user came from.
const faceVerifiedContinueMessage = 'Face verified. You can continue now.';

/// `FACE_VERIFICATION_REQUIRED` (booking, accepting a booking or a new time):
/// the message and one primary action, "Verify my face", which starts the face
/// check straight away (consent, then the Veris camera flow). Afterwards the
/// user is back on the same screen and can continue (book / accept again).
///
/// The result always comes from the backend. When this build cannot run the
/// provider's camera flow, tapping the button keeps the dialog open and says
/// so: nothing is faked and the dialog does not close silently.
Future<void> showFaceVerificationRequiredDialog(
  BuildContext context, {
  required FaceRequiredAction action,
  LivenessLauncher launcher = appLivenessLauncher,
  StartFaceVerification? startVerification,
}) async {
  final start = await showDialog<bool>(
    context: context,
    builder: (_) => _FaceVerificationRequiredDialog(
      action: action,
      launcher: launcher,
    ),
  );
  if (start != true || !context.mounted) return;

  final result = await (startVerification ??
      (c) => startFaceVerificationFlow(c, launcher: launcher))(context);
  if (!context.mounted) return;
  final message =
      result.verified ? faceVerifiedContinueMessage : result.message;
  if (message == null) return;
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

class _FaceVerificationRequiredDialog extends StatefulWidget {
  const _FaceVerificationRequiredDialog({
    required this.action,
    required this.launcher,
  });

  final FaceRequiredAction action;
  final LivenessLauncher launcher;

  @override
  State<_FaceVerificationRequiredDialog> createState() =>
      _FaceVerificationRequiredDialogState();
}

class _FaceVerificationRequiredDialogState
    extends State<_FaceVerificationRequiredDialog> {
  bool _unavailable = false;

  void _verify() {
    if (!widget.launcher.isSupported) {
      // Never fake a result or close silently: say why nothing happens.
      setState(() => _unavailable = true);
      return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const Key('face-verification-required-dialog'),
      title: const Text('Face verification required'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.action.message,
            key: const Key('face-verification-required-message'),
          ),
          if (_unavailable) ...[
            const SizedBox(height: 12),
            Text(
              faceVerificationUnavailableInBuildMessage,
              key: const Key('face-verification-unavailable-in-build'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          key: const Key('face-verification-required-dismiss'),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Not now'),
        ),
        FilledButton(
          key: const Key('face-verification-required-verify'),
          onPressed: _verify,
          child: const Text('Verify my face'),
        ),
      ],
    );
  }
}
