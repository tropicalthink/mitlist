// Plan 072, law 7: the drawn tick on a 500-item list. The press answers in
// the frame of the tap, a tick redraws its own line and not the list (also
// when it moves into Checked off: the lines below keep their places), the
// worst frame of the whole stroke and settle stays within budget, and once
// the line has settled nothing is scheduled. Prints its numbers.
//
// A frame here is the binding's drawFrame: build, layout, paint. The
// database work a tick starts runs between frames in a test (an in-memory
// database on this isolate); in the app it runs on Drift's own isolate, so
// it is reported (as each pump's whole time) but not held to the frame
// budget. tool/tick_bench.dart measures the same tick on a profile build.

import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/moments/pieces/ink_check.dart';
import 'package:mitlist/providers/grocery_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/screens/lists/list_detail_screen.dart';
import 'package:mitlist/services/restock_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fakes.dart';
import 'perf_probe.dart';

const _gid = '11111111-1111-1111-1111-111111111111';
const _lid = '22222222-2222-2222-2222-222222222222';
const _items = 500;

class _Remote extends FakeListService {
  @override
  Future<void> flushListNotifications(String listId) async {}
}

Future<void> _seed(AppDatabase db) async {
  await db.upsertListsRows([
    ListsTableCompanion(
      id: const Value(_lid),
      groupId: const Value(_gid),
      name: const Value('Groceries'),
      type: const Value('shopping'),
      createdAt: Value(DateTime.utc(2026)),
      updatedAt: Value(DateTime.utc(2026)),
    ),
  ]);
  await db.upsertListItemsRows([
    for (var i = 0; i < _items; i++)
      ListItemsTableCompanion(
        id: Value('item-$i'),
        listId: const Value(_lid),
        name: Value('Item $i'),
        quantity: const Value(1.0),
        unit: const Value(''),
        checked: const Value(false),
        position: Value(i),
        createdAt: Value(DateTime.utc(2026)),
        updatedAt: Value(DateTime.utc(2026)),
      ),
  ]);
}

/// Times each drawFrame (build, layout, paint) while [recording].
class _FrameClock extends AutomatedTestWidgetsFlutterBinding {
  bool recording = false;
  final List<int> frames = [];

  @override
  void drawFrame() {
    if (!recording) return super.drawFrame();
    final watch = Stopwatch()..start();
    super.drawFrame();
    frames.add(watch.elapsedMicroseconds);
  }
}

void main() {
  final clock = _FrameClock();

  testWidgets(
      'the drawn tick on a 500-item list stays within the frame '
      'budget and costs nothing at rest', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final db = AppDatabase(DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    await _seed(db);
    final remote = _Remote();
    final repo = ListRepository(db: db, remote: remote, autoSync: false);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        grocerySeedProvider.overrideWith((ref) async {}),
        listServiceProviderAsync.overrideWith((ref) async => remote),
        listRepositoryProvider.overrideWith((ref) async => repo),
        cachedGroupsProvider.overrideWith((ref) async => const []),
        runningLowProvider
            .overrideWith((ref, id) async => const <RestockSuggestion>[]),
      ],
      child: MaterialApp(
        theme: MitlistTheme.light,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home:
            const ListDetailScreen(listId: _lid, initialListName: 'Groceries'),
      ),
    ));
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    tester
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
        .removeCurrentSnackBar(reason: SnackBarClosedReason.remove);
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(SchedulerBinding.instance.hasScheduledFrame, isFalse,
        reason: 'the list at rest schedules nothing');

    // A first tick warms what a run does once (the pen's strokes, the wet
    // ink's shader), as the app does when the first screen is idle.
    await tester.tap(find.byType(InkCheck).at(1));
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }

    final builds = BuildCounter()..start();
    final frames = <int>[];
    final watch = Stopwatch();
    clock
      ..frames.clear()
      ..recording = true;
    final box = find.byType(InkCheck).at(2);
    final pressed = tester.widget<InkCheck>(box);
    expect(pressed.value, isFalse);

    await tester.tap(box);
    watch.start();
    await tester.pump();
    frames.add(watch.elapsedMicroseconds);
    // The press answers in the frame of the tap: the box sinks.
    final sinks = find.descendant(
        of: find.byType(InkCheck).at(2), matching: find.byType(Transform));
    expect(sinks, findsWidgets, reason: 'the press shows in the first frame');

    // The stroke, the strike, the quiet moment and the settle.
    for (var i = 0; i < 130; i++) {
      watch
        ..reset()
        ..start();
      await tester.pump(const Duration(milliseconds: 16));
      frames.add(watch.elapsedMicroseconds);
    }
    builds.stop();
    clock.recording = false;
    final drawn = List<int>.of(clock.frames)..sort();
    frames.sort();
    double ms(int us) => us / 1000;
    final worst = ms(drawn.last);
    final p90 = ms(drawn[(drawn.length * 0.9).floor()]);
    // ignore: avoid_print
    print(
        'PERF ink tick ($_items items): worst frame ${worst.toStringAsFixed(2)} ms, '
        'p90 ${p90.toStringAsFixed(2)} ms over ${drawn.length} frames; '
        'whole pump (with the database) worst ${ms(frames.last).toStringAsFixed(2)} ms, '
        'p90 ${ms(frames[(frames.length * 0.9).floor()]).toStringAsFixed(2)} ms; '
        'screen=${builds.of('ListDetailScreen')} '
        'lines=${builds.of('ListItemLine')} checks=${builds.of('InkCheck')} '
        'builds=${builds.total}\n  top: ${builds.top()}');

    // The move into Checked off took place within the frames above.
    expect(
        find.byWidgetPredicate((w) => w is InkCheck && w.value), findsNothing,
        reason: 'the ticked line has left the open lines');
    // A tick redraws its own line a few times (the press, the pen lifting,
    // the move into Checked off), never the lines around it.
    expect(builds.of('ListItemLine'), lessThan(12));
    // Debug-mode time on the test machine, not a device figure: a frame
    // that builds the screen again (the press, the move into Checked off)
    // is the worst.
    expect(p90, lessThan(10 * slowMachine));
    // One frame can stall for anything on a machine shared with other
    // builds (577 ms was measured there beside a p90 of 41): the worst
    // frame is held only where the test has the machine to itself.
    if (slowMachine == 1) expect(worst, lessThan(60));

    await tester.pump(const Duration(seconds: 2));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(SchedulerBinding.instance.hasScheduledFrame, isFalse,
        reason: 'after the settle nothing runs: zero cost at rest');
    expect(tester.takeException(), isNull);
  });
}
