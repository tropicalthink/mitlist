import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A top bar title that never cuts a word: a name that does not fit on one
/// line first steps down to [minScale] of [style], then wraps between words
/// over at most [maxLines] lines; only a name longer than that ends in "…",
/// after a whole word. A single word wider than the bar (a long German
/// compound) steps down further, to [minWordScale], before it may break.
///
/// [onHeight] reports the height the title needs, so the bar can grow to it
/// (200 % text, a long household name in German).
class FittingTitle extends StatelessWidget {
  const FittingTitle(
    this.text, {
    super.key,
    required this.style,
    this.maxLines = 3,
    this.minScale = 0.8,
    this.minWordScale = 0.5,
    this.onHeight,
  });

  final String text;
  final TextStyle? style;
  final int maxLines;
  final double minScale;
  final double minWordScale;
  final ValueChanged<double>? onHeight;

  @override
  Widget build(BuildContext context) {
    final base = DefaultTextStyle.of(context).style.merge(style);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    return LayoutBuilder(builder: (context, constraints) {
      final fit = fitTitle(
        text,
        base,
        maxWidth: constraints.maxWidth,
        scaler: scaler,
        direction: direction,
        maxLines: maxLines,
        minScale: minScale,
        minWordScale: minWordScale,
      );
      if (onHeight != null) {
        WidgetsBinding.instance
            .addPostFrameCallback((_) => onHeight!(fit.height));
      }
      return Text(
        fit.text,
        style: fit.style,
        maxLines: fit.lines,
        softWrap: fit.lines > 1,
        overflow: TextOverflow.clip,
      );
    });
  }
}

/// What [FittingTitle] shows: [text] (the name, or its first words and "…"),
/// in [style], over [lines] lines, [height] tall.
typedef TitleFit = ({String text, TextStyle style, int lines, double height});

TitleFit fitTitle(
  String text,
  TextStyle base, {
  required double maxWidth,
  required TextScaler scaler,
  TextDirection direction = TextDirection.ltr,
  int maxLines = 3,
  double minScale = 0.8,
  double minWordScale = 0.5,
}) {
  final size = base.fontSize ?? 22;
  TextPainter paint(String t, double scale, {int? lines}) => TextPainter(
        text: TextSpan(text: t, style: base.copyWith(fontSize: size * scale)),
        textDirection: direction,
        textScaler: scaler,
        maxLines: lines,
      )..layout(maxWidth: maxWidth.isFinite ? maxWidth : double.infinity);
  TitleFit result(String t, double scale, TextPainter p) => (
        text: t,
        style: base.copyWith(fontSize: size * scale),
        lines: math.max(1, p.computeLineMetrics().length),
        height: p.height,
      );

  // One line, stepping down a little at a time.
  for (var scale = 1.0; scale >= minScale - 0.001; scale -= 0.05) {
    final p = paint(text, scale, lines: 1);
    if (!p.didExceedMaxLines) return result(text, scale, p);
  }

  // Wrapping between words: the longest word must fit a line by itself.
  final words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  var scale = minScale;
  while (scale > minWordScale + 0.001 &&
      words.any((w) => paint(w, scale, lines: 1).didExceedMaxLines)) {
    scale -= 0.05;
  }
  final wrapped = paint(text, scale);
  if (wrapped.computeLineMetrics().length <= maxLines) {
    return result(text, scale, wrapped);
  }

  // Still too long: the first words that fit, then "…".
  final list = words.toList();
  for (var n = list.length - 1; n >= 1; n--) {
    final cut = '${list.take(n).join(' ')}…';
    final p = paint(cut, scale);
    if (p.computeLineMetrics().length <= maxLines) return result(cut, scale, p);
  }
  final p = paint(text, scale, lines: maxLines);
  return result(text, scale, p);
}
