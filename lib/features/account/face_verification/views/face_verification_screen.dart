import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/domain/entities/face_verification/face_verification.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/presentation/widgets/face_verified_badge.dart';
import 'package:snip_fair/features/account/face_verification/cubit/face_verification_cubit.dart';
import 'package:snip_fair/features/account/face_verification/liveness_launcher.dart';
import 'package:url_launcher/url_launcher.dart';

/// Account → "Face verification", shown ONLY when this build can run the
/// provider's camera flow ([LivenessLauncher.isSupported]). Until the real SDK
/// is integrated it renders nothing, so no user meets a flow that cannot work.
class FaceVerificationAccountTile extends StatelessWidget {
  const FaceVerificationAccountTile({
    required this.title,
    this.launcher = appLivenessLauncher,
    super.key,
  });

  final Widget title;
  final LivenessLauncher launcher;

  @override
  Widget build(BuildContext context) {
    if (!launcher.isSupported) return const SizedBox.shrink();
    return ListTile(
      key: const Key('account-face-verification'),
      leading: const Icon(Icons.face_retouching_natural),
      title: title,
      onTap: () => openFaceVerification(context, launcher: launcher),
    );
  }
}

/// The outcome of [startFaceVerificationFlow].
class FaceVerificationFlowResult {
  const FaceVerificationFlowResult({required this.verified, this.message});

  /// The BACKEND says the account is face verified (never the SDK's word).
  final bool verified;

  /// What to tell the user when not verified (cancelled, failed, ...).
  final String? message;
}

/// Starts the face check straight away, without going through Account:
/// explanation and consent (always required before the camera opens), then
/// the provider's camera flow, then the backend's verdict. Returns when the
/// user is back on [context]'s screen.
Future<FaceVerificationFlowResult> startFaceVerificationFlow(
  BuildContext context, {
  LivenessLauncher launcher = appLivenessLauncher,
  ProfileRepository? repository,
}) async {
  final cubit = FaceVerificationCubit(
    repository ?? getIt<ProfileRepository>(),
    launcher: launcher,
  );
  unawaited(cubit.load());
  try {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BlocProvider.value(
          value: cubit,
          child: const FaceConsentScreen(),
        ),
      ),
    );
    return FaceVerificationFlowResult(
      verified: cubit.state.verified,
      message: cubit.state.verified ? null : cubit.state.message?.text,
    );
  } finally {
    await cubit.close();
  }
}

/// Opens Account → "Face verification" (status → explanation and consent →
/// provider camera flow → result from the backend).
Future<void> openFaceVerification(
  BuildContext context, {
  LivenessLauncher launcher = appLivenessLauncher,
}) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => BlocProvider(
        create: (_) => FaceVerificationCubit(
          getIt<ProfileRepository>(),
          launcher: launcher,
        )..load(),
        child: const FaceVerificationScreen(),
      ),
    ),
  );
}

