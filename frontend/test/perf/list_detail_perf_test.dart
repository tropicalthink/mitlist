// Runtime perf harness (plans/050, 055 last pass): what one interaction on
// the list detail costs in widget rebuilds and Drift statements. Prints its
// numbers; run with `flutter test test/perf/list_detail_perf_test.dart`.

import 'package:drift/drift.dart'
    show ApplyInterceptor, DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/providers/grocery_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/screens/lists/list_detail_screen.dart';
import 'package:mitlist/services/restock_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/moments/pieces/ink_check.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fakes.dart';
import 'perf_probe.dart';

const _gid = '11111111-1111-1111-1111-111111111111';
const _lid = '22222222-2222-2222-2222-222222222222';

class _Remote extends FakeListService {
  @override
  Future<void> flushListNotifications(String listId) async {}
}

Future<void> _seed(AppDatabase db, int count) async {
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
    for (var i = 0; i < count; i++)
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

Future<void> _frames(WidgetTester tester, {int n = 60}) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  testWidgets('list detail: rebuilds and statements per interaction',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final queries = QueryCounter();
    final db = AppDatabase(DatabaseConnection(
      NativeDatabase.memory().interceptWith(queries),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    await _seed(db, 40);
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
    await _frames(tester, n: 120);
    tester
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
        .removeCurrentSnackBar(reason: SnackBarClosedReason.remove);
    await _frames(tester);

    final builds = BuildCounter();
    Future<void> measure(String name, Future<void> Function() act,
        {int frames = 90}) async {
      queries.reset();
      builds.start();
      await act();
      await _frames(tester, n: frames);
      builds.stop();
      // ignore: avoid_print
      print('PERF list-detail $name: screen=${builds.of('ListDetailScreen')} '
          'lines=${builds.of('ListItemLine')} builds=${builds.total} '
          'sql=${queries.statements.length} (select=${queries.selects})\n'
          '  top: ${builds.top()}\n${queries.top()}');
    }

    await measure('idle 1.5s', () async {});
    await measure('tick one', () async {
      await tester.tap(find.byType(InkCheck).at(3));
    });
    final addLine = find.byKey(const ValueKey('list-add-line'));
    await tester.tap(addLine);
    await _frames(tester, n: 10);
    await measure('type one letter', () async {
      await tester.enterText(addLine, 'E');
    });
    await measure('type a second letter', () async {
      await tester.enterText(addLine, 'Eg');
    });
    await measure('add', () async {
      await tester.enterText(addLine, 'Eggs');
      await tester.testTextInput.receiveAction(TextInputAction.done);
    });
    await measure('undo', () async {
      await tester.tap(find.byKey(const ValueKey('list-undo')));
    });
    await measure('unrelated outbox write', () async {
      await db.into(db.outboxOps).insert(OutboxOpsCompanion.insert(
          id: 'x1',
          type: 'createExpense',
          payloadJson: '{}',
          createdAt: DateTime.utc(2026)));
    });
    // A queued write for something else changes nothing on these lines.
    expect(builds.of('ListItemLine'), 0);
    // ignore: avoid_print
    print(
        'PERF list-detail scans:\n${(await explainScans(db.executor, queries)).join('\n')}');
  });

  // An add goes to the end of the list, and the list jumps there. It used to
  // build every line on the way, a millisecond each: half a second for 500.
  testWidgets('an add on a 500-line list builds the lines it lands among',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final db = AppDatabase(DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    await _seed(db, 500);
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
    await _frames(tester, n: 120);
    tester
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
        .removeCurrentSnackBar(reason: SnackBarClosedReason.remove);
    await _frames(tester);
    expect(find.text('Item 0'), findsOneWidget);
    expect(find.text('Item 499'), findsNothing);

    final addLine = find.byKey(const ValueKey('list-add-line'));
    await tester.tap(addLine);
    await _frames(tester, n: 10);
    final builds = BuildCounter()..start();
    await tester.enterText(addLine, 'Eggs');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _frames(tester, n: 90);
    builds.stop();
    // ignore: avoid_print
    print('PERF list-detail add far: lines=${builds.of('ListItemLine')} '
        'builds=${builds.total}\n  top: ${builds.top()}');

    // The new line is on the screen, among its neighbours, and nothing
    // stands in for a line any more.
    expect(find.text('Eggs').hitTestable(), findsOneWidget);
    expect(find.text('Item 499').hitTestable(), findsOneWidget);
    expect(find.byKey(const ValueKey('passed-item-480')), findsNothing);
    expect(find.byWidgetPredicate((w) => '${w.key}'.contains('passed-')),
        findsNothing);
    expect(builds.of('ListItemLine'), lessThan(80),
        reason: 'the lines on the way were built');

    // The other way: adding what the first lines already hold jumps up to
    // that line, past the 470 between.
    builds.start();
    await tester.enterText(addLine, 'Item 3');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _frames(tester, n: 90);
    builds.stop();
    // ignore: avoid_print
    print('PERF list-detail jump up: lines=${builds.of('ListItemLine')} '
        'builds=${builds.total}\n  top: ${builds.top()}');
    expect(find.text('Item 3').hitTestable(), findsOneWidget);
    expect(find.text('Item 499'), findsNothing);
    expect(find.byWidgetPredicate((w) => '${w.key}'.contains('passed-')),
        findsNothing);
    expect(builds.of('ListItemLine'), lessThan(80),
        reason: 'the lines on the way were built');

    // Scrolled on from there, every line is a real one, in its order.
    await tester.drag(find.text('Item 3'), const Offset(0, 400));
    await _frames(tester, n: 30);
    expect(find.text('Item 0').hitTestable(), findsOneWidget);
    await tester.fling(find.text('Item 3'), const Offset(0, -3000), 6000);
    await _frames(tester, n: 200);
    expect(find.byWidgetPredicate((w) => '${w.key}'.contains('passed-')),
        findsNothing);
    expect(find.textContaining('Item ').hitTestable(), findsWidgets);
  });
}
