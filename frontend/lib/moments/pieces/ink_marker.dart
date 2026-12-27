import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../theme/member_colors.dart';
import '../ink.dart';
import 're_ink.dart';

/// Whose highlighter a name is marked with: the member's own note colour,
/// behind the words, as [MemberColors] gives their badge; nobody's is the
/// plain paper tone of an empty badge. A maker who has moved out keeps
/// theirs, faded.
@immutable
class MarkerInk {
  const MarkerInk({
    required this.color,
    this.maker,
    this.roster = const [],
  });

  factory MarkerInk.of(
    String? maker, {
    required ThemeData theme,
    required Iterable<String> roster,
    Set<String> former = const {},
  }) {
    final scheme = theme.colorScheme;
    if (maker == null || maker.isEmpty) {
      return MarkerInk(
          color: Color.lerp(scheme.surface, scheme.outlineVariant, 0.55)!);
    }
    final color = MemberColors.of(maker, theme.brightness, roster).background;
    return MarkerInk(
      color: former.contains(maker) ? fadedOn(color, scheme.surface) : color,
      maker: maker,
      roster: roster,
    );
  }

  final Color color;
  final String? maker;
  final Iterable<String> roster;

  /// A marking half worn away: what is done, and whoever has left.
  static Color fadedOn(Color color, Color surface) =>
      Color.lerp(color, surface, 0.5)!;

  MarkerInk faded(ThemeData theme) => MarkerInk(
        color: fadedOn(color, theme.colorScheme.surface),
        maker: maker,
        roster: roster,
      );

  @override
  bool operator ==(Object other) =>
      other is MarkerInk && other.color == color && other.maker == maker;

  @override
  int get hashCode => Object.hash(color, maker);
}

/// Words marked with a highlighter (plan 072, law 1): one stroke for each
/// line, a little uneven along its edges as a felt tip leaves it. The same
/// words are marked the same way in every frame and on every phone ([seed]
/// comes from the words themselves), and widening a line moves its edges
/// with it rather than drawing them anew.
class InkMarkerPainter extends CustomPainter {
  InkMarkerPainter({
    required this.lines,
    required this.ink,
    required this.seed,
    this.reInk,
    this.brightness = Brightness.light,
    this.lifted,
  }) : super(repaint: reInk?.progress);

  /// The box each line's stroke fills.
  final List<Rect> lines;
  final MarkerInk ink;
  final int seed;

  /// A merge playing above: the guest's marks cloud into the person's.
  final ReInk? reInk;
  final Brightness brightness;

  /// The shadow under a marking picked up from the page.
  final BoxShadow? lifted;

  /// A number for [text] that is the same on every device.
  static int seedOf(String text) => InkHand.of(text).seed;

  static final LinkedHashMap<(int, int, int, int), Path> _paths =
      LinkedHashMap();

  /// How many outlines are kept now (for tests).
  static int get cachedCount => _paths.length;

  /// The outline of the [line]th stroke of [seed] in a box of [size].
  static Path outline(int seed, int line, Size size) {
    final w = size.width.round();
    final h = (size.height * 2).round();
    final key = (seed, line, w, h);
    final hit = _paths.remove(key);
    if (hit != null) return _paths[key] = hit;
    if (_paths.length >= 240) _paths.remove(_paths.keys.first);
    return _paths[key] = _draw(seed ^ (line * 0x9e3779b1), size);
  }

  static Path _draw(int seed, Size size) {
    final random = math.Random(seed & 0x7fffffff);
    double some(double most) => random.nextDouble() * most;
    const steps = 14;
    final wobble = size.height * 0.06;
    final path = Path();
    // The tip lands a little inside the left edge and lifts a little short
    // of the right one; the hand climbs by a hair on its way.
    final climb = size.height * 0.045;
    final top = <Offset>[];
    final foot = <Offset>[];
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final x = size.width * t;
      top.add(
          Offset(x + (i == 0 ? some(3) : 0), some(wobble) + climb * (1 - t)));
      foot.add(Offset(x - (i == steps ? some(4) : 0),
          size.height - wobble + some(wobble) - climb * t));
    }
    path.addPolygon([...top, ...foot.reversed], true);
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    var color = ink.color;
    final reInk = this.reInk;
    if (reInk != null) {
      final (from, to) = reInk.badges(brightness);
      color = Color.lerp(
        from.background,
        to.background,
        reInk.progress.value.clamp(0.0, 1.0),
      )!;
    }
    for (final (i, line) in lines.indexed) {
      if (line.width < 1) continue;
      canvas.save();
      canvas.translate(line.left, line.top);
      final path = outline(seed, i, line.size);
      if (lifted case final shadow?) {
        canvas.drawPath(path.shift(shadow.offset), shadow.toPaint());
      }
      canvas.drawPath(path, Paint()..color = color);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(InkMarkerPainter old) =>
      !listEquals(old.lines, lines) ||
      old.ink != ink ||
      old.seed != seed ||
      old.reInk != reInk ||
      old.brightness != brightness ||
      old.lifted != lifted;
}
