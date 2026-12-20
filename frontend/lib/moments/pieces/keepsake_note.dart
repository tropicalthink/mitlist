import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/colors.dart';
import '../../theme/spacing.dart';
import '../../widgets/app_icon.dart';

/// A keepsake the house finds (plan 072, tier 4): a note in the house's
/// hand, pinned on the pinwall board only, taken down like any note.
///
/// [title] names what it is about (the household, a recipe) and [text] says
/// what it marks ("One month here."). Static: nothing on it moves; the board
/// pins it in once, the first time it is seen.
class KeepsakeNote extends StatelessWidget {
  const KeepsakeNote({
    super.key,
    required this.text,
    this.title,
    this.seed = 0,
    this.width,
    this.onRemove,
    this.removeLabel,
  });

  final String text;
  final String? title;

  /// Turns the note a little, the same way every time for one keepsake.
  final int seed;
  final double? width;

  /// Takes the note down; with [removeLabel] as its tooltip.
  final VoidCallback? onRemove;
  final String? removeLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final paper =
        dark ? MitlistColors.noteYellowDark : MitlistColors.noteYellow;
    final ink = dark ? MitlistColors.surfaceSoft : MitlistColors.textPrimary;
    final turn = ((seed % 7) - 3) * math.pi / 180;
    final remove = onRemove;
    return Semantics(
      container: true,
      label: [if (title != null) title!, text].join(', '),
      child: Transform.rotate(
        angle: turn,
        child: SizedBox(
          width: width,
          child: ColoredBox(
            color: paper,
            child: Stack(
              children: [
                Padding(
                  padding: EdgeInsetsDirectional.fromSTEB(
                    MitlistSpacing.md,
                    MitlistSpacing.md,
                    remove == null ? MitlistSpacing.md : MitlistSpacing.space11,
                    MitlistSpacing.md,
                  ),
                  child: ExcludeSemantics(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (title case final title?)
                          Padding(
                            padding: const EdgeInsets.only(
                                bottom: MitlistSpacing.xs),
                            child: Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                  color: ink.withValues(alpha: 0.75)),
                            ),
                          ),
                        Text(
                          text,
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                              color: ink, fontStyle: FontStyle.italic),
                        ),
                      ],
                    ),
                  ),
                ),
                if (remove != null)
                  PositionedDirectional(
                    top: 0,
                    end: 0,
                    child: IconButton(
                      tooltip: removeLabel,
                      constraints: const BoxConstraints(
                        minWidth: MitlistSpacing.space11,
                        minHeight: MitlistSpacing.space11,
                      ),
                      onPressed: remove,
                      icon: AppIcon(
                        name: 'xMark',
                        size: 18,
                        color: ink.withValues(alpha: 0.7),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
