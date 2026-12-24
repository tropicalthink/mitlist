import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/storage/app_database.dart';

import 'perf_probe.dart';

/// The thread tallies (plans/072) are redone on every list write, so their
/// query must stay cheap on a big household: 20 lists of 250 lines, a fifth
/// of them linked to one of 40 meals or 20 chores.
void main() {
  test('a household\'s link tallies read in a few milliseconds', () async {
    final db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    addTearDown(db.close);
    final at = DateTime.utc(2026);
    await db.upsertListsRows([
      for (var l = 0; l < 20; l++)
        ListsTableCompanion(
          id: drift.Value('l$l'),
          groupId: drift.Value(l < 18 ? 'g1' : 'g2'),
          name: drift.Value('List $l'),
          type: const drift.Value('shopping'),
          createdAt: drift.Value(at),
          updatedAt: drift.Value(at),
        ),
    ]);
    await db.batch((b) {
      for (var l = 0; l < 20; l++) {
        for (var i = 0; i < 250; i++) {
          final n = l * 250 + i;
          b.insert(
              db.listItemsTable,
              ListItemsTableCompanion(
                id: drift.Value('i$n'),
                listId: drift.Value('l$l'),
                name: drift.Value('Item $n'),
                quantity: const drift.Value(1),
                unit: const drift.Value(''),
                checked: drift.Value(n.isEven),
                position: drift.Value(i),
                forMealPlanId: drift.Value(n % 10 == 0 ? 'm${n % 40}' : null),
                forChoreId: drift.Value(n % 10 == 5 ? 'c${n % 20}' : null),
                createdAt: drift.Value(at),
                updatedAt: drift.Value(at),
              ));
        }
      }
    });

    final first = await db.watchListItemLinkTallies('g1').first;
    expect(first, isNotEmpty);
    final watch = Stopwatch()..start();
    const runs = 20;
    for (var r = 0; r < runs; r++) {
      await db.watchListItemLinkTallies('g1').first;
    }
    watch.stop();
    final each = watch.elapsedMicroseconds / runs / 1000;
    // ignore: avoid_print
    print('thread tallies: ${each.toStringAsFixed(2)} ms per read');
    expect(each, lessThan(25 * slowMachine));
  });
}