/// The user's face verification status and, when allowed, "Verify my face".
/// Optional: nothing in the app requires it. Expects a
/// [FaceVerificationCubit] above it.
class FaceVerificationScreen extends StatelessWidget {
  const FaceVerificationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Face verification')),
      body: SafeArea(
        child: BlocBuilder<FaceVerificationCubit, FaceVerificationState>(
          builder: (context, state) {
            final cubit = context.read<FaceVerificationCubit>();
            final status = state.status.data;
            if (status == null &&
                (state.status.isLoading || state.status.isIdle)) {
              return const Center(child: CircularProgressIndicator());
            }
            if (status == null) {
              final error = state.status.error;
              return _Retry(
                message: error is DomainError
                    ? error.message
                    : "We couldn't load your face verification status.",
                onRetry: cubit.load,
              );
            }
            return RefreshIndicator(
              onRefresh: cubit.load,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  _StatusCard(status: status),
                  if (state.message != null && !state.busy) ...[
                    const SizedBox(height: 16),
                    _OutcomeMessage(message: state.message!),
                    _OutcomeActions(state: state),
                    if (state.message!.kind.showTips) ...[
                      const SizedBox(height: 12),
                      const FaceCaptureTips(),
                    ],
                  ],
                  const SizedBox(height: 20),
                  if (state.busy)
                    state.progressText == null
                        ? const Center(
                            key: Key('face-flow-busy'),
                            child: CircularProgressIndicator(),
                          )
                        : FaceFlowProgress(
                            key: const Key('face-flow-busy'),
                            phase: state.phase,
                            text: state.progressText!,
                          )
                  else if (!status.providerAvailable && !status.verified)
                    const _Notice(
                      key: Key('face-provider-unavailable'),
                      message: DomainError.faceVerificationUnavailableMessage,
                    )
                  else if (!cubit.launcherSupported && !status.verified)
                    // Never offer a consent flow this build cannot complete.
                    const _Notice(
                      key: Key('face-sdk-unavailable'),
                      message: FaceVerificationCubit.notSupportedMessage,
                    )
                  else if (status.canStart)
                    FilledButton(
                      key: const Key('face-verify-button'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => BlocProvider.value(
                            value: cubit,
                            child: const FaceConsentScreen(),
                          ),
                        ),
                      ),
                      child: Text(
                        status.status == FaceStatus.failed
                            ? 'Try again'
                            : 'Verify my face',
                      ),
                    ),
                  if (status.canWithdraw || status.verified) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      key: const Key('face-withdraw-button'),
                      onPressed: state.busy ? null : () => _withdraw(context),
                      child: const Text('Remove face verification'),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _withdraw(BuildContext context) async {
    final cubit = context.read<FaceVerificationCubit>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove face verification?'),
        content: const Text(
          'Your account will no longer show "Face verified", and Snipfair '
          'removes its references to your face checks from your account. '
          'Our verification provider, Veris, keeps no selfie or face record '
          'of your checks. You can verify again later.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep it'),
          ),
          TextButton(
            key: const Key('face-withdraw-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed ?? false) await cubit.withdraw();
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.status});

  final FaceVerificationStatus status;

  @override
  Widget build(BuildContext context) {
    final s = status.status;
    final reason =
        s == FaceStatus.failed ? faceReasonText(status.reason) : null;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            s.title,
            key: const Key('face-status-title'),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          if (status.verified) ...[
            const SizedBox(height: 8),
            const FaceVerifiedBadge(verified: true),
          ],
          const SizedBox(height: 8),
          Text(s.description),
          if (!status.verified) ...[
            const SizedBox(height: 8),
            Text(
              status.required
                  ? 'Required before you book or accept appointments.'
                  : 'Soon required before you book or accept appointments.',
              key: const Key('face-required-note'),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
          if (reason != null) ...[
            const SizedBox(height: 8),
            Text(reason, style: const TextStyle(color: Colors.black54)),
          ],
        ],
      ),
    );
  }
}

class _OutcomeMessage extends StatelessWidget {
  const _OutcomeMessage({required this.message});

  final FaceFlowMessage message;

  @override
  Widget build(BuildContext context) {
    final good = message.kind == FaceFlowMessageKind.verified;
    final neutral = message.kind == FaceFlowMessageKind.canceled ||
        message.kind == FaceFlowMessageKind.unsupported;
    final color = good
        ? Colors.green
        : neutral
            ? Colors.blueGrey
            : Colors.orange;
    final icon = good
        ? Icons.verified_outlined
        : switch (message.kind) {
            FaceFlowMessageKind.positioning => Icons.center_focus_weak,
            FaceFlowMessageKind.cameraPermission ||
            FaceFlowMessageKind.cameraUnavailable =>
              Icons.no_photography_outlined,
            FaceFlowMessageKind.timeout => Icons.timer_off_outlined,
            _ => neutral ? Icons.info_outline : Icons.error_outline,
          };
    return Semantics(
      liveRegion: true,
      child: Container(
        key: const Key('face-flow-message'),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color.shade800),
            const SizedBox(width: 10),
            Expanded(child: Text(message.text)),
          ],
        ),
      ),
    );
  }
}

