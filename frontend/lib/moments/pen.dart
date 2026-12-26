import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui';

import 'ink.dart';

/// What a pen draws.
enum StrokeKind {
  /// A check mark in a box.
  tick,

  /// A line through words, left to right.
  strike,

  /// A line under a whole (a finished list).
  underline,

  /// A ring drawn round someone's badge: their ink seen for the first time.
  ring,

  /// One stroke of a tally, top to bottom: something done, once.
  mark,

  /// A small heart in one go: thanks for something done.
  heart,
}

/// A modelled pen stroke (plan 072, law 5): a variable-width outline built
/// from sampled points the way perfect-freehand builds one, thick where the
/// pen lands and presses at the turn, thinning with speed, tapering as it
/// lifts, along a person's [InkHand].
///
/// Built once per hand, kind and size and cached ([PenStroke.of]); a frame
/// only looks up the outline for its progress, which is itself built once
/// ([pathAt] keeps [steps] outlines per stroke). Nothing is laid out or
/// rebuilt while a stroke draws.
class PenStroke {
  PenStroke._(this._points, this._widths, this._arc, this._time);

  /// How finely a stroke's progress is cut: enough for a smooth 120 Hz
  /// draw of the slowest stroke.
  static const int steps = 96;

  final List<Offset> _points;
  final List<double> _widths;

  /// Cumulative arc length of each point, 0 to 1.
  final List<double> _arc;

  /// Cumulative pen time at each point, 0 to 1: the pen lingers at a
  /// tick's turn and hurries up the long stroke.
  final List<double> _time;

  final List<Path?> _outlines = List<Path?>.filled(steps + 1, null);

  static final LinkedHashMap<(int, StrokeKind, int, int), PenStroke> _cache =
      LinkedHashMap();

  /// The most strokes kept: ticks are few (one per hand and size), strikes
  /// one per hand and width bucket.
  static const int _cacheLimit = 160;

  /// How many strokes are cached now (for tests).
  static int get cachedCount => _cache.length;

  /// The stroke of [kind] in [hand], for a box of [size] (a tick) or a
  /// line [size].width long (a strike, an underline).
  static PenStroke of(InkHand hand, StrokeKind kind, Size size) {
    // Strikes vary by word length: bucket their width to 4 px so a list of
    // names shares a handful of strokes.
    final w = switch (kind) {
      StrokeKind.tick ||
      StrokeKind.ring ||
      StrokeKind.mark ||
      StrokeKind.heart =>
        (size.width * 2).round(),
      StrokeKind.strike || StrokeKind.underline => (size.width / 4).round(),
    };
    final h = (size.height * 2).round();
    final key = (hand.seed, kind, w, h);
    final hit = _cache.remove(key);
    if (hit != null) {
      _cache[key] = hit;
      return hit;
    }
    final built = switch (kind) {
      StrokeKind.tick => _tick(hand, size),
      StrokeKind.strike => _line(hand, Size(w * 4.0, size.height), 1),
      StrokeKind.underline => _line(hand, Size(w * 4.0, size.height), 1.6),
      StrokeKind.ring => _ring(hand, size),
      StrokeKind.mark => _mark(hand, size),
      StrokeKind.heart => _heart(hand, size),
    };
    _cache[key] = built;
    if (_cache.length > _cacheLimit) _cache.remove(_cache.keys.first);
    return built;
  }

  /// Drops every cached stroke (tests).
  static void clearCache() => _cache.clear();

  /// The arc length the pen has covered when [progress] of its time has
  /// passed (0 to 1).
  double arcAt(double progress) {
    final t = progress.clamp(0.0, 1.0);
    if (t >= 1) return 1;
    if (t <= 0) return 0;
    var lo = 0;
    var hi = _time.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (_time[mid] <= t) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final span = _time[hi] - _time[lo];
    final f = span <= 0 ? 0.0 : (t - _time[lo]) / span;
    return _arc[lo] + (_arc[hi] - _arc[lo]) * f;
  }

  /// Where the pen is at [progress] of its time.
  Offset tipAt(double progress) {
    final s = arcAt(progress);
    final i = _indexAtArc(s);
    if (i >= _points.length - 1) return _points.last;
    final span = _arc[i + 1] - _arc[i];
    final f = span <= 0 ? 0.0 : (s - _arc[i]) / span;
    return Offset.lerp(_points[i], _points[i + 1], f)!;
  }

