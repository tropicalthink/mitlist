import 'dart:math' show max;

import 'package:flutter/material.dart';

import '../../theme/animations.dart';
import '../ink.dart';
import '../pen.dart';
import 'ink_stroke.dart';

/// A few words that take a faint ink strike when [struck] (plan 072,
/// law 1): drawn left to right by the maker's [hand] in their [ink] at a
/// pencil's strength, after [delay] (the tick's pen lifting). The words
/// themselves only fade to their quieter colour. Words longer than a line
/// wrap, up to [maxLines], and each line is struck, one after the other.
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
    this.maxLines = 1,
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
  final int maxLines;

  /// How many lines a person's own words (an item, a chore, a note) may take
  /// in a row: a long name is read in the shop, not guessed from its first
  /// half. Large text gets more.
  static int linesFor(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(1) > 1.3 ? 4 : 2;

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
        maxLines: maxLines,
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
                final width = constraints.maxWidth;
                // One pen stroke a line. How many there could be depends on
                // the words alone, so a stroke is there to be drawn when the
                // words are struck; only struck words are measured: a line at
                // rest costs no second layout.
                final strokes = _mayWrap(context, width) ? maxLines : 1;
                final lines = struck
                    ? _lines(context, width)
                    : const <({double top, double height, double width})>[];
                InkStroke stroke(int i, Size size) => InkStroke(
                      kind: StrokeKind.strike,
                      drawn: struck && i < max(1, lines.length),
                      hand: hand,
                      ink: ink,
                      strength: InkColor.faint,
                      animate: animate,
                      speed: speed,
                      delay: delay + InkStroke.strokeTime(speed) * (0.6 * i),
                      size: size,
                    );
                if (strokes == 1) {
                  return Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: stroke(
                        0,
                        Size(lines.isEmpty ? 0 : lines.first.width,
                            constraints.maxHeight)),
                  );
                }
                return Stack(
                  children: [
                    for (var i = 0; i < strokes; i++)
                      PositionedDirectional(
                        start: 0,
                        top: i < lines.length ? lines[i].top : 0,
                        child: stroke(
                            i,
                            i < lines.length
                                ? Size(lines[i].width, lines[i].height)
                                : Size.zero),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  /// Whether the words could be wider than one line, by a generous guess at
  /// the width of a letter.
  bool _mayWrap(BuildContext context, double maxWidth) =>
      maxLines > 1 &&
      text.length *
              MediaQuery.textScalerOf(context).scale(style?.fontSize ?? 14) *
              0.75 >
          maxWidth;

  static final Map<(String, TextStyle?, double, double, int),
      List<({double top, double height, double width})>> _laidOut = {};

  /// The lines [text] takes in [maxWidth]: the strike covers the words, not
  /// the row. Kept per text and style.
  List<({double top, double height, double width})> _lines(
      BuildContext context, double maxWidth) {
    if (!maxWidth.isFinite) return const [];
    final scaler = MediaQuery.textScalerOf(context);
    final key = (text, style, maxWidth, scaler.scale(14) / 14, maxLines);
    final hit = _laidOut[key];
    if (hit != null) return hit;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: maxLines,
      ellipsis: '…',
      textDirection: Directionality.of(context),
      textScaler: scaler,
    )..layout(maxWidth: maxWidth);
    final lines = maxLines == 1
        ? [
            (
              top: 0.0,
              height: painter.height,
              width: painter.width.clamp(0.0, maxWidth)
            )
          ]
        : [
            for (final m in painter.computeLineMetrics())
              (
                top: m.baseline - m.ascent,
                height: m.height,
                width: m.width.clamp(0.0, maxWidth)
              ),
          ];
    painter.dispose();
    if (_laidOut.length > 512) _laidOut.clear();
    return _laidOut[key] = lines;
  }
}
