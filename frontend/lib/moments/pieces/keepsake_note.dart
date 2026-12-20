import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/colors.dart';
import '../../theme/spacing.dart';

/// A keepsake the house finds (plan 072, tier 4): a note in the house's
/// hand, pinned on the pinwall board only, removable like any note.
///
/// Phase 0 stub: the note's shape and words. The handwriting face, the
/// pinning and the weekly budget come with phase 3.
class KeepsakeNote extends StatelessWidget {
  const KeepsakeNote({super.key, required this.text, this.seed = 0});

  final String text;

  /// Turns the note a little, the same way every time for one keepsake.
  final int seed;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final paper =
        dark ? MitlistColors.noteYellowDark : MitlistColors.noteYellow;
    final ink = dark ? MitlistColors.surfaceSoft : MitlistColors.textPrimary;
    final turn = ((seed % 7) - 3) * math.pi / 180;
    return Transform.rotate(
      angle: turn,
      child: ColoredBox(
        color: paper,
        child: Padding(
          padding: const EdgeInsets.all(MitlistSpacing.md),
          child: Text(
            text,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(color: ink, fontStyle: FontStyle.italic),
          ),
        ),
      ),
    );
  }
}
