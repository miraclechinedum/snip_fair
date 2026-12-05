import 'package:flutter/material.dart';

/// The "Face verified" mark: a live person completed a face check on this
/// account (liveness only — not an ID or identity check, so it is a
/// different mark from `VerifiedBadge`'s "ID verified").
///
/// Renders only when the backend says the account is face verified; never
/// derive it from an SDK callback or anything the app decided itself.
class FaceVerifiedBadge extends StatelessWidget {
  const FaceVerifiedBadge({required this.verified, super.key});

  final bool? verified;

  static const label = 'Face verified';

  @override
  Widget build(BuildContext context) {
    if (verified != true) return const SizedBox.shrink();
    final color = Colors.teal.shade700;
    return Semantics(
      label: label,
      child: Container(
        key: const Key('face-verified-badge'),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.face_retouching_natural, size: 16, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
