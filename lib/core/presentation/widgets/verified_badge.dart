import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';

/// The "identity verified" mark shown next to a name.
///
/// Renders only when the backend says `identity_verified == true`; `null`
/// or `false` (unknown, unverified, older backend) render nothing. Never
/// derive it from anything else (an account `status`, an uploaded document).
class VerifiedBadge extends StatelessWidget {
  const VerifiedBadge({
    required this.verified,
    this.size = 18,
    this.showLabel = false,
    super.key,
  });

  final bool? verified;
  final double size;

  /// Adds the words "ID verified" after the icon.
  final bool showLabel;

  static const semanticLabel = 'Identity verified';

  @override
  Widget build(BuildContext context) {
    if (verified != true) return const SizedBox.shrink();
    final color = Colors.green.shade600;
    final icon = Icon(
      Iconsax.verify5,
      color: color,
      size: size,
      semanticLabel: semanticLabel,
    );
    return Tooltip(
      message: semanticLabel,
      child: showLabel
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                icon,
                const SizedBox(width: 4),
                Text(
                  'ID verified',
                  style: TextStyle(
                    color: color,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            )
          : icon,
    );
  }
}
