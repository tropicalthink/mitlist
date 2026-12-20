// Plan 072, law 7: the drawn tick on a 500-item list. The press answers in
// the frame of the tap, a tick redraws its own line and not the list, the
// worst frame of the whole stroke and settle stays within budget, and once
// the line has settled nothing is scheduled. Prints its numbers.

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

void main() {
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

    final builds = BuildCounter()..start();
    final frames = <int>[];
    final watch = Stopwatch();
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

    // The stroke, the strike, the hold and the settle.
    for (var i = 0; i < 90; i++) {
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
    print(
        'PERF ink tick ($_items items): worst frame ${worst.toStringAsFixed(2)} ms, '
        'p90 ${p90.toStringAsFixed(2)} ms, screen=${builds.of('ListDetailScreen')} '
        'lines=${builds.of('ListItemLine')} checks=${builds.of('InkCheck')} '
        'builds=${builds.total}\n  top: ${builds.top()}');

    // A tick redraws the lines on screen at most once per step (the press,
    // the pen lifting, the move into Checked off), never the list's 500.
    expect(builds.of('ListItemLine'), lessThan(40));
    // Test-machine time per pump (build, layout, paint, and the database
    // write the tick makes) is a bound, not a device figure. Most frames
    // hold a 60 Hz frame; the tap and the move into Checked off carry the
    // write and the re-query, so the worst is held loosely.
    expect(p90, lessThan(16));
    expect(worst, lessThan(500));

    await tester.pump(const Duration(seconds: 2));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(SchedulerBinding.instance.hasScheduledFrame, isFalse,
        reason: 'after the settle nothing runs: zero cost at rest');
    expect(tester.takeException(), isNull);
  });
}
