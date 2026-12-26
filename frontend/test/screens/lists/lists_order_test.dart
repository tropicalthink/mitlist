// A household that has used its lists for more than a year: the one in use
// comes first whenever it was made, what nobody uses stands aside, and a
// search looks through everything on every list.

import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/repositories/list_repository.dart';
import 'package:mitlist/screens/lists/lists_screen.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fakes.dart';

const _gid = '11111111-1111-1111-1111-111111111111';

DateTime _ago(int days) => DateTime.now().subtract(Duration(days: days));

ListItemsTableCompanion _line(String list, int i, String name, DateTime at) =>
    ListItemsTableCompanion(
      id: Value('$list-$i'),
      listId: Value(list),
      name: Value(name),
      quantity: const Value(1.0),
      unit: const Value(''),
      checked: const Value(false),
      position: Value(i),
      createdAt: Value(at),
      updatedAt: Value(at),
    );

/// The groceries list is the oldest and the one used today; twelve others
/// were made since and last used 10, 30, 50… days ago.
Future<AppDatabase> _open(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({'current_group_id': _gid});
  await tester.binding.setSurfaceSize(const Size(360, 780));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(),
      closeStreamsSynchronously: true));
  addTearDown(db.close);
  final lists = [
    ('groceries', 400, 0),
    for (var i = 0; i < 12; i++) ('trip $i', 10 + i * 20, 10 + i * 20),
  ];
  await db.upsertListsRows([
    for (final (name, made, _) in lists)
      ListsTableCompanion(
        id: Value(name),
        groupId: const Value(_gid),
        name: Value(name),
        type: const Value('shopping'),
        itemCount: const Value(6),
        createdAt: Value(_ago(made)),
        updatedAt: Value(_ago(made)),
      ),
  ]);
  await db.upsertListItemsRows([
    for (final (name, _, used) in lists)
      for (var i = 0; i < 6; i++)
        _line(name, i, i == 5 ? 'Tent pegs for $name' : 'Thing $i', _ago(used)),
  ]);
  final group = Group(
    id: _gid,
    name: 'Home',
    description: '',
    memberCount: 2,
    createdAt: DateTime.utc(2024),
    updatedAt: DateTime.utc(2024),
  );
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authStateProvider.overrideWith((ref) => true),
      appDatabaseProvider.overrideWithValue(db),
      grocerySeedProvider.overrideWith((ref) async {}),
      groupServiceProviderAsync.overrideWith((ref) async => FakeGroupService()),
      cachedGroupsProvider.overrideWith((ref) async => [group]),
      listRepositoryProvider.overrideWith((ref) async =>
          ListRepository(db: db, remote: FakeListService(), autoSync: false)),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const ListsScreen(),
    ),
  ));
  await _frames(tester);
  return db;
}

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  testWidgets('the list in use leads, and old ones fold away', (tester) async {
    await _open(tester);

    double top(String name) => tester.getTopLeft(find.text(name)).dy;
    expect(top('groceries'), lessThan(top('trip 0')));
    expect(find.text('trip 4'), findsOneWidget, reason: 'six always show');
    expect(find.text('trip 9'), findsNothing);

    final older = find.byKey(const ValueKey('lists-older'));
    await tester.ensureVisible(older);
    expect(find.text('7 older lists'), findsOneWidget);
    await tester.tap(older);
    await _frames(tester);
    expect(find.text('trip 9'), findsOneWidget);
  });

  testWidgets('a list that somebody uses meanwhile does not move the cards',
      (tester) async {
    final db = await _open(tester);
    final before = tester.getTopLeft(find.text('trip 1'));

    await db.upsertListItemsRows([_line('trip 1', 9, 'Stove', DateTime.now())]);
    await _frames(tester);

    expect(tester.getTopLeft(find.text('trip 1')), before);
  });

  testWidgets('a search finds a thing on a list and shows it', (tester) async {
    await _open(tester);
    await tester.tap(find.byTooltip('Search'));
    await _frames(tester);
    await tester.enterText(find.byType(TextField), 'pegs for trip 11');
    await _frames(tester);

    // Folded away and below the card's first lines, found all the same.
    expect(find.text('trip 11'), findsOneWidget);
    expect(find.text('Tent pegs for trip 11'), findsOneWidget);
    expect(find.text('groceries'), findsNothing);
  });
}
