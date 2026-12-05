import 'package:flutter/material.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/presentation/theme/app_colors.dart';
import 'package:snip_fair/core/presentation/widgets/app_text.dart';

/// Shown instead of an "empty" message when a list failed to load, so a
/// network error is never mistaken for "you have none".
class ListLoadError extends StatelessWidget {
  const ListLoadError({
    required this.onRetry,
    this.error,
    this.title = "Couldn't load this list",
    this.scrollable = true,
    super.key,
  });

  final Object? error;
  final String title;
  final VoidCallback onRetry;

  /// True (default): the error scrolls by itself, so a RefreshIndicator
  /// directly above it still works. False: for a screen whose own scroll
  /// view (and RefreshIndicator) already wraps it — a nested scrollable
  /// would swallow the pull gesture.
  final bool scrollable;

  /// What the user is told: the server's own message, or [fallbackMessage].
  /// Never an exception's internals.
  static const fallbackMessage = 'Please check your connection and try again.';

  @override
  Widget build(BuildContext context) {
    if (!scrollable) {
      return Center(
          child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        child: _content(),
      ));
    }
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        // Scrollable so pull-to-refresh still works on the error state.
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: _content(),
        ),
      ),
    );
  }

  Widget _content() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off, size: 40, color: AppColors.grey3),
            const SizedBox(height: 12),
            AppText(
              text: title,
              fontSize: 16,
              fontWeight: FontWeight.w600,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            AppText(
              key: const Key('list_load_error_message'),
              text: DomainError.from(error, fallback: fallbackMessage).message,
              color: AppColors.grey3,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            TextButton(
              key: const Key('list_load_error_retry'),
              onPressed: onRetry,
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}

/// A slim notice above a list whose refresh failed while older rows are
/// still shown.
class ListRefreshFailedBanner extends StatelessWidget {
  const ListRefreshFailedBanner({required this.onRetry, super.key});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.orange.withValues(alpha: 0.12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Row(
          children: [
            const Expanded(
              child: AppText(
                text: "Couldn't refresh. Showing saved results.",
                fontSize: 13,
              ),
            ),
            TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}
