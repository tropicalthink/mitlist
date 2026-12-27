import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../widgets/whole_words.dart';
import '../line_ink.dart';
import '../pen.dart';
import 'ink_marker.dart';
import 'ink_stroke.dart';
import 're_ink.dart';

/// Where words stand once laid out: what the marker, the pen and the
/// sentence around them go by.
@immutable
class MarkedLines {
  const MarkedLines._(this.size, this.lines, this.fontSize);

  /// The words' own box, as wide as the longest line.
  final Size size;

  /// Each line's box.
  final List<Rect> lines;
  final double fontSize;

  /// How far the marker reaches past the words at either side.
  static double reach(double fontSize) => fontSize / 3;

  /// The words and the marker around them, which overhangs its room by a
  /// hair at either side, as one written over by hand does.
  static double pad(double fontSize) => fontSize * 0.21;

  /// Where the last line ends, inside [box].
  double get lastEnd => lines.last.right + 2 * pad(fontSize);

  /// The room they take, marker included.
  Size get box => Size(size.width + 2 * pad(fontSize), size.height);

  /// Each line's marker, inside [box]. With [closed] it stops right behind
  /// the last word, where a comma or a full stop follows.
  List<Rect> strokes({bool closed = false}) {
    final out = reach(fontSize) - pad(fontSize);
    return [
      for (final (i, line) in lines.indexed)
        Rect.fromLTRB(
          line.left - out,
          line.center.dy - fontSize * 0.63,
          closed && i == lines.length - 1
              ? line.right + pad(fontSize) + fontSize * 0.2
              : line.right + 2 * pad(fontSize) + out,
          line.center.dy + fontSize * 0.64,
        ),
    ];
  }

  /// From the end of [box] back to where a comma or a full stop goes.
  static double tail(double fontSize) => fontSize * 0.15 - pad(fontSize);

  static final LinkedHashMap<(TextSpan, double, double, int?), MarkedLines>
      _cache = LinkedHashMap();

  static MarkedLines of(
    TextSpan words, {
    required double maxWidth,
    required TextScaler scaler,
    int? maxLines,
  }) {
    final size = words.style?.fontSize ?? 14;
    final scaled = scaler.scale(size);
    final room = math.max(1.0, maxWidth - 2 * pad(scaled));
    final key = (words, room, scaled, maxLines);
    final hit = _cache.remove(key);
    if (hit != null) return _cache[key] = hit;
    final painter = TextPainter(
      text: words,
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: maxLines,
      ellipsis: maxLines == null ? null : '…',
    )..layout(maxWidth: room);
    final lines = <Rect>[];
    var top = 0.0;
    for (final m in painter.computeLineMetrics()) {
      lines.add(Rect.fromLTWH(0, top, math.min(m.width, room), m.height));
      top += m.height;
    }
    if (lines.isEmpty) lines.add(Rect.fromLTWH(0, 0, 0, painter.height));
    final built = MarkedLines._(
      Size(
        lines.map((l) => l.width).reduce(math.max).ceilToDouble(),
        painter.height,
      ),
      lines,
      scaled,
    );
    painter.dispose();
    if (_cache.length >= 240) _cache.remove(_cache.keys.first);
    return _cache[key] = built;
  }
}

/// A name marked with a highlighter in somebody's colour, and crossed off
/// with a pen, line after line, in the ink of whoever did it. The Chores
/// note, and the sheet a chore is written down in, are made of these.
class MarkedWords extends StatelessWidget {
  const MarkedWords({
    super.key,
    required this.words,
    required this.at,
    required this.marker,
    required this.seed,
    this.maxLines,
    this.closed = false,
    this.crossed = false,
    this.pen,
    this.onCrossed,
    this.lifted,
  });

  final TextSpan words;

  /// Where they stand ([MarkedLines.of] the same words).
  final MarkedLines at;
  final MarkerInk marker;
  final int seed;
  final int? maxLines;

  /// A comma or a full stop follows.
  final bool closed;

  /// Crossed off with [pen], which writes it when this turns on and takes
  /// it back when it turns off.
  final bool crossed;
  final LineInk? pen;

  /// The pen has left the last line.
  final VoidCallback? onCrossed;

  /// Picked up from the page, with this shadow under it.
  final BoxShadow? lifted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reInk = ReInk.of(context);
    final merging = reInk != null &&
        marker.maker != null &&
        reInk.coversUser(marker.maker!);
    final pad = MarkedLines.pad(at.fontSize);
    final pen = this.pen ?? LineInk.plain(theme.colorScheme);
    return SizedBox.fromSize(
      size: at.box,
      child: CustomPaint(
        painter: InkMarkerPainter(
          lines: at.strokes(closed: closed),
          ink: marker,
          seed: seed,
          reInk: merging ? reInk : null,
          brightness: theme.brightness,
          lifted: lifted,
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: pad,
              top: 0,
              width: at.size.width,
              child: Text.rich(words,
                  maxLines: maxLines,
                  overflow: maxLines == null ? null : TextOverflow.ellipsis),
            ),
            for (final (i, line) in at.lines.indexed)
              Positioned.fromRect(
                rect: Rect.fromCenter(
                  center: line.center.translate(pad, at.fontSize * 0.04),
                  width: line.width + pad,
                  height: at.fontSize * 1.15,
                ),
                child: IgnorePointer(
                  child: InkStroke(
                    kind: StrokeKind.strike,
                    drawn: crossed,
                    hand: pen.hand,
                    ink: pen.ink,
                    strength: _dry,
                    // One feel for the whole name.
                    own: pen.own && i == at.lines.length - 1,
                    animate: pen.animate,
                    speed: pen.speed,
                    delay: InkStroke.strokeTime(pen.speed) * (0.7 * i),
                    onLifted: i == at.lines.length - 1 ? onCrossed : null,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Over a marker a pencil's strength is lost: the pen stays a pen.
  static const double _dry = 0.9;
}

/// One [name] marked where it stands in a row, in the room it has there.
class MarkedName extends StatelessWidget {
  const MarkedName({
    super.key,
    required this.name,
    required this.style,
    required this.marker,
    this.maxLines = 1,
    this.crossed = false,
    this.pen,
  });

  final String name;
  final TextStyle style;
  final MarkerInk marker;
  final int maxLines;
  final bool crossed;
  final LineInk? pen;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, room) {
        final scaler = MediaQuery.textScalerOf(context);
        final around = 2 * MarkedLines.pad(scaler.scale(style.fontSize ?? 14));
        final words = TextSpan(
          text: name,
          style: WholeWords.styleFor(context, name, style,
              maxWidth: room.maxWidth - around),
        );
        return MarkedWords(
          words: words,
          at: MarkedLines.of(
            words,
            maxWidth: room.maxWidth,
            scaler: scaler,
            maxLines: maxLines,
          ),
          marker: marker,
          seed: InkMarkerPainter.seedOf(name),
          maxLines: maxLines,
          crossed: crossed,
          pen: pen,
        );
      },
    );
  }
}
