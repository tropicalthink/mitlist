// Scale harness (plans/064): the heavy screens of a household two years in,
// opened cold on its saved copy with the server 300 ms away. Prints PERF
// lines: requests sent, frame build times (debug build: compare runs with
// each other, not with a phone's 16 ms budget) and what the screen kept.
// Run with `flutter test test/perf/scale_screens_test.dart`.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/screens/calendar/calendar_screen.dart';
import 'package:mitlist/screens/home/household_hub_screen.dart';
import 'package:mitlist/screens/lists/list_detail_screen.dart';
import 'package:mitlist/screens/lists/lists_screen.dart';
import 'package:mitlist/screens/money/expenses_screen.dart';

import '../support/fake_network.dart';
import '../support/offline_app.dart';
import 'perf_probe.dart';
import 'scale/two_year_household.dart';

/// Pumps [n] frames 16 ms apart; returns each frame's wall time in us.
Future<List<int>> _frames(WidgetTester tester, int n) async {
  final times = <int>[];
  for (var i = 0; i < n; i++) {
    final watch = Stopwatch()..start();
    await tester.pump(const Duration(milliseconds: 16));
    times.add(watch.elapsedMicroseconds);
  }
  return times;
}

String _frameLine(List<int> us) {
  final sorted = [...us]..sort();
  int at(double q) => sorted[((sorted.length - 1) * q).round()] ~/ 1000;
  final total = us.fold(0, (a, b) => a + b) ~/ 1000;
  return 'frames=${us.length} p50=${at(.5)} p95=${at(.95)} '
      'max=${sorted.last ~/ 1000} ms, total $total ms';
}

String _requests(FakeNetwork net) {
  final counts = <String, int>{};
  for (final r in net.requests) {
    final path = r.path
        .replaceFirst('/api/v1', '')
        .replaceAll(RegExp(r'[0-9a-f]{8}-[0-9a-f-]{27}'), ':id');
    final key = '${r.method} $path';
    counts[key] = (counts[key] ?? 0) + 1;
  }
  final entries = counts.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return '${net.requests.length} requests: '
      '${entries.take(8).map((e) => '${e.value}x ${e.key}').join(', ')}';
}

typedef _Screen = ({String name, Widget Function() build});

final List<_Screen> _screens = [
  (name: 'Home', build: () => const HouseholdHubScreen()),
  (name: 'Lists', build: () => const ListsScreen()),
  (
    name: 'List detail (300 lines)',
    build: () => const ListDetailScreen(
          listId: H.bigListId,
          initialListName: Household.listName,
        ),
  ),
  (name: 'Money (800 expenses)', build: () => const ExpensesScreen()),
  (name: 'Calendar', build: () => const CalendarScreen()),
];

void main() {
  setUp(OfflineApp.setUpPlatform);

  for (final screen in _screens) {
    for (final run in const ['small', 'two years, first open', 'two years']) {
      final scale = run != 'small';
      // The small household is the baseline; the two-year one opens twice
      // because the first open compiles the code for its rows (debug JIT),
      // so the second is what the data costs.
      final label = '${screen.name} $run';
      testWidgets('scale: $label opened cold', (tester) async {
        final queries = QueryCounter();
        final app = OfflineApp(
          server: scale ? ScaleServer() : null,
          queries: queries,
        );
        if (scale) await H.seed(app.db);
        app.net.link = const Healthy(latency: Duration(milliseconds: 300));
        app.connectivity.setOnline(true);
        queries.reset();
        final builds = BuildCounter()..start();
        final open = Stopwatch()..start();
        await app.open(tester, screen.build());
        open.stop();
        final first = await _frames(tester, 1);
        builds.stop();
        final firstSql = 'sql ${queries.statements.length} statements, '
            '${queries.rowsRead} rows, '
            '${queries.micros.values.fold(0, (a, b) => a + b) ~/ 1000} ms\n'
            '${queries.slowest(4)}';
        final opening = await _frames(tester, 190);
        // ignore: avoid_print
        print(
          'PERF scale $label: open ${open.elapsedMilliseconds} ms, '
          'first frame ${first.single ~/ 1000} ms, builds ${builds.total} '
          '(${builds.top(6)}); $firstSql\n  '
          'next 3 s: ${_frameLine(opening)}\n  ${_requests(app.net)}',
        );
        final scroll = find.byType(Scrollable);
        if (scroll.evaluate().isNotEmpty) {
          final times = <int>[];
          final scrollBuilds = BuildCounter()..start();
          for (var i = 0; i < 20; i++) {
            final watch = Stopwatch()..start();
            await tester.drag(
              scroll.first,
              const Offset(0, -300),
              warnIfMissed: false,
            );
            await tester.pump(const Duration(milliseconds: 16));
            times.add(watch.elapsedMicroseconds);
          }
          scrollBuilds.stop();
          // ignore: avoid_print
          print('PERF scale $label scroll 20 drags: ${_frameLine(times)}, '
              'builds ${scrollBuilds.total} (${scrollBuilds.top(5)})');
        }
        final expenses = await app.db.getExpensesByGroupOnce(H.groupId);
        // ignore: avoid_print
        print('PERF scale $label kept: ${expenses.length} expenses');
        await app.dispose(tester);
      });
    }
  }
}
