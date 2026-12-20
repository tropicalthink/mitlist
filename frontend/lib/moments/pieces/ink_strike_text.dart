import 'package:flutter/material.dart';

import '../../theme/animations.dart';
import '../ink.dart';
import '../pen.dart';
import 'ink_stroke.dart';

/// One line of words that takes a faint ink strike when [struck] (plan 072,
/// law 1): drawn left to right by the maker's [hand] in their [ink] at a
/// pencil's strength, after [delay] (the tick's pen lifting). The words
/// themselves only fade to their quieter colour.
class InkStrikeText extends StatelessWidget {
  const InkStrikeText({
    super.key,
    required this.text,
    required this.struck,
    required this.style,
    required this.hand,
    required this.ink,
    this.color,
    this.struckColor,
    this.animate = true,
    this.speed = 1,
    this.delay = Duration.zero,
  });

  final String text;
  final bool struck;
  final TextStyle? style;
  final InkHand hand;
  final Color ink;
  final Color? color;
  final Color? struckColor;
  final bool animate;
  final double speed;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = color ?? style?.color ?? scheme.onSurface;
    final done = struckColor ?? scheme.onSurfaceVariant;
    final motion = animate && MitlistAnimations.enabled(context);
    final words = TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: struck ? done : base),
      duration: motion ? MitlistAnimations.fast : Duration.zero,
      builder: (context, colour, _) => Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: (style ?? const TextStyle()).copyWith(
          color: colour,
          decoration: TextDecoration.none,
        ),
      ),
    );
    return Stack(
      children: [
        words,
        Positioned.fill(
          child: IgnorePointer(
            child: LayoutBuilder(
              builder: (context, constraints) {
                // Only struck words are measured: a line at rest costs no
                // second layout.
                final width = struck
                    ? _glyphWidth(context, text, style, constraints.maxWidth)
                    : 0.0;
                return Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: InkStroke(
                    kind: StrokeKind.strike,
                    drawn: struck,
                    hand: hand,
                    ink: ink,
                    strength: InkColor.faint,
                    animate: animate,
                    speed: speed,
                    delay: delay,
                    size: Size(width, constraints.maxHeight),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  static final Map<(String, TextStyle?, double, double), double> _widths = {};

  /// The laid-out width of [text] (ellipsised to [maxWidth]): the strike
  /// covers the words, not the row. Kept per text and style.
  static double _glyphWidth(
    BuildContext context,
    String text,
    TextStyle? style,
    double maxWidth,
  ) {
    if (!maxWidth.isFinite) return 0;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final key = (text, style, maxWidth, scale);
    final hit = _widths[key];
    if (hit != null) return hit;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 1,
      ellipsis: '…',
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: maxWidth);
    final width = painter.width.clamp(0.0, maxWidth);
    painter.dispose();
    if (_widths.length > 512) _widths.clear();
    return _widths[key] = width;
  }
}
