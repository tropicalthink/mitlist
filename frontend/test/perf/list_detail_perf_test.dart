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
import 'package:mitlist/services/scan/bundled_grocery_suggestion_service.dart';
import 'package:mitlist/services/scan/grocery_suggestion_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/animated_check_toggle.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fakes.dart';
import 'perf_probe.dart';

const _gid = '11111111-1111-1111-1111-111111111111';
const _lid = '22222222-2222-2222-2222-222222222222';

class _Remote extends FakeListService {
  @override
  Future<void> flushListNotifications(String listId) async {}
}

class _Bundled extends BundledGrocerySuggestionService {
  @override
  Future<List<GrocerySuggestion>> suggest(String query, {int limit = 8}) async {
    if (query.trim().isEmpty) return const [];
    return const [
      GrocerySuggestion(
          canonicalItemId: 'milk', name: 'Milk', category: 'Dairy', unit: 'l'),
    ];
  }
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
        bundledGrocerySuggestionServiceProvider.overrideWithValue(_Bundled()),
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
      await tester.tap(find.byType(AnimatedCheckToggle).at(3));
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
}
