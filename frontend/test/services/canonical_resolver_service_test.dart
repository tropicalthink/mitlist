// What a line links to: what the household said, what it buys, then the word
// list; and when nothing does.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/canonical_display.dart';
import 'package:mitlist/services/learning_service.dart';
import 'package:mitlist/services/scan/canonical_link_service.dart';
import 'package:mitlist/services/scan/canonical_resolver_service.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/memory_db.dart';
import '../support/words.dart';

const _home = 'home';

void main() {
  late AppDatabase db;
  late CanonicalResolverService resolver;

  setUp(() {
    db = memoryDb();
    attachWords(db);
    setGroceryDisplayLang('en');
    resolver = CanonicalResolverService(db);
  });
  tearDown(() async {
    setGroceryDisplayLang(null);
    await db.close();
  });

  Future<String?> link(String line, [String home = _home]) async =>
      CanonicalLinkService.acceptedCanonicalId(
          await resolver.resolve(line, home));

  Future<void> theirs(String id, String name) async {
    final now = DateTime(2026);
    await db.upsertCanonicalItems([
      CanonicalItemsTableCompanion.insert(
        id: id,
        groupId: _home,
        nameEn: Value(name),
        createdAt: now,
        updatedAt: now,
      ),
    ]);
  }

  Future<void> bought(String id, {int times = 1}) async {
    for (var i = 0; i < times; i++) {
      await db.insertPurchaseHistory(PurchaseHistoryTableCompanion.insert(
        id: '$id-$i',
        groupId: _home,
        canonicalItemId: Value(id),
        purchasedAt: DateTime.now().subtract(Duration(days: 7 * i)),
      ));
    }
  }

  test('a name links in any language, whole or with a slip', () async {
    for (final (line, id) in [
      ('milk', 'milk'), ('Milch', 'milk'), ('lait', 'milk'), //
      ('leche', 'milk'), ('melk', 'milk'), ('Rosinen', 'raisins'),
      ('brocoli', 'broccoli'), ('2x Tomatoes', 'tomato'),
    ]) {
      expect(await link(line), id, reason: line);
    }
  });

  test('a word it does not know links to nothing, not to a neighbour',
      () async {
    for (final line in [
      'Kuchen backen', 'xyznothing', 'call the plumber', '', '   ', //
      'nap', 'pb',
    ]) {
      expect(await link(line), isNull, reason: line);
    }
  });

  test('what the household said wins over the list, in that household only',
      () async {
    await LearningService(db).wordMeans(
        groupId: _home,
        userId: 'u',
        word: 'Melk ',
        canonicalItemId: 'oat_milk');
    final found = await resolver.resolve('melk', _home);
    expect(found.canonicalItemId, 'oat_milk');
    expect(found.taught, isTrue);
    expect(await link('melk', 'next door'), 'milk');
  });

  test('a thing of their own links by its name, or a slip in it once bought',
      () async {
    await theirs('own', 'Zanzibar spice');
    await bought('own', times: 2);
    resolver = CanonicalResolverService(db);
    expect(await link('zanzibar spice'), 'own');
    expect(await link('zanzibar spize'), 'own');
    expect(await link('zanzibar spice', 'next door'), isNull);
  });

  test('a beginning links to what the household keeps buying, not otherwise',
      () async {
    expect(await link('ric'), isNull);
    await bought('rice', times: 2);
    resolver = CanonicalResolverService(db);
    expect(await link('ric'), 'rice');
    expect(await link('ric', 'next door'), isNull);
  });

  test('shorthand, a figure for a letter, and the kind named beside the thing',
      () async {
    for (final (line, id) in [
      ('mlch', 'milk'), ('spnt', 'spinach'), ('M1lk', 'milk'), //
      ('T0mate', 'tomato'), ('jogh natur', 'plain_yogurt'),
      ('aepfl', 'apple'), ('Zwiebl', 'onion'), ('gouda kase', 'gouda'),
    ]) {
      expect(await link(line), id, reason: line);
    }
    // Not where it could be two things, or only looks like it.
    for (final line in ['prn', 'Filter 3', '7up 3', 'B12']) {
      expect(await link(line), isNull, reason: line);
    }
  });

  test(
      'the word that was written stays, in its language; the link is the thing',
      () async {
    for (final (line, name) in [
      ('Käse', 'Käse'), ('Rhabarber', 'Rhabarber'), ('Eis', 'Eis'), //
      ('lait', 'Lait'), ('milk', 'Milk'), ('carrot', 'Carrot'),
      ('cherry tomaten', 'Cherry tomaten'),
      ('organic carrots', 'Organic carrots'),
      // Only a slip in the spelling is put right, in the same language.
      ('Kase', 'Käse'), ('Rabarber', 'Rabarber'), ('Tomatn', 'Tomaten'),
      ('M1lk', 'Milk'), ('brocolli', 'Broccoli'), ('Zwiebln', 'Zwiebeln'),
    ]) {
      final found = await resolver.resolve(line, _home);
      expect(CanonicalLinkService.acceptedCanonicalId(found), isNotNull,
          reason: line);
      expect(found.displayName, name, reason: line);
    }
  });

  test('what is offered speaks the language of the line, or of the paper',
      () async {
    List<String> offered(ResolveResult found) =>
        [for (final other in found.alternatives) other.displayName];
    expect(offered(await resolver.resolve('Limette', _home)),
        isNot(contains('Lime juice')));
    final paper = (await resolver.prepareContext(_home))
        .forLines(['Käse', 'Brot', 'Tee', 'Schnuffelwutz']);
    expect(paper.lang, 'de');
    for (final line in ['Limette', 'Kräuter saft f. Oma']) {
      final found = await resolver.resolve(line, _home, context: paper);
      final german = {
        for (final thing in shippedWords().list.all) ...thing.names('de'),
      }.map((name) => name.toLowerCase());
      for (final other in offered(found)) {
        expect(german, contains(other.toLowerCase()), reason: line);
      }
    }
    expect(offered(await resolver.resolve('Limette', _home, context: paper)),
        contains('Limettensaft'));
  });

  test('a word read wrong once is the thing it was; one of their own stays',
      () async {
    final learning = LearningService(db);
    await learning.wordMeans(
        groupId: _home, userId: 'u', word: 'schmutz', canonicalItemId: 'milk');
    expect((await resolver.resolve('Schmutz', _home)).displayName, 'Milk');
    final now = DateTime(2026);
    await db.into(db.listsTable).insert(ListsTableCompanion.insert(
        id: 'l',
        groupId: _home,
        name: 'L',
        type: 'shopping',
        createdAt: now,
        updatedAt: now));
    await db.into(db.listItemsTable).insert(ListItemsTableCompanion.insert(
        id: 'i',
        listId: 'l',
        name: 'schmutz',
        quantity: 1,
        unit: '',
        checked: false,
        position: 0,
        createdAt: now,
        updatedAt: now));
    final own = await resolver.resolve('Schmutz', _home);
    expect((own.canonicalItemId, own.displayName), ('milk', 'Schmutz'));
  });

  test('what the household buys is read once for a batch', () async {
    await bought('eggs', times: 2);
    await bought('milk');
    final context = await resolver.prepareContext(_home);
    expect(context.purchaseCounts, {'eggs': 2, 'milk': 1});
    expect(
        (await resolver.resolve('butter', _home, context: context))
            .canonicalItemId,
        (await resolver.resolve('butter', _home)).canonicalItemId);
  });
}
