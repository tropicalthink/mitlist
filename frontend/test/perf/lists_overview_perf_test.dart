// Runtime perf harness (plans/050, 055 last pass): what one list write costs
// the lists overview (its cards stay mounted under an open list).

import 'package:drift/drift.dart'
    show ApplyInterceptor, DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/screens/lists/lists_screen.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fakes.dart';
import 'perf_probe.dart';

const _gid = '11111111-1111-1111-1111-111111111111';

Future<void> _frames(WidgetTester tester, {int n = 60}) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  testWidgets('lists overview: rebuilds per list write', (tester) async {
    SharedPreferences.setMockInitialValues({'current_group_id': _gid});
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final queries = QueryCounter();
    final db = AppDatabase(DatabaseConnection(
      NativeDatabase.memory().interceptWith(queries),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    await db.upsertListsRows([
      for (var l = 0; l < 20; l++)
        ListsTableCompanion(
          id: Value('list-$l'),
          groupId: const Value(_gid),
          name: Value('List $l'),
          type: const Value('shopping'),
          itemCount: const Value(12),
          createdAt: Value(DateTime.utc(2026, 1, 1 + l)),
          updatedAt: Value(DateTime.utc(2026, 1, 1 + l)),
        ),
    ]);
    await db.upsertListItemsRows([
      for (var l = 0; l < 20; l++)
        for (var i = 0; i < 12; i++)
          ListItemsTableCompanion(
            id: Value('item-$l-$i'),
            listId: Value('list-$l'),
            name: Value('Thing $i'),
            quantity: const Value(1.0),
            unit: const Value(''),
            checked: const Value(false),
            position: Value(i),
            createdAt: Value(DateTime.utc(2026)),
            updatedAt: Value(DateTime.utc(2026)),
          ),
    ]);
    final group = Group(
      id: _gid,
      name: 'Home',
      description: '',
      memberCount: 2,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    final repo =
        ListRepository(db: db, remote: FakeListService(), autoSync: false);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authStateProvider.overrideWith((ref) => true),
        appDatabaseProvider.overrideWithValue(db),
        grocerySeedProvider.overrideWith((ref) async {}),
        groupServiceProviderAsync
            .overrideWith((ref) async => FakeGroupService()),
        cachedGroupsProvider.overrideWith((ref) async => [group]),
        listRepositoryProvider.overrideWith((ref) async => repo),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const ListsScreen(),
      ),
    ));
    await _frames(tester, n: 120);
    expect(find.text('List 19'), findsOneWidget);

    final builds = BuildCounter();
    Future<void> measure(String name, Future<void> Function() act) async {
      queries.reset();
      builds.start();
      await act();
      await _frames(tester);
      builds.stop();
      // ignore: avoid_print
      print('PERF lists $name: screen=${builds.of('ListsScreen')} '
          'cards=${builds.of('_ListCard')} builds=${builds.total} '
          'sql=${queries.statements.length}\n  top: ${builds.top()}\n'
          '${queries.top(6)}');
    }

    await measure('idle 1s', () async {});
    await measure('tick an item in one list', () async {
      await repo.updateItemOfflineFirst(
          'list-3', 'item-3-0', const UpdateListItemRequest(checked: true));
    });
    // Of twenty cards only the ticked list's: for its count, for the line that
    // left it and for the one that took its place.
    expect(builds.of('_ListCard'), lessThanOrEqualTo(3));
    await measure('add an item to one list', () async {
      await repo.createItemOfflineFirst(
          'list-3', const CreateListItemRequest(name: 'Eggs'));
    });
    await measure('unrelated outbox write', () async {
      await db.into(db.outboxOps).insert(OutboxOpsCompanion.insert(
          id: 'x1',
          type: 'createExpense',
          payloadJson: '{}',
          createdAt: DateTime.utc(2026)));
    });
  });
}
