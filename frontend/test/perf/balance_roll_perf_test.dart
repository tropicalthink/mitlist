// Plan 072, law 7: the balance rolling to zero over a long expense list.
// The figure's wheels repaint only the figure, the worst frame of the roll
// and the inks meeting stays in budget, and at rest nothing is scheduled.
// Prints its numbers.

import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/finance_models.dart';

import '../screens/money/expense_moments_test.dart'
    show Money, groupId, me, owing;
import 'perf_probe.dart';

const _expenses = 300;

void main() {
  testWidgets(
      'the balance rolling to zero over 300 expenses stays within the frame '
      'budget and costs nothing at rest', (tester) async {
    final money = Money();
    final day = DateTime.utc(2026, 12, 1);
    await money.pump(tester, summary: owing(1609), expenses: [
      for (var i = 0; i < _expenses; i++)
        Expense(
          id: 'e$i',
          groupId: groupId,
          payerId: me,
          amount: 100 + i,
          baseAmount: 100 + i,
          fxRate: 1,
          description: 'Expense $i',
          category: 'groceries',
          currency: 'EUR',
          notes: '',
          date: day.subtract(Duration(days: i ~/ 6)),
          createdAt: day,
        ),
    ]);
    await money.frames(tester, 20);
    expect(SchedulerBinding.instance.hasScheduledFrame, isFalse,
        reason: 'the screen at rest schedules nothing');

    final builds = BuildCounter()..start();
    final frames = <int>[];
    final watch = Stopwatch();
    money.repo.setSummary(owing(0));
    for (var i = 0; i < 120; i++) {
      watch
        ..reset()
        ..start();
      await tester.pump(const Duration(milliseconds: 16));
      frames.add(watch.elapsedMicroseconds);
    }
    builds.stop();
    expect(find.text('You and Jonas are even.'), findsOneWidget);
    frames.sort();
    final worst = frames.last / 1000;
    final p90 = frames[(frames.length * 0.9).floor()] / 1000;
    // ignore: avoid_print
    print('PERF balance roll ($_expenses expenses): worst frame '
        '${worst.toStringAsFixed(2)} ms, p90 ${p90.toStringAsFixed(2)} ms, '
        'screen=${builds.of('ExpensesScreen')} '
        'figure=${builds.of('RollingFigure')} builds=${builds.total}\n'
        '  top: ${builds.top()}');

    // The wheels paint; they never rebuild the figure or the screen per
    // frame.
    expect(builds.of('RollingFigure'), lessThan(6));
    expect(builds.of('ExpensesScreen'), lessThan(6));
    expect(p90, lessThan(16 * slowMachine));
    expect(worst, lessThan(500 * slowMachine));

    await money.frames(tester, 30);
    expect(SchedulerBinding.instance.hasScheduledFrame, isFalse,
        reason: 'after the inks meet nothing runs: zero cost at rest');
    expect(tester.takeException(), isNull);
  });
}
