import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/scan/resolution/calibrated_scorer.dart';
import 'package:mitlist/services/scan/resolution/ensemble_resolver.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/grocery_seed_test_helper.dart';

void main() {
  const groupId = 'g1';
  final now = DateTime(2024);
  late AppDatabase db;
  late CalibratedScorer scorer;
  var aliasSeq = 0;

  Future<void> canonical(
    String id, {
    String de = '',
    String en = '',
    String fr = '',
    String es = '',
  }) =>
      db.upsertCanonicalItems([
        CanonicalItemsTableCompanion.insert(
          id: id,
          groupId: '__global__',
          nameDe: Value(de),
          nameEn: Value(en),
          nameFr: Value(fr),
          nameEs: Value(es),
          isGlobal: const Value(true),
          version: const Value(0),
          createdAt: now,
          updatedAt: now,
        ),
      ]);

  Future<void> alias(String canonicalItemId, String text,
          {String group = '__global__'}) =>
      db.upsertItemAliases([
        ItemAliasesTableCompanion.insert(
          id: 'alias-${aliasSeq++}',
          groupId: group,
          canonicalItemId: canonicalItemId,
          aliasText: text,
          source: Value(group == '__global__' ? 'seed' : 'correction'),
          version: const Value(0),
          createdAt: now,
          updatedAt: now,
        ),
      ]);

  setUp(() {
    db = memoryDb();
    scorer = CalibratedScorer();
    aliasSeq = 0;
  });

  tearDown(() => db.close());

  test('a French or Spanish name links to its own item, not its variants',
      () async {
    await canonical('milk', de: 'Milch', en: 'Milk', fr: 'Lait', es: 'Leche');
    await canonical('oat_milk',
        de: 'Hafermilch', en: 'Oat milk', es: 'Bebida de avena');
    await canonical('whole_milk',
        de: 'Vollmilch', en: 'Whole milk', es: 'Leche entera');
    for (final id in ['milk', 'oat_milk', 'whole_milk']) {
      await alias(id, 'leche');
    }

    final result =
        await EnsembleResolver(db, scorer: scorer).resolve('leche', groupId);

    expect(result.canonicalItemId, 'milk');
    expect(result.score, greaterThanOrEqualTo(scorer.tauAuto));
  });
}
