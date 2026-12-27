// Done on a chore among many (plan 072, law 7), and opening the tab with
// them. The press answers in its own frame, the pen and the rewrite redraw
// the note and not the screen, rows out of sight are not built, carrying a
// chore builds nothing per move, and at rest nothing is scheduled. Prints
// its numbers.

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/screens/chores/chore_rows.dart';

import '../screens/chores/support/chores_harness.dart';
import 'perf_probe.dart';

/// A month of a busy household on every chore.
List<CurrentChore> _many(int count) => [
      for (var i = 0; i < count; i++)
        rhythmChore(
          'c$i',
          'Chore $i',
          who: i % 3 == 0 ? 'me' : (i % 3 == 1 ? theoId : null),
          due: i % 5,
          did: [
            for (var d = 30; d > 0; d -= 1 + i % 4)
              (d.isEven ? 'me' : theoId, d),
          ],
        ),
    ];

void main() {
  for (final count in [40, 200]) {
    testWidgets('$count chores: opened, one done, at rest', (tester) async {
      final h = ChoresHarness();
      final opening = Stopwatch()..start();
      await h.pump(tester,
          chores: _many(count), userId: 'me', size: const Size(360, 780));
      opening.stop();
      final rows = find.byType(ChoreComingRow).evaluate().length;
      // Not one for every chore: those that fit, and a screen's worth more.
      expect(rows, lessThan(30));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(SchedulerBinding.instance.hasScheduledFrame, isFalse,
          reason: 'the tab at rest schedules nothing');

      final builds = BuildCounter()..start();
      final frames = <int>[];
      final watch = Stopwatch();
      await tester.tap(h.mark('c0'));
      watch.start();
      await tester.pump();
      frames.add(watch.elapsedMicroseconds);
      final firstFrameScreen = builds.of('ChoresScreen');

      // The stroke, the rest after it, the sentences and the row that comes.
      for (var i = 0; i < 180; i++) {
        watch
          ..reset()
          ..start();
        await tester.pump(const Duration(milliseconds: 16));
        frames.add(watch.elapsedMicroseconds);
      }
      builds.stop();
      final first = frames.first / 1000;
      frames.sort();
      final worst = frames.last / 1000;
      final p90 = frames[(frames.length * 0.9).floor()] / 1000;
      // ignore: avoid_print
      print('PERF chore done ($count chores): opened with $rows rows, first '
          'frame ${first.toStringAsFixed(2)} ms, worst '
          '${worst.toStringAsFixed(2)} ms, p90 ${p90.toStringAsFixed(2)} ms, '
          'screen=${builds.of('ChoresScreen')} '
          'note=${builds.of('ChoreNoteView')} words=${builds.of('_Plain')} '
          'rows=${builds.of('ChoreComingRow')} builds=${builds.total}\n'
          '  top: ${builds.top()}');

      // The press's frame, and at most once more for the cache's echo of
      // the write (this fake answers at once).
      expect(firstFrameScreen, lessThanOrEqualTo(1));
      // Then only as it is crossed off and written anew, never per frame.
      expect(builds.of('ChoresScreen'), lessThan(8));
      // The rows under it are not drawn again for it.
      expect(builds.of('ChoreComingRow'), lessThan(6));
      expect(p90, lessThan(16 * slowMachine));
      expect(worst, lessThan(500 * slowMachine));

      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(SchedulerBinding.instance.hasScheduledFrame, isFalse,
          reason: 'zero cost at rest');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('carrying a chore across the note', (tester) async {
    final h = ChoresHarness();
    await h.pump(tester,
        chores: _many(60), userId: 'me', size: const Size(360, 780));
    final finger = await tester.startGesture(tester.getCenter(h.mark('c0')));
    await tester.pump(const Duration(milliseconds: 160));
    await finger.moveBy(const Offset(12, 0));
    await tester.pump(const Duration(milliseconds: 300));

    final builds = BuildCounter()..start();
    final watch = Stopwatch()..start();
    for (var i = 0; i < 60; i++) {
      await finger.moveBy(Offset(i.isEven ? 2 : -1, 3));
      await tester.pump(const Duration(milliseconds: 16));
    }
    watch.stop();
    builds.stop();
    // ignore: avoid_print
    print('PERF chore carried: 60 moves in ${watch.elapsedMilliseconds} ms, '
        'screen=${builds.of('ChoresScreen')} '
        'note=${builds.of('ChoreNoteView')} builds=${builds.total}');
    expect(builds.of('ChoresScreen'), 0);
    // Only where it comes over somebody, or leaves them.
    expect(builds.of('ChoreNoteView'), lessThan(8));
    await finger.up();
    await h.settle(tester);
    expect(tester.takeException(), isNull);
  });
}