/// General advice for the provider's camera screen, shown before the camera
/// opens and after an attempt that could not see the face well. These are
/// tips, not detector readings: the live instructions come from the camera
/// screen itself.
class FaceCaptureTips extends StatelessWidget {
  const FaceCaptureTips({super.key});

  static const tips = <(IconData, String)>[
    (Icons.stay_current_portrait, 'Hold your phone upright, at eye level.'),
    (
      Icons.face_outlined,
      'Position your face inside the oval, about an arm’s length away.',
    ),
    (
      Icons.visibility_outlined,
      'Keep your head straight and look directly at the camera.',
    ),
    (Icons.person_outline, 'Only one person should be visible.'),
    (
      Icons.wb_sunny_outlined,
      'Use a bright area, with no strong light behind you.',
    ),
    (Icons.masks_outlined, 'Remove sunglasses, masks or hats.'),
    (
      Icons.pan_tool_outlined,
      'Follow the instructions on the camera screen and hold still when '
          'asked.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('face-capture-tips'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'For a quick check',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          for (final (icon, text) in tips)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 20, color: Colors.black54),
                  const SizedBox(width: 10),
                  Expanded(child: Text(text)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Where a running check is: prepare → capture → verify, with what is
/// happening in words. Announced to screen readers as it changes.
class FaceFlowProgress extends StatelessWidget {
  const FaceFlowProgress({required this.phase, required this.text, super.key});

  final FaceFlowPhase phase;
  final String text;

  static const steps = ['Prepare', 'Capture', 'Verify'];

  int get _current => switch (phase) {
        FaceFlowPhase.idle || FaceFlowPhase.starting => 0,
        FaceFlowPhase.capturing => 1,
        FaceFlowPhase.checking => 2,
      };

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Semantics(
      liveRegion: true,
      label: 'Step ${_current + 1} of ${steps.length}: ${steps[_current]}. '
          '$text',
      child: ExcludeSemantics(
        child: Column(
          children: [
            Row(
              children: [
                for (var i = 0; i < steps.length; i++) ...[
                  Expanded(
                    child: Column(
                      children: [
                        Container(
                          height: 4,
                          decoration: BoxDecoration(
                            color:
                                i <= _current ? primary : Colors.grey.shade300,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          steps[i],
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: i == _current
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: i <= _current ? null : Colors.black45,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (i < steps.length - 1) const SizedBox(width: 8),
                ],
              ],
            ),
            const SizedBox(height: 16),
            const SizedBox.square(
              dimension: 28,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
            const SizedBox(height: 12),
            Text(
              text,
              key: const Key('face-flow-progress-text'),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

/// After an unsuccessful attempt: "Open Settings" when the camera is
/// blocked, and "Copy diagnostic details" (no photos or face data) for
/// support. Nothing is sent anywhere unless the user pastes it.
class _OutcomeActions extends StatelessWidget {
  const _OutcomeActions({required this.state});

  final FaceVerificationState state;

  @override
  Widget build(BuildContext context) {
    final kind = state.message?.kind;
    final diagnostics = state.diagnostics;
    final settings = kind == FaceFlowMessageKind.cameraPermission;
    final copy = diagnostics != null && kind != FaceFlowMessageKind.verified;
    if (!settings && !copy) return const SizedBox.shrink();
    return Wrap(
      spacing: 8,
      children: [
        if (settings)
          TextButton.icon(
            key: const Key('face-open-settings'),
            icon: const Icon(Icons.settings_outlined),
            label: const Text('Open Settings'),
            onPressed: () =>
                context.read<FaceVerificationCubit>().openSettings(),
          ),
        if (copy)
          TextButton.icon(
            key: const Key('face-copy-diagnostics'),
            icon: const Icon(Icons.copy_outlined),
            label: const Text('Copy diagnostic details'),
            onPressed: () async {
              await Clipboard.setData(
                ClipboardData(text: diagnostics.toSupportText()),
              );
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Diagnostic details copied. They contain no photos or '
                    'face data.',
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.blueGrey.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline),
          const SizedBox(width: 10),
          Expanded(child: Text(message)),
        ],
      ),
    );
  }
}

class _Retry extends StatelessWidget {
  const _Retry({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            TextButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      ),
    );
  }
}

/// Shown BEFORE any camera permission prompt: what the face check is and is
/// not, what happens to the data, and an explicit consent checkbox.
class FaceConsentScreen extends StatefulWidget {
  const FaceConsentScreen({super.key});

  static const privacyPolicyUrl = 'https://snipfair.com/privacy-policy';

  @override
  State<FaceConsentScreen> createState() => _FaceConsentScreenState();
}

class _FaceConsentScreenState extends State<FaceConsentScreen> {
  bool _agreed = false;

  Future<void> _continue() async {
    final cubit = context.read<FaceVerificationCubit>();
    await cubit.verify(consented: _agreed);
    if (!mounted) return;
    // After an attempt the same person can simply repeat (e.g. the camera
    // couldn't see the face), stay here with what to change and "Try
    // again". Verified, cancelled or not possible: back to where they were.
    final kind = cubit.state.message?.kind;
    if (cubit.state.verified || kind == null || !kind.staysOnConsent) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Before you start')),
      body: SafeArea(
        child: BlocBuilder<FaceVerificationCubit, FaceVerificationState>(
          builder: (context, state) {
            final version = state.status.data?.consentVersion;
            final available = state.status.data?.providerAvailable ?? false;
            final loadError = state.status.error;
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const Text(
                  'Verify my face',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 12),
                const Text(
                  'What it is: a short selfie check with your front camera. '
                  'It confirms that a real, live person is present. If it '
                  'passes, your account shows "Face verified".',
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () => launchUrl(
                      Uri.parse(FaceConsentScreen.privacyPolicyUrl),
                      mode: LaunchMode.externalApplication,
                    ),
                    child: const Text('Read our privacy policy'),
                  ),
                ),
                if (version != null)
                  Text(
                    'Consent version $version',
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                if (state.status.data != null && !available) ...[
                  const SizedBox(height: 12),
                  const _Notice(
                    key: Key('face-consent-unavailable'),
                    message: DomainError.faceVerificationUnavailableMessage,
                  ),
                ] else if (state.status.data == null &&
                    loadError is DomainError) ...[
                  const SizedBox(height: 12),
                  _Notice(message: loadError.message),
                ],
                const SizedBox(height: 12),
                if (state.message != null &&
                    !state.busy &&
                    state.message!.kind.staysOnConsent) ...[
                  _OutcomeMessage(message: state.message!),
                  _OutcomeActions(state: state),
                  const SizedBox(height: 12),
                ],
                const FaceCaptureTips(),
                const SizedBox(height: 12),
                CheckboxListTile(
                  key: const Key('face-consent-checkbox'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _agreed,
                  onChanged: state.busy
                      ? null
                      : (v) => setState(() => _agreed = v ?? false),
                  title: const Text(
                    'I agree to a live selfie check by the verification '
                    'provider for Snipfair, as described above.',
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  key: const Key('face-consent-continue'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed:
                      _agreed && !state.busy && version != null && available
                          ? _continue
                          : null,
                  child: state.busy
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          state.message?.kind.staysOnConsent ?? false
                              ? 'Try again'
                              : 'Continue',
                        ),
                ),
                if (state.busy && state.progressText != null) ...[
                  const SizedBox(height: 20),
                  FaceFlowProgress(
                    key: const Key('face-consent-progress'),
                    phase: state.phase,
                    text: state.progressText!,
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
