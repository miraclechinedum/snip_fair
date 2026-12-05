import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/domain/entities/identity_verification/identity_verification.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/presentation/widgets/verified_badge.dart';
import 'package:snip_fair/features/account/identity_verification/cubit/identity_verification_cubit.dart';
import 'package:snip_fair/features/account/identity_verification/views/identity_verification_webview.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens the provider's hosted verification page.
typedef OpenVerificationPage = Future<void> Function(
  BuildContext context,
  Uri url,
);

/// Opens the identity verification flow (status → consent → provider).
Future<void> openIdentityVerification(BuildContext context) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => BlocProvider(
        create: (_) => getIt<IdentityVerificationCubit>()..load(),
        child: const IdentityVerificationScreen(),
      ),
    ),
  );
}

/// Account → "Identity verification": the user's status and, when allowed,
/// "Verify my identity". Expects an [IdentityVerificationCubit] above it.
class IdentityVerificationScreen extends StatelessWidget {
  const IdentityVerificationScreen({this.openPage, super.key});

  /// Defaults to [openVerificationWebView]; replaced in tests.
  final OpenVerificationPage? openPage;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Identity verification')),
      body: SafeArea(
        child:
            BlocBuilder<IdentityVerificationCubit, IdentityVerificationState>(
          builder: (context, state) {
            final cubit = context.read<IdentityVerificationCubit>();
            final status = state.status.data;
            if (status == null && state.status.isLoading ||
                status == null && state.status.isIdle) {
              return const Center(child: CircularProgressIndicator());
            }
            if (status == null) {
              final error = state.status.error;
              return _Message(
                message: error is DomainError
                    ? error.message
                    : "We couldn't load your verification status.",
                actionLabel: 'Try again',
                onAction: cubit.load,
              );
            }
            return RefreshIndicator(
              onRefresh: cubit.load,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  _StatusCard(status: status),
                  const SizedBox(height: 20),
                  if (state.providerUnavailable || !status.providerAvailable)
                    const _Notice(
                      key: Key('identity-provider-unavailable'),
                      message: DomainError.identityProviderUnavailableMessage,
                    )
                  else if (status.canStart)
                    FilledButton(
                      key: const Key('identity-verify-button'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => BlocProvider.value(
                            value: cubit,
                            child: IdentityConsentScreen(openPage: openPage),
                          ),
                        ),
                      ),
                      child: const Text('Verify my identity'),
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

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.status});

  final IdentityVerificationStatus status;

  @override
  Widget build(BuildContext context) {
    final s = status.status;
    final reason = status.reason;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  s.title,
                  key: const Key('identity-status-title'),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              VerifiedBadge(verified: s == IdentityStatus.verified),
            ],
          ),
          const SizedBox(height: 8),
          Text(s.description),
          if (reason != null &&
              (s == IdentityStatus.failed ||
                  s == IdentityStatus.reverificationRequired ||
                  s == IdentityStatus.revoked)) ...[
            const SizedBox(height: 8),
            Text(reason, style: const TextStyle(color: Colors.black54)),
          ],
        ],
      ),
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

class _Message extends StatelessWidget {
  const _Message({
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final String message;
  final String actionLabel;
  final VoidCallback onAction;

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
            TextButton(onPressed: onAction, child: Text(actionLabel)),
          ],
        ),
      ),
    );
  }
}

/// What the user agrees to before a verification session starts. The
/// checkbox is required; `consent_version` comes from the status response.
class IdentityConsentScreen extends StatefulWidget {
  const IdentityConsentScreen({this.openPage, super.key});

  final OpenVerificationPage? openPage;

  static const privacyPolicyUrl = 'https://snipfair.com/privacy-policy';

  static const unsupportedFlowMessage =
      "This verification method isn't supported in this version of the app. "
      'Please update Snipfair and try again.';

  @override
  State<IdentityConsentScreen> createState() => _IdentityConsentScreenState();
}

class _IdentityConsentScreenState extends State<IdentityConsentScreen> {
  bool _agreed = false;
  String? _notice;

  Future<void> _continue() async {
    final cubit = context.read<IdentityVerificationCubit>();
    setState(() => _notice = null);
    final session = await cubit.startSession(consented: _agreed);
    if (!mounted) return;
    if (session == null) {
      // Already verified / in progress: the status screen shows it.
      if (cubit.state.startError == null) Navigator.of(context).pop();
      return;
    }
    final url = session.redirectUri;
    if (url != null) {
      final open = widget.openPage ?? openVerificationWebView;
      await open(context, url);
      if (!mounted) return;
      await cubit.load(silent: true);
      if (mounted) Navigator.of(context).pop();
      return;
    }
    // SDK-only providers need a native SDK this version does not ship.
    setState(() => _notice = IdentityConsentScreen.unsupportedFlowMessage);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Before you start')),
      body: SafeArea(
        child:
            BlocBuilder<IdentityVerificationCubit, IdentityVerificationState>(
          builder: (context, state) {
            final version = state.status.data?.consentVersion;
            final error = state.startError;
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const Text(
                  'Verify your identity',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Why: verified members help keep in-person appointments '
                  'safe. Once verified, a badge is shown next to your name.',
                ),
                const SizedBox(height: 8),
                const Text(
                  'How: a specialist identity provider checks a photo of '
                  'your ID document and a selfie, and tells Snipfair the '
                  'result.',
                ),
                const SizedBox(height: 8),
                const Text(
                  'What we keep: Snipfair stores the result of the check '
                  '(verified or not, and when). We do not store your ID '
                  'images, selfie or biometric data.',
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () => launchUrl(
                      Uri.parse(IdentityConsentScreen.privacyPolicyUrl),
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
                const SizedBox(height: 12),
                CheckboxListTile(
                  key: const Key('identity-consent-checkbox'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _agreed,
                  onChanged: state.starting
                      ? null
                      : (v) => setState(() => _agreed = v ?? false),
                  title: const Text(
                    'I agree that my ID document and selfie are checked by '
                    'the identity provider for Snipfair, as described above.',
                  ),
                ),
                if (_notice != null || error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _notice ?? error!.message,
                    key: const Key('identity-start-message'),
                    style: TextStyle(
                      color: error?.kind ==
                                  DomainErrorKind.identityProviderUnavailable ||
                              _notice != null
                          ? Colors.black87
                          : Colors.red,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  key: const Key('identity-consent-continue'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: _agreed && !state.starting && version != null
                      ? _continue
                      : null,
                  child: state.starting
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Continue'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
