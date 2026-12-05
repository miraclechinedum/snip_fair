import 'package:flutter/material.dart';

/// Shown at start-up when a stored session could not be loaded because of
/// the connection or the server (`AuthStatus.connectionError`). The user is
/// still signed in: Retry loads the session again. Never signs out.
class StartupConnectionErrorScreen extends StatelessWidget {
  const StartupConnectionErrorScreen({required this.onRetry, super.key});

  final VoidCallback onRetry;

  static const title = "Can't connect to Snipfair";
  static const message =
      "We couldn't load your account. Check your internet connection and "
      "try again. You're still signed in.";

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off, size: 48),
                const SizedBox(height: 16),
                const Text(
                  title,
                  key: Key('startup_connection_error_title'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                const Text(message, textAlign: TextAlign.center),
                const SizedBox(height: 24),
                FilledButton(
                  key: const Key('startup_connection_error_retry'),
                  onPressed: onRetry,
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
