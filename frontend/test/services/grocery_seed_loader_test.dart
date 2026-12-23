import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/grocery_seed_loader.dart';
import 'package:mitlist/services/grocery_web_seed.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/grocery_seed_test_helper.dart' show memoryDb;

/// The files as they are on disk; counts what was read.
class _Files extends CachingAssetBundle {
  _Files([this.files = const {}]);

  final Map<String, String> files;
  final read = <String>[];

  @override
  Future<ByteData> load(String key) async {
    read.add(key);
    final text = files[key];
    final bytes =
        text != null ? utf8.encode(text) : File(key).readAsBytesSync();
    return ByteData.sublistView(Uint8List.fromList(bytes));
  }
}

Map<String, dynamic> _json(String name) =>
    jsonDecode(File('assets/grocery/$name').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const seedFile = 'assets/grocery/seed_web.txt';
  const versionFile = 'assets/grocery/seed_web.version.json';

  test('the shipped file is what the sources make', () {
    final built = buildWebSeed(
      seed: _json('seed.json'),
      offAliases: _json('off_aliases.json'),
      storeAisles: _json('store_aisles.json'),
    );
    const stale = 'run: dart run tool/build_web_seed.dart';
    expect(File(seedFile).readAsStringSync() == built.text, isTrue,
        reason: stale);
    expect(_json('seed_web.version.json')['version'], built.version,
        reason: stale);
  });

  test('a browser gets the whole catalogue, and asks once', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final files = _Files();
    final loader = GrocerySeedLoader(db, bundle: files);
    expect(await loader.isLoaded(), isFalse);
    await loader.loadIfNeeded();
    expect(await loader.isLoaded(), isTrue);

    final items = (_json('seed.json')['items'] as List).cast<Map>();
    final rows = await db.select(db.canonicalItemsTable).get();
    expect(rows, hasLength(items.length));
    final milk = rows.singleWhere((r) => r.id == 'milk');
    expect(milk.nameDe, 'Milch');
    expect(
        milk.category, items.firstWhere((i) => i['id'] == 'milk')['category']);
    expect(milk.isGlobal, isTrue);
    expect(
        milk.createdAt.difference(DateTime.now()).inMinutes.abs(), lessThan(5));

    Future<String?> named(String text) async =>
        (await db.findAlias(groupId: kGlobalGroupId, aliasText: text))
            ?.canonicalItemId;
    expect(await named('zitronen'), 'lemon');
    // Dutch has no name column of its own, only aliases.
    expect(await named('citroenen'), 'lemon');
    expect(await named('bovetti'), 'chocolate_hazelnut_spread');

    final aisles = (_json('store_aisles.json')['aisles'] as List).cast<Map>();
    final placed = await db.select(db.storeAislesTable).get();
    expect(placed, hasLength(aisles.length));
    expect({for (final r in placed) r.confidence},
        {for (final a in aisles) (a['confidence'] as num).toDouble()});

    files.read.clear();
    await loader.loadIfNeeded();
    expect(files.read, isNot(contains(seedFile)));
  });

  test('a new catalogue replaces the old one and leaves the household alone',
      () async {
    final db = memoryDb();
    addTearDown(db.close);
    final now = DateTime(2026);
    await db.upsertCanonicalItems([
      for (final (id, group) in [('old', kGlobalGroupId), ('ours', 'home')])
        CanonicalItemsTableCompanion.insert(
            id: id, groupId: group, createdAt: now, updatedAt: now),
    ]);
    await db.upsertItemAliases([
      for (final group in [kGlobalGroupId, 'home'])
        ItemAliasesTableCompanion.insert(
            id: 'alias-$group',
            groupId: group,
            canonicalItemId: 'old',
            aliasText: 'fassi',
            createdAt: now,
            updatedAt: now),
    ]);
    // What an earlier version left behind.
    await db.createAliasFts();

    final small = buildWebSeed(
      seed: {
        'items': [
          {
            'id': 'milk',
            'name_en': 'Milk  ',
            'aliases_nl': ['Melk']
          },
        ],
      },
      offAliases: {'items': <String, dynamic>{}},
      storeAisles: {'aisles': <dynamic>[]},
    );
    await GrocerySeedLoader(db,
        bundle: _Files({
          seedFile: small.text,
          versionFile: '{"version": ${small.version}}',
        })).loadIfNeeded();

    expect(
        {for (final r in await db.select(db.canonicalItemsTable).get()) r.id},
        {'milk', 'ours'});
    final aliases = await db.select(db.itemAliasesTable).get();
    expect({
      for (final a in aliases) (a.groupId, a.aliasText, a.lang)
    }, {
      ('home', 'fassi', 'und'),
      (kGlobalGroupId, 'milk', 'en'),
      (kGlobalGroupId, 'melk', 'nl'),
    });
  });
}
