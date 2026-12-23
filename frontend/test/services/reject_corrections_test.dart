// "This is not that": a refused reading is not offered for that word again.
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/canonical_display.dart';
import 'package:mitlist/services/learning_service.dart';
import 'package:mitlist/services/scan/canonical_link_service.dart';
import 'package:mitlist/services/scan/canonical_resolver_service.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/memory_db.dart';
import '../support/words.dart';

void main() {
  const groupId = 'g1', userId = 'u1';
  late AppDatabase db;
  late LearningService memory;

  setUp(() {
    db = memoryDb();
    attachWords(db);
    setGroceryDisplayLang('en');
    memory = LearningService(db);
  });
  tearDown(() async {
    setGroceryDisplayLang(null);
    await db.close();
  });

  Future<ResolveResult> read(String word) =>
      CanonicalResolverService(db).resolve(word, groupId);

  test('a refused item is not offered for that word again', () async {
    expect((await read('melk')).canonicalItemId, 'milk');
    await memory.wordIsNot(
        groupId: groupId,
        userId: userId,
        word: 'melk',
        canonicalItemId: 'milk');

    final after = await read('melk');
    expect(after.canonicalItemId, isNot('milk'));
    expect([for (final a in after.alternatives) a.canonicalItemId],
        isNot(contains('milk')));
    expect(CanonicalLinkService.acceptedCanonicalId(after), isNull);
    // Only that word: the thing itself is still milk.
    expect((await read('Milch')).canonicalItemId, 'milk');
  });

  test('refusing one reading leaves the household\'s other one', () async {
    await memory.wordMeans(
        groupId: groupId,
        userId: userId,
        word: 'melk',
        canonicalItemId: 'oat_milk');
    await memory.wordIsNot(
        groupId: groupId,
        userId: userId,
        word: 'milch',
        canonicalItemId: 'milk');
    expect((await read('melk')).canonicalItemId, 'oat_milk');
  });

  test('wordIsNot stores raw text with resolver normalisation', () async {
    await memory.wordIsNot(groupId: groupId, userId: userId, word: 'Melk  ');
    final rows = await db.newestWordLesson(groupId: groupId, word: 'melk');
    expect(rows?.rawText, 'melk');
  });
}
