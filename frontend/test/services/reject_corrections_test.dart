import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/learning_service.dart';
import 'package:mitlist/services/scan/resolution/calibrated_scorer.dart';
import 'package:mitlist/services/scan/resolution/ensemble_resolver.dart';
import 'package:mitlist/storage/app_database.dart';

AppDatabase _db() => AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );

void main() {
  const groupId = 'g1';
  const userId = 'u1';
  final now = DateTime(2024);

  late AppDatabase db;
  late LearningService memory;
  late CalibratedScorer scorer;

  Future<void> canonical({
    required String id,
    required String nameDe,
    String nameEn = '',
  }) {
    return db.upsertCanonicalItems([
      CanonicalItemsTableCompanion.insert(
        id: id,
        groupId: '__global__',
        nameDe: Value(nameDe),
        nameEn: Value(nameEn),
        isGlobal: const Value(true),
        version: const Value(0),
        createdAt: now,
        updatedAt: now,
      ),
    ]);
  }

  var aliasSeq = 0;
  Future<void> alias({
    required String canonicalItemId,
    required String aliasText,
  }) {
    return db.upsertItemAliases([
      ItemAliasesTableCompanion.insert(
        id: 'alias-${aliasSeq++}',
        groupId: '__global__',
        canonicalItemId: canonicalItemId,
        aliasText: aliasText,
        source: const Value('seed'),
        version: const Value(0),
        createdAt: now,
        updatedAt: now,
      ),
    ]);
  }

  setUp(() {
    db = _db();
    memory = LearningService(db);
    scorer = CalibratedScorer();
    aliasSeq = 0;
  });

  tearDown(() async {
    await db.close();
  });

  test('a refused item is not offered for that word again', () async {
    const itemA = 'item-a';
    await canonical(id: itemA, nameDe: 'Melk');
    await alias(canonicalItemId: itemA, aliasText: 'melk');

    final resolver = EnsembleResolver(db, scorer: scorer);
    final before = await resolver.resolve('melk', groupId);
    expect(before.canonicalItemId, equals(itemA));
    expect(before.score, greaterThanOrEqualTo(scorer.tauAuto));

    await memory.wordIsNot(
      groupId: groupId,
      userId: userId,
      word: 'melk',
      canonicalItemId: itemA,
    );

    final after = await resolver.resolve('melk', groupId);
    expect(after.canonicalItemId, equals(null));
  });

  test('reject for item A does not demote item B for the same text', () async {
    const itemA = 'item-a';
    const itemB = 'item-b';
    await canonical(id: itemA, nameDe: 'Other milk');
    await canonical(id: itemB, nameDe: 'Melk');
    await alias(canonicalItemId: itemA, aliasText: 'melk');
    await alias(canonicalItemId: itemB, aliasText: 'melk');

    await memory.wordIsNot(
      groupId: groupId,
      userId: userId,
      word: 'melk',
      canonicalItemId: itemA,
    );

    final resolver = EnsembleResolver(db, scorer: scorer);
    final result = await resolver.resolve('melk', groupId);

    expect(result.canonicalItemId, equals(itemB));
    expect(result.score, greaterThanOrEqualTo(scorer.tauAuto));
  });

  test('wordIsNot stores raw text with resolver normalisation', () async {
    await memory.wordIsNot(
      groupId: groupId,
      userId: userId,
      word: 'Melk  ',
    );

    final rows = await db.newestWordLesson(
      groupId: groupId,
      word: 'melk',
    );

    expect(rows?.rawText, equals('melk'));
    expect(rows?.kind, equals('reject'));
  });
}
