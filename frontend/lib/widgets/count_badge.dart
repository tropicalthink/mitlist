import 'package:flutter/material.dart';

import '../theme/animations.dart';
import '../theme/colors.dart';
import '../theme/spacing.dart';
import '../theme/theme.dart';
import '../theme/typography.dart';
import 'odometer.dart';

/// How many of something wait, over an icon: the bell and the tabs share it.
/// The digits roll, so a count going 2 → 3 reads as the same badge changing.
class CountBadge extends StatelessWidget {
  const CountBadge({super.key, required this.count, this.still = false});

  final int count;

  /// True jumps to the number.
  final bool still;

  /// Puts [count] on the shoulder of [icon]: it grows away from the icon, so
  /// "99+" covers no more of it than "1" does. No badge for zero.
  static Widget over(Widget icon, int count, {bool still = false}) {
    if (count <= 0) return icon;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        icon,
        Positioned(
          top: -MitlistSpacing.space2,
          left: MitlistSpacing.space3,
          child: CountBadge(count: count, still: still),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // Fully specified on purpose. MitlistOdometer measures a digit with the
    // style it is handed but renders through Text, which merges the ambient
    // DefaultTextStyle: any field left open (family, letter spacing) makes
    // the measured wheel wider than the glyph and the digits drift apart.
    // Tabular figures settle it for good: every figure has the same advance.
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6);
    final style = TextStyle(
      fontFamily: MitlistTypography.bodyFamily,
      fontFeatures: const [FontFeature.tabularFigures()],
      fontSize: scaler.scale(10),
      height: 1.2,
      letterSpacing: 0,
      fontWeight: FontWeight.w700,
      color: MitlistColors.textOnError,
    );
    final still = this.still || MediaQuery.of(context).disableAnimations;

    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 16),
      child: DecoratedBox(
        decoration: BoxDecoration(
          // error600, not error500: white on error500 is 3.77:1, below AA.
          color: MitlistColors.error600,
          borderRadius: BorderRadius.circular(MitlistTheme.radiusFull),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: MitlistSpacing.space1,
            vertical: 1,
          ),
          // The size above is already scaled, so the subtree must not scale it
          // a second time: that would render glyphs larger than the wheels
          // the odometer measured and clip them.
          child: MediaQuery.withNoTextScaling(
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: count > 99
                  ? Text('99+', maxLines: 1, style: style)
                  : MitlistOdometer(
                      value: count,
                      textStyle: style,
                      duration:
                          still ? Duration.zero : MitlistAnimations.medium,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