  /// The ink laid down by [progress] of the pen's time: the outline of the
  /// stroke so far, with a round nib at its tip. Null before the pen lands.
  Path? pathAt(double progress) {
    final step = (progress.clamp(0.0, 1.0) * steps).round();
    if (step == 0) return null;
    return _outlines[step] ??= _outline(arcAt(step / steps));
  }

  /// The whole stroke, dry.
  Path get whole => pathAt(1)!;

  int _indexAtArc(double s) {
    var lo = 0;
    var hi = _arc.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (_arc[mid] <= s) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  Path _outline(double s) {
    final last = _indexAtArc(s);
    final points = <Offset>[];
    final widths = <double>[];
    for (var i = 0; i <= last && i < _points.length; i++) {
      points.add(_points[i]);
      widths.add(_widths[i]);
    }
    if (last < _points.length - 1) {
      final span = _arc[last + 1] - _arc[last];
      final f = span <= 0 ? 0.0 : (s - _arc[last]) / span;
      final tip = Offset.lerp(_points[last], _points[last + 1], f)!;
      if ((tip - points.last).distance > 0.05) {
        points.add(tip);
        widths.add(_widths[last] + (_widths[last + 1] - _widths[last]) * f);
      }
    }
    if (points.length == 1) {
      return Path()
        ..addOval(
            Rect.fromCircle(center: points.first, radius: widths.first / 2));
    }
    final left = <Offset>[];
    final right = <Offset>[];
    for (var i = 0; i < points.length; i++) {
      final prev = points[math.max(0, i - 1)];
      final next = points[math.min(points.length - 1, i + 1)];
      var tangent = next - prev;
      if (tangent.distance == 0) tangent = const Offset(1, 0);
      final n = Offset(-tangent.dy, tangent.dx) / tangent.distance;
      final half = widths[i] / 2;
      left.add(points[i] + n * half);
      right.add(points[i] - n * half);
    }
    final path = Path()..moveTo(left.first.dx, left.first.dy);
    _smooth(path, left);
    // The nib at the tip.
    final tipRadius = Radius.circular(math.max(widths.last / 2, 0.01));
    path.arcToPoint(right.last, radius: tipRadius);
    _smooth(path, right.reversed.toList());
    final startRadius = Radius.circular(math.max(widths.first / 2, 0.01));
    path.arcToPoint(left.first, radius: startRadius);
    path.close();
    return path;
  }

  /// Quadratic curves through the midpoints of [points], so the outline has
  /// no corners where samples meet.
  static void _smooth(Path path, List<Offset> points) {
    if (points.length < 3) {
      for (final p in points.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      return;
    }
    path.lineTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length - 1; i++) {
      final mid = (points[i] + points[i + 1]) / 2;
      path.quadraticBezierTo(points[i].dx, points[i].dy, mid.dx, mid.dy);
    }
    path.lineTo(points.last.dx, points.last.dy);
  }

  // ---- Geometry -------------------------------------------------------------

  static PenStroke _tick(InkHand hand, Size size) {
    final s = math.min(size.width, size.height);
    final turnX = 0.14 + hand.lean * 0.78;
    final a = Offset(0.17, 0.50);
    final b = Offset(turnX, 0.80);
    final end = Offset(0.90, 0.14);
    final c = end + (end - b) * hand.overshoot;
    final centre = const Offset(0.5, 0.5);
    Offset place(Offset p) {
      final d = p - centre;
      final cos = math.cos(hand.angle);
      final sin = math.sin(hand.angle);
      final r = Offset(d.dx * cos - d.dy * sin, d.dx * sin + d.dy * cos);
      return Offset(
        size.width / 2 + r.dx * s,
        size.height / 2 + r.dy * s,
      );
    }

    // The turn is rounded a hair, as a pen turns, not as a polyline bends.
    final raw = <Offset>[];
    const down = 14;
    const up = 30;
    final round = 0.05;
    final beforeTurn = b + (a - b) * (round / (a - b).distance);
    final afterTurn = b + (c - b) * (round / (c - b).distance);
    for (var i = 0; i <= down; i++) {
      raw.add(Offset.lerp(a, beforeTurn, i / down)!);
    }
    for (var i = 1; i <= 4; i++) {
      final t = i / 5;
      final u = 1 - t;
      raw.add(beforeTurn * (u * u) + b * (2 * u * t) + afterTurn * (t * t));
    }
    for (var i = 0; i <= up; i++) {
      raw.add(Offset.lerp(afterTurn, c, i / up)!);
    }
    final points = [for (final p in raw) place(p)];
    final arc = _arcOf(points);
    final turnAt = arc[down + 2];
    final base = s * 0.115 * hand.weight;
    final widths = <double>[];
    final speeds = <double>[];
    for (var i = 0; i < points.length; i++) {
      final at = arc[i];
      // Speed: steady down, slowing into the turn, quick up the long
      // stroke, easing a little as the pen lifts.
      final double speed;
      if (at < turnAt) {
        final into = at / turnAt;
        speed = 0.62 - 0.30 * _smoothstep(0.6, 1.0, into);
      } else {
        final out = (at - turnAt) / (1 - turnAt);
        speed = 0.32 +
            1.05 * _smoothstep(0.0, 0.45, out) -
            0.15 * _smoothstep(0.75, 1.0, out);
      }
      speeds.add(speed);
      // Pressure: the landing swells in, the turn presses, speed thins.
      final landing = 0.72 + 0.28 * _smoothstep(0.0, 0.10, at);
      final press = 1.0 - 0.32 * ((speed - 0.32) / 1.05).clamp(0.0, 1.0);
      final lift = 1 - _smoothstep(1 - hand.taper, 1.0, at) * 0.9;
      widths.add(base * landing * press * lift);
    }
    return PenStroke._(points, widths, arc, _timeOf(arc, speeds));
  }

  /// A ring round a badge, as a pen circles a name on a paper list: it
  /// lands near the top, runs once round and a little past where it began,
  /// never quite a circle (the hand's lean squeezes it, its angle turns it).
  static PenStroke _ring(InkHand hand, Size size) {
    final centre = Offset(size.width / 2, size.height / 2);
    final s = math.min(size.width, size.height);
    final base = s * 0.045 * hand.weight;
    final radius = s / 2 - base;
    // Clockwise from a little left of the top; once round and past.
    final start = -math.pi / 2 - 0.5 + hand.angle * 4;
    final sweep = math.pi * 2 * (1.06 + hand.overshoot);
    final squeeze = 0.94 + (hand.lean - 0.30) * 0.5;
    const count = 72;
    final points = <Offset>[];
    for (var i = 0; i <= count; i++) {
      final t = i / count;
      final a = start + sweep * t;
      // The pen drifts outward a hair as it comes round, so the ends cross
      // rather than meet.
      final r = radius * (0.97 + 0.05 * t);
      points.add(centre + Offset(math.cos(a) * r, math.sin(a) * r * squeeze));
    }
    final arc = _arcOf(points);
    final widths = <double>[];
    final speeds = <double>[];
    for (final at in arc) {
      final land = 0.6 + 0.4 * _smoothstep(0.0, 0.08, at);
      final lift = 1 - 0.8 * _smoothstep(1 - hand.taper * 0.5, 1.0, at);
      widths.add(base * land * lift);
      speeds.add(0.55 + 0.6 * _smoothstep(0.0, 0.3, at));
    }
    return PenStroke._(points, widths, arc, _timeOf(arc, speeds));
  }

  /// A tally's stroke: the pen lands at the top, leans the way the hand
  /// leans and lifts at the foot, bowed by a hair.
  static PenStroke _mark(InkHand hand, Size size) {
    final w = size.width;
    final h = size.height;
    final lean = w * (0.22 + hand.angle * 1.6);
    final bow = (hand.seed.isEven ? 1 : -1) * w * 0.05;
    const count = 24;
    final points = <Offset>[
      for (var i = 0; i <= count; i++)
        Offset(
          w / 2 +
              lean * (1 - 2 * i / count) +
              math.sin(math.pi * i / count) * bow,
          h * (0.07 + (0.86 + hand.overshoot * 0.5) * i / count),
        ),
    ];
    final arc = _arcOf(points);
    final base = h * 0.135 * hand.weight;
    final widths = <double>[];
    final speeds = <double>[];
    for (final at in arc) {
      final land = 0.7 + 0.3 * _smoothstep(0.0, 0.15, at);
      final lift = 1 - 0.7 * _smoothstep(1 - hand.taper, 1.0, at);
      widths.add(base * land * lift);
      speeds.add(0.6 + 0.6 * _smoothstep(0.0, 0.4, at));
    }
    return PenStroke._(points, widths, arc, _timeOf(arc, speeds));
  }

  /// A heart as one writes it at the foot of a note: from the point up
  /// round the left side, over the dip and back down past where it began,
  /// so the ends cross rather than meet.
  static PenStroke _heart(InkHand hand, Size size) {
    const box = Size(24, 22);
    const from = Offset(12.4, 19.4);
    const curves = [
      (Offset(8, 15.6), Offset(3, 12), Offset(3.2, 7.2)),
      (Offset(3.4, 3.4), Offset(8.6, 2.2), Offset(11.7, 7.6)),
      (Offset(13.6, 2.3), Offset(20, 2.3), Offset(20.7, 6.7)),
      (Offset(21.4, 11.3), Offset(16, 15.6), Offset(11.3, 20.3)),
    ];
    final s = math.min(size.width / box.width, size.height / box.height);
    final centre = box.center(Offset.zero);
    final cos = math.cos(hand.angle * 0.8);
    final sin = math.sin(hand.angle * 0.8);
    Offset place(Offset p) {
      final d = (p - centre) * s;
      return Offset(
        size.width / 2 + d.dx * cos - d.dy * sin,
        size.height / 2 + d.dx * sin + d.dy * cos,
      );
    }

    final points = <Offset>[place(from)];
    var at = from;
    for (final (a, b, to) in curves) {
      for (var i = 1; i <= 14; i++) {
        final t = i / 14;
        final u = 1 - t;
        points.add(place(at * (u * u * u) +
            a * (3 * u * u * t) +
            b * (3 * u * t * t) +
            to * (t * t * t)));
      }
      at = to;
    }
    final arc = _arcOf(points);
    final base = s * 2.3 * hand.weight;
    final widths = <double>[];
    final speeds = <double>[];
    for (final at in arc) {
      final land = 0.6 + 0.4 * _smoothstep(0.0, 0.08, at);
      final lift = 1 - 0.6 * _smoothstep(1 - hand.taper * 0.5, 1.0, at);
      // Into the dip the pen slows.
      final dip = 1 - 0.45 * (1 - ((at - 0.47).abs() / 0.1).clamp(0.0, 1.0));
      widths.add(base * land * lift);
      speeds.add((0.6 + 0.5 * _smoothstep(0.0, 0.25, at)) * dip);
    }
    return PenStroke._(points, widths, arc, _timeOf(arc, speeds));
  }

  static PenStroke _line(InkHand hand, Size size, double weight) {
    final w = size.width;
    final y = size.height / 2;
    // A hand's line is never ruled: it tilts a little with the hand and
    // bows by a pixel.
    final tilt = hand.angle * 0.18;
    final bow = (hand.seed.isEven ? 1 : -1) * math.min(1.6, w * 0.006 + 0.4);
    final count = math.max(8, math.min(48, (w / 6).round()));
    final points = <Offset>[];
    for (var i = 0; i <= count; i++) {
      final t = i / count;
      final x = -1.5 + (w + 3) * t;
      points
          .add(Offset(x, y + (x - w / 2) * tilt + math.sin(math.pi * t) * bow));
    }
    final arc = _arcOf(points);
    final base = math.max(1.4, size.height * 0.11) * weight * hand.weight;
    final widths = <double>[];
    final speeds = <double>[];
    for (final at in arc) {
      final land = 0.55 + 0.45 * _smoothstep(0.0, 0.06, at);
      final lift = 1 - 0.75 * _smoothstep(1 - hand.taper * 0.4, 1.0, at);
      widths.add(base * land * lift);
      speeds.add(0.7 + 0.5 * _smoothstep(0.0, 0.25, at));
    }
    return PenStroke._(points, widths, arc, _timeOf(arc, speeds));
  }

  static List<double> _arcOf(List<Offset> points) {
    final out = <double>[0];
    var total = 0.0;
    for (var i = 1; i < points.length; i++) {
      total += (points[i] - points[i - 1]).distance;
      out.add(total);
    }
    if (total == 0) {
      return [
        for (var i = 0; i < points.length; i++)
          i / math.max(1, points.length - 1)
      ];
    }
    return [for (final a in out) a / total];
  }

  /// Pen time at each point: the time to cover each segment is its length
  /// over the pen's speed there.
  static List<double> _timeOf(List<double> arc, List<double> speeds) {
    final out = <double>[0];
    var total = 0.0;
    for (var i = 1; i < arc.length; i++) {
      final v = (speeds[i] + speeds[i - 1]) / 2;
      total += (arc[i] - arc[i - 1]) / math.max(v, 0.05);
      out.add(total);
    }
    return [for (final t in out) total == 0 ? 0.0 : t / total];
  }

  static double _smoothstep(double a, double b, double x) {
    final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }
}
