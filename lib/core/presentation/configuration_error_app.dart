import 'package:flutter/material.dart';

/// Shown instead of the app when it cannot start safely: no or wrong API
/// address or a mismatched build (no retry), or a start-up step that failed
/// (with [onRetry]). Makes no network requests itself.
class ConfigurationErrorApp extends StatelessWidget {
  const ConfigurationErrorApp({
    required this.message,
    this.title = 'App configuration error',
    this.onRetry,
    super.key,
  });

  final String message;
  final String title;

  /// Shows a Retry button when set.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.settings_suggest_outlined, size: 48),
                  const SizedBox(height: 16),
                  Text(
                    title,
                    key: const Key('configuration_error_title'),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    message,
                    key: const Key('configuration_error_message'),
                    textAlign: TextAlign.center,
                  ),
                  if (onRetry != null) ...[
                    const SizedBox(height: 24),
                    FilledButton(
                      key: const Key('configuration_error_retry'),
                      onPressed: onRetry,
                      child: const Text('Retry'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
