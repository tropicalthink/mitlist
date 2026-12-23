import 'dart:io';
import 'dart:math' as math;

import 'package:mitlist/services/restock_model.dart';
import 'package:mitlist/services/words/word_list.dart';
import 'package:mitlist/services/words/word_names.dart';

import 'fast_replay.dart';
import 'household_sim.dart';

/// Searches [RestockTuning] on simulated households:
///
///     dart run test/intelligence/tune.dart 200
///
/// Tunes on seeds 1 to 6 and prints the winner on seeds 101 to 106 too, which
/// nothing is ever chosen by.
void main(List<String> args) {
  final rounds = args.isEmpty ? 0 : int.parse(args.first);
  final words = WordList.parse(kWordNames)
    ..keep(File('assets/words/kept.tsv').readAsStringSync());
  final shelfOf = {for (final t in words.all) t.id: t.category};
  List<SimHousehold> make(Iterable<int> seeds) => [
        for (final p in simProfiles)
          for (final s in seeds) SimHousehold.make(p, s),
      ];
  FastScore run(List<SimHousehold> on, RestockTuning t) {
    final score = FastScore();
    for (final h in on) {
      fastReplay(h, t, score, shelfOf: shelfOf);
    }
    return score;
  }

  final tune = make([1, 2, 3, 4, 5, 6]);
  // First chances that mean what they say; then the line above which a thing
  // is offered: right is worth one, wrong costs two.
  double worth(FastScore s) => -s.surprise;
  double use(FastScore s) =>
      (s.offeredRight - 2 * (s.offered - s.offeredRight)) / s.needed;

  const start = RestockTuning();
  var best = [
    start.paceWeight, start.memory, start.spread, start.spreadWeight, //
    start.quitAlpha, start.quitBeta, start.unseen, start.amountPower,
    start.leftover, start.reach, start.offerFrom,
  ];
  RestockTuning of(List<double> v) => RestockTuning(
      paceWeight: v[0],
      memory: v[1],
      spread: v[2],
      spreadWeight: v[3], //
      quitAlpha: v[4],
      quitBeta: v[5],
      unseen: v[6],
      amountPower: v[7],
      leftover: v[8],
      reach: v[9],
      offerFrom: v[10]);
  final watch = Stopwatch()..start();
  var top = run(tune, start);
  print('start $top worth ${worth(top).toStringAsFixed(4)} '
      '${watch.elapsedMilliseconds}ms');
  final r = math.Random(11);
  final few = [
    for (final (i, h) in tune.indexed)
      if (i % 2 == 0) h
  ];
  var topFew = worth(run(few, start));
  for (var i = 0; i < rounds; i++) {
    final next = [
      for (final v in best)
        r.nextDouble() < 0.35
            ? v * math.exp(0.25 * (r.nextDouble() * 2 - 1))
            : v,
    ];
    final w = worth(run(few, of(next)));
    if (w <= topFew) continue;
    topFew = w;
    best = next;
    print('$i ${w.toStringAsFixed(4)} '
        '${best.map((v) => v.toStringAsFixed(3)).join(' ')}');
  }
  for (var from = 0.4; from < 0.8; from += 0.04) {
    final s = run(tune, of([...best.take(best.length - 1), from]));
    print('from ${from.toStringAsFixed(2)} ${use(s).toStringAsFixed(4)} $s');
  }
  top = run(tune, of(best));
  print('tuned on   $top worth ${worth(top).toStringAsFixed(4)}');
  print('held out   ${run(make([101, 102, 103, 104, 105, 106]), of(best))}');
  for (final p in simProfiles) {
    final s =
        run([for (var i = 1; i <= 6; i++) SimHousehold.make(p, i)], of(best));
    print('${p.name.padRight(20)} $s');
  }
}
