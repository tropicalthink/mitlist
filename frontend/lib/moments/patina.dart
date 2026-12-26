import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'ink.dart';
import 'pen.dart';
import '../widgets/whole_words.dart';

/// Things that are loved show it (plan 072, law 6): a recipe cooked often
/// wears a little use, like a card from a recipe box: its title underlined
/// in pencil. Static, drawn once with its row: nothing moves and nothing
/// runs at rest. Recipes only (Restraint: no creases on lists).

/// How worn a recipe looks after [cooks] cooks: 0 new, 1 used (3 and up),
/// 2 well used (10 and up). Nothing new looks worn.
int patinaLevel(int cooks) => cooks >= 10
    ? 2
    : cooks >= 3
        ? 1
        : 0;

/// A stable number for [id], the same on every platform (String.hashCode
/// is not), so a recipe's marks sit in the same place everywhere.
int patinaSeed(String id) =>
    id.codeUnits.fold(17, (a, b) => (a * 31 + b) & 0x7fffffff);

/// The fewest cooks the house favourite has.
const houseFavouriteCooks = 5;

/// The house favourite among [cooks] (recipe id to its household count):
/// the one cooked most, at least [houseFavouriteCooks] times. A tie says
/// nothing (law 3: when unsure, nothing).
String? houseFavourite(Map<String, int> cooks) {
  String? best;
  var most = 0;
  var tied = false;
  for (final e in cooks.entries) {
    if (e.value > most) {
      best = e.key;
      most = e.value;
      tied = false;
    } else if (e.value == most) {
      tied = true;
    }
  }
  if (best == null || tied || most < houseFavouriteCooks) return null;
  return best;
}

/// A recipe's title with its wear (plan 072, law 6): a recipe cooked
/// often is underlined in pencil, as someone marks the card they keep
/// coming back to; one cooked very often, or the house favourite, twice.
/// The line sits under the title's last line, in the house's hand, so it
/// never leaves the row. Static: painted once with its row, nothing runs.
class PatinaTitle extends StatelessWidget {
  const PatinaTitle(
    this.text, {
    super.key,
    required this.level,
    required this.seed,
    this.style,
    this.maxLines = 2,
  });

  final String text;

  /// [patinaLevel]: 0 shows the plain title.
  final int level;

  /// [patinaSeed] of the recipe: which hand drew its line.
  final int seed;
  final TextStyle? style;
  final int maxLines;

  @override
  Widget build(BuildContext context) => WholeWords.mayShrink(context, text)
      ? LayoutBuilder(
          builder: (context, constraints) => _drawn(
              context,
              WholeWords.styleFor(context, text, style,
                  maxWidth: constraints.maxWidth)))
      : _drawn(context, style);

  Widget _drawn(BuildContext context, TextStyle? style) {
    final title = Text(
      text,
      style: style,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
    if (level <= 0) return title;
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return CustomPaint(
      foregroundPainter: RecipePatinaPainter(
        level: level,
        seed: seed,
        text: text,
        style: DefaultTextStyle.of(context).style.merge(style),
        maxLines: maxLines,
        textScaler: MediaQuery.textScalerOf(context),
        textDirection: Directionality.of(context),
        // Pencil: the control grey, faint.
        graphite: theme.colorScheme.outline
            .withValues(alpha: dark ? 0.7 : InkColor.faint),
      ),
      child: title,
    );
  }
}

/// One of four hands for the pencil, by [seed]: few enough that their
/// lines stay in [PenStroke]'s cache however long the collection.
InkHand _pencilHand(int seed) => InkHand.of('patina-${seed % 4}');

/// Paints the pencil line (two at [level] 2) under the last line of
/// [text] as [Text] lays it out at this size.
class RecipePatinaPainter extends CustomPainter {
  const RecipePatinaPainter({
    required this.level,
    required this.seed,
    required this.text,
    required this.style,
    required this.maxLines,
    required this.textScaler,
    required this.textDirection,
    required this.graphite,
  });

  final int level;
  final int seed;
  final String text;
  final TextStyle style;
  final int maxLines;
  final TextScaler textScaler;
  final TextDirection textDirection;
  final Color graphite;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || level <= 0) return;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: maxLines,
      ellipsis: '…',
      textDirection: textDirection,
      textScaler: textScaler,
    )..layout(maxWidth: size.width);
    final lines = painter.computeLineMetrics();
    painter.dispose();
    if (lines.isEmpty) return;
    final last = lines.last;
    final width = math.min(last.width, size.width);
    if (width < 12) return;
    final paint = Paint()
      ..color = graphite
      ..isAntiAlias = true;
    // The pencil lands just under the letters, crossing their tails.
    final y = last.baseline + last.descent * 0.6;
    _line(canvas, _pencilHand(seed), last.left, y, width, paint);
    if (level >= 2) {
      // The second time round is shorter, and a little lighter.
      final again = width * 0.82;
      _line(
        canvas,
        _pencilHand(seed + 1),
        textDirection == TextDirection.rtl
            ? last.left + width - again - width * 0.04
            : last.left + width * 0.04,
        y + 3,
        again,
        paint..color = graphite.withValues(alpha: graphite.a * 0.8),
      );
    }
  }

  static void _line(Canvas canvas, InkHand hand, double x, double y,
      double width, Paint paint) {
    // A strike's stroke is drawn along the middle of a 10-high box.
    final stroke = PenStroke.of(hand, StrokeKind.strike, Size(width, 10)).whole;
    canvas
      ..save()
      ..translate(x, y - 5)
      ..drawPath(stroke, paint)
      ..restore();
  }

  @override
  bool shouldRepaint(RecipePatinaPainter old) =>
      old.level != level ||
      old.seed != seed ||
      old.text != text ||
      old.style != style ||
      old.maxLines != maxLines ||
      old.textScaler != textScaler ||
      old.textDirection != textDirection ||
      old.graphite != graphite;
}
