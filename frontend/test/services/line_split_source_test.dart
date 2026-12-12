import 'package:drift/native.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/providers/list_provider.dart'
    show appDatabaseProvider, grocerySeedProvider;
import 'package:mitlist/services/line_split_source.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/utils/line_split.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Where splitting by item gets its defaults on the device: who put what on
// the household's lists, and the splits by item saved before.
void main() {
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    final now = DateTime.utc(2026, 12, 1).millisecondsSinceEpoch ~/ 1000;
    await db.customStatement(
        'INSERT INTO lists_table (id, group_id, name, type, created_at, updated_at) '
        "VALUES ('l1', 'g', 'Shopping', 'shopping', $now, $now), "
        "('l2', 'other', 'Theirs', 'shopping', $now, $now)");
    var n = 0;
    Future<void> item(String list, String name, String? by) =>
        db.customStatement(
            'INSERT INTO list_items_table (id, list_id, name, quantity, unit, '
            'checked, position, added_by, created_at, updated_at) '
            "VALUES ('i${n++}', ?, ?, 1, '', 0, 0, ?, $now, $now)",
            [list, name, by]);
    await item('l1', 'Oat milk', 'ana');
    await item('l1', 'oat milk', 'ana');
    await item('l1', 'Milk', 'mo');
    await item('l1', 'Bread', null);
    await item('l2', 'Oat milk', 'zed');
    container = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      // No catalog in this test: lines are known by their words.
      grocerySeedProvider.overrideWith((ref) async => throw StateError('none')),
    ]);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test('counts who put each thing on this household\'s lists', () async {
    final source = container.read(lineSplitSourceProvider);
    final defaults = await source.load('g', const [
      ExpenseLine('OAT MILK', 219),
      ExpenseLine('Bread', 149),
    ]);

    expect(defaults.keys, [
      ['oat milk'],
      ['bread'],
    ]);
    expect(defaults.evidence.addedBy['oat milk'], {'ana': 2});
    expect(defaults.evidence.addedBy['milk'], {'mo': 1});
    expect(defaults.evidence.addedBy.containsKey('bread'), isFalse);
  });

  test('a saved split by item is what the next receipt starts from', () async {
    final source = container.read(lineSplitSourceProvider);
    await source.remember('g', [
      ['oat milk'],
      ['bread'],
    ], [
      {'ana'},
      {'ana', 'mo'},
    ]);

    final defaults =
        await source.load('g', const [ExpenseLine('Oat milk', 219)]);
    expect(defaults.evidence.chosen['oat milk'], {'ana'});
    expect(defaults.knowsAnyOf(['ana', 'mo']), isTrue);
    expect(defaults.peopleFor(['ana', 'mo']), [
      {'ana'},
    ]);
    final elsewhere =
        await source.load('other', const [ExpenseLine('Oat milk', 219)]);
    expect(elsewhere.evidence.chosen, isEmpty);
  });
}
