import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:url_launcher/url_launcher.dart';

/// Reacts to the app-wide domain codes reported by [GlobalDomainErrors]:
/// - `ACCOUNT_SUSPENDED` → tells the user why and signs out;
/// - `APP_UPDATE_REQUIRED` → asks the user to update the app.
class GlobalDomainErrorListener extends StatefulWidget {
  const GlobalDomainErrorListener({
    required this.child,
    required this.onSignOut,
    required this.dialogContext,
    this.notifier,
    super.key,
  });

  final Widget child;

  /// Signs the user out (the real `AppCubit.onLogout`).
  final Future<void> Function() onSignOut;

  /// A context below the app's Navigator, for dialogs; null when none yet.
  final BuildContext? Function() dialogContext;

  /// Defaults to the registered [GlobalDomainErrors].
  final GlobalDomainErrors? notifier;

  @override
  State<GlobalDomainErrorListener> createState() =>
      _GlobalDomainErrorListenerState();
}

class _GlobalDomainErrorListenerState extends State<GlobalDomainErrorListener> {
  StreamSubscription<DomainError>? _sub;
  bool _updateDialogOpen = false;

  @override
  void initState() {
    super.initState();
    _sub = (widget.notifier ?? registeredGlobalDomainErrors)
        ?.stream
        .listen(_onError);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _onError(DomainError error) async {
    if (error.kind == DomainErrorKind.accountSuspended) {
      final context = widget.dialogContext();
      if (context != null && context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(error.message)),
        );
      } else {
        unawaited(Fluttertoast.showToast(msg: error.message));
      }
      await widget.onSignOut();
      (widget.notifier ?? registeredGlobalDomainErrors)?.reset();
      return;
    }
    if (error.kind == DomainErrorKind.appUpdateRequired) {
      final context = widget.dialogContext();
      if (context == null || !context.mounted || _updateDialogOpen) return;
      _updateDialogOpen = true;
      try {
        await showUpdateRequiredDialog(context, message: error.message);
      } finally {
        _updateDialogOpen = false;
      }
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The store page of this app.
String get appStoreUrl => !kIsWeb && Platform.isIOS
    ? 'https://apps.apple.com/app/snipfair/id6755818679'
    : 'https://play.google.com/store/apps/details?id=com.snipfair.app';

/// "Update required" prompt with a button to the store.
Future<void> showUpdateRequiredDialog(
  BuildContext context, {
  String message = DomainError.appUpdateRequiredMessage,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Update required'),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Not now'),
        ),
        TextButton(
          onPressed: () {
            Navigator.of(dialogContext).pop();
            unawaited(
              launchUrl(
                Uri.parse(appStoreUrl),
                mode: LaunchMode.externalApplication,
              ),
            );
          },
          child: const Text('Update'),
        ),
      ],
    ),
  );
}
