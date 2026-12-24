import 'dart:math' as math;
import 'dart:typed_data';

import 'line_decoder.dart';

/// One row of the page read over its whole width, whatever boxes were found
/// on it.
class RowBand {
  const RowBand(this.evidence,
      {required this.left,
      required this.step,
      required this.middle,
      required this.height});

  final LineEvidence evidence;

  /// Where the first step lies on the straightened page, and how wide one is.
  final double left;
  final double step;
  final double middle;
  final double height;
}

/// A name found on a [RowBand], from the step [from] up to and with [to].
class SpottedName {
  const SpottedName(
      this.name, this.letters, this.score, this.band, this.from, this.to);

  final String name;
  final int letters;

  /// 0 when the reader's own best guess is exactly this name, and less by what
  /// every other letter costs.
  final double score;
  final RowBand band;
  final int from;
  final int to;

  double get left => band.left + from * band.step;
  double get right => band.left + (to + 1) * band.step;

  /// What it explains: a longer name before the shorter one inside it.
  double get worth => score + letters * NameSpotter.kLeast;

  bool touches(SpottedName other) =>
      identical(band, other.band) && from <= other.to && other.from <= to;
}

/// Looks for given names in what the reader saw, instead of asking what a box
/// says: a box cut too short, one over two columns or none at all does not
/// hide a name the household has written before.
class NameSpotter {
  NameSpotter(Iterable<String> names)
      : _names = [
          for (final name in names)
            if (Symbols.fold(name) case final key
                when key.where(Symbols.isWritten).length >= 3)
              (name.trim(), Int32List.fromList(key)),
        ];

  final List<(String, Int32List)> _names;

  /// How far below the reader's own guess a name may lie, a letter.
  static const double kLeast = 0.6;

  /// What a name costs that begins or ends inside a word.
  static const double _inside = -3;

  /// Where nothing is likely no letter is cheap: the guess counts as at least
  /// this likely.
  static const double _surest = -1.2;
  static const double _never = -9;
  static const double _none = double.negativeInfinity;

  /// The names on [bands], none over another, the best first.
  List<SpottedName> find(List<RowBand> bands) {
    final found = [
      for (final band in bands) ..._on(band),
    ]..sort((a, b) => b.worth.compareTo(a.worth));
    final kept = <SpottedName>[];
    for (final name in found) {
      if (!kept.any(name.touches)) kept.add(name);
    }
    return kept;
  }

  Iterable<SpottedName> _on(RowBand band) sync* {
    final seen = band.evidence;
    final steps = seen.steps, width = Symbols.count;
    if (steps == 0) return;
    // Every letter against the best guess of its step.
    final cost = Float64List(steps * width);
    final nearest = Float64List(width)..fillRange(0, width, _never);
    final quiet = List<bool>.filled(steps, false);
    final space = List<bool>.filled(steps, false);
    for (var t = 0; t < steps; t++) {
      var top = _surest;
      for (var s = 0; s < width; s++) {
        top = math.max(top, seen.at(t, s));
      }
      for (var s = 0; s < width; s++) {
        final c = math.max(_never, seen.at(t, s)) - top;
        cost[t * width + s] = c;
        if (c > nearest[s]) nearest[s] = c;
      }
      final gap = math.exp(seen.at(t, Symbols.space));
      space[t] = gap > 0.3;
      quiet[t] = math.exp(seen.at(t, 0)) + gap > 0.5;
    }
    double edge(int t, int way) {
      for (var k = 0; k < 3; k++, t += way) {
        if (t < 0 || t >= steps || space[t]) return 0;
        if (!quiet[t]) return _inside;
      }
      return 0;
    }

    final before = [for (var t = 0; t < steps; t++) edge(t - 1, -1)];
    final after = [for (var t = 0; t < steps; t++) edge(t + 1, 1)];
    for (final (name, key) in _names) {
      final n = key.length;
      final least = -kLeast * n;
      // Most names have a letter that is nowhere on the row.
      var hope = 0.0;
      for (var i = 0; i < n && hope > least; i++) {
        hope += nearest[key[i]];
      }
      if (hope <= least || steps < n) continue;
      // Two states a letter: on it, and the nothing that may follow it.
      var on = Float64List(n)..fillRange(0, n, _none);
      var off = Float64List(n)..fillRange(0, n, _none);
      var on2 = Float64List(n), off2 = Float64List(n);
      var onAt = Int32List(n), offAt = Int32List(n);
      var onAt2 = Int32List(n), offAt2 = Int32List(n);
      var best = _none;
      var from = 0, to = 0;
      for (var t = 0; t < steps; t++) {
        final empty = cost[t * width];
        for (var i = 0; i < n; i++) {
          var b = on[i];
          var at = onAt[i];
          if (i == 0) {
            if (before[t] > b) {
              b = before[t];
              at = t;
            }
          } else {
            if (off[i - 1] > b) {
              b = off[i - 1];
              at = offAt[i - 1];
            }
            if (key[i] != key[i - 1] && on[i - 1] > b) {
              b = on[i - 1];
              at = onAt[i - 1];
            }
          }
          on2[i] = b + cost[t * width + key[i]];
          onAt2[i] = at;
          final rests = off[i] >= on[i];
          off2[i] = (rests ? off[i] : on[i]) + empty;
          offAt2[i] = rests ? offAt[i] : onAt[i];
        }
        (on, on2) = (on2, on);
        (off, off2) = (off2, off);
        (onAt, onAt2) = (onAt2, onAt);
        (offAt, offAt2) = (offAt2, offAt);
        final end = on[n - 1] + after[t];
        if (end > best) {
          best = end;
          from = onAt[n - 1];
          to = t;
        }
      }
      if (best > least) yield SpottedName(name, n, best, band, from, to);
    }
  }
}
