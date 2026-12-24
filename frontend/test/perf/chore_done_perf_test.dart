// Plan 072, law 7: Done on a chore in a long queue. The tap answers in its
// own frame, the moment redraws its row and not the screen, the worst frame
// of the stamp, next turn and settle stays in budget, and at rest nothing
// is scheduled. Prints its numbers.

import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/moments/pieces/ink_check.dart';

import '../screens/chores/chore_moments_test.dart' show Tab, todayChore;
import 'perf_probe.dart';

const _chores = 200;

void main() {
  testWidgets(
      'Done on a 200-chore queue stays within the frame budget and costs '
      'nothing at rest', (tester) async {
    final tab = Tab();
    await tab.pump(tester, chores: [
      for (var i = 0; i < _chores; i++) todayChore('c$i', 'Chore $i'),
    ]);
    await tab.frames(tester, 20);
    expect(SchedulerBinding.instance.hasScheduledFrame, isFalse,
        reason: 'the queue at rest schedules nothing');

    final builds = BuildCounter()..start();
    final frames = <int>[];
    final watch = Stopwatch();
    await tester.tap(find.byType(InkCheck).at(1));
    watch.start();
    await tester.pump();
    frames.add(watch.elapsedMicroseconds);
    final firstFrameScreen = builds.of('ChoresScreen');

    // The stamp, the next turn sliding in, the hold and the settle.
    for (var i = 0; i < 180; i++) {
      watch
        ..reset()
        ..start();
      await tester.pump(const Duration(milliseconds: 16));
      frames.add(watch.elapsedMicroseconds);
    }
    builds.stop();
    frames.sort();
    final worst = frames.last / 1000;
    final p90 = frames[(frames.length * 0.9).floor()] / 1000;
    // ignore: avoid_print
    print('PERF chore done ($_chores chores): worst frame '
        '${worst.toStringAsFixed(2)} ms, p90 ${p90.toStringAsFixed(2)} ms, '
        'screen=${builds.of('ChoresScreen')} rows=${builds.of('_ChoreRow')} '
        'items=${builds.of('_ChoreItem')} builds=${builds.total}\n'
        '  top: ${builds.top()}');

    // The tap's frame redraws the row; the screen at most once more, for
    // the cache's echo of the write (this fake answers at once), which
    // keeps the held row as it is.
    expect(firstFrameScreen, lessThanOrEqualTo(1));
    // The screen rebuilds only when the row lets go into the ledger (and
    // for the toast's cache echo), never per frame of the motion.
    expect(builds.of('ChoresScreen'), lessThan(6));
    expect(p90, lessThan(16 * slowMachine));
    expect(worst, lessThan(500 * slowMachine));

    await tester.pump(const Duration(seconds: 3));
    await tab.frames(tester, 30);
    expect(SchedulerBinding.instance.hasScheduledFrame, isFalse,
        reason: 'after the settle nothing runs: zero cost at rest');
    expect(tester.takeException(), isNull);
  });
}
