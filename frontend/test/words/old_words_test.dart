import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/canonical_display.dart';
import 'package:mitlist/services/household_prior_service.dart';
import 'package:mitlist/services/scan/bundled_grocery_suggestion_service.dart';
import 'package:mitlist/services/scan/canonical_link_service.dart';
import 'package:mitlist/services/scan/canonical_resolver_service.dart';
import 'package:mitlist/services/scan/everyday_groceries.dart';
import 'package:mitlist/services/scan/grocery_suggestion_service.dart';
import 'package:mitlist/services/scan/household_suggestion_engine.dart';
import 'package:mitlist/services/scan/static_embedding_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/storage/grocery_reference_database.dart';
import 'package:mitlist/utils/item_glyph.dart';

import '../support/grocery_seed_test_helper.dart';
import 'bar.dart';

StaticEmbeddingService _realEmbedder() {
  final vocab =
      jsonDecode(File('assets/grocery/embedder_vocab.json').readAsStringSync())
          as Map<String, dynamic>;
  final catalog =
      jsonDecode(File('assets/grocery/catalog_vectors.json').readAsStringSync())
          as Map<String, dynamic>;
  List<Float32List> dequantise(List rows, int dim, double scale) => [
        for (final row in rows)
          Float32List.fromList([
            for (var i = 0; i < dim; i++) ((row as List)[i] as num) * scale
          ]),
      ];
  return StaticEmbeddingService()
    ..seedForTest(
      vocab: (vocab['vocab'] as List).cast<String>(),
      vocabVectors: dequantise(vocab['vectors_int8'] as List,
          vocab['dim'] as int, (vocab['scale'] as num).toDouble()),
      itemIds: (catalog['item_ids'] as List).cast<String>(),
      catalogVectors: dequantise(catalog['vectors_int8'] as List,
          catalog['dim'] as int, (catalog['scale'] as num).toDouble()),
    );
}

class OldWords implements BarSubject {
  OldWords(this.db)
      : resolver = CanonicalResolverService(db,
            embedder: _embedder, useEnsemble: true),
        catalog = GrocerySuggestionService(db,
            prior: HouseholdPriorService(db), embedder: _embedder);
  static final _embedder = _realEmbedder();
  final AppDatabase db;
  final CanonicalResolverService resolver;
  final GrocerySuggestionService catalog;
  final bundled = BundledGrocerySuggestionService();
  String lang = 'en';
  final spent = <int>[];

  @override
  Future<void> read(String l) async {
    lang = l;
    setGroceryDisplayLang(l);
  }

  static final Map<String, List<String>> _everyEn = () {
    final m = <String, List<String>>{};
    for (final (id, en, _, _, _, _) in kEverydayGroceries) {
      if (id.isNotEmpty) (m[id] ??= []).addAll(en.split('/'));
    }
    return m;
  }();

  Future<BarItem?> item(String? id, [String shown = '']) async {
    if (id == null)
      return (
        id: shown,
        en: [
          for (final (_, en, de, fr, es, nl) in kEverydayGroceries)
            if ([en, de, fr, es, nl].any((n) => n.split('/').contains(shown)))
              ...en.split('/'),
        ],
        own: [shown]
      );
    final rows = await db.getCanonicalItemsByIds([id]);
    if (rows.isEmpty) return null;
    final r = rows.single;
    return (
      id: id,
      en: [r.nameEn, ...?_everyEn[id]],
      own: [
        canonicalDisplayName(r),
        if (shown.isNotEmpty) shown,
        everydayName(id, lang) ?? ''
      ].where((n) => n.isNotEmpty),
    );
  }

  @override
  Future<BarAnswer> answer(String text) async {
    final r = await resolver.resolve(text, 'bar');
    final id = CanonicalLinkService.acceptedCanonicalId(r);
    final link = id == null ? null : await item(id);
    final category = id == null
        ? null
        : (await db.getCanonicalItemsByIds([id])).single.category;
    final glyph =
        itemGlyphFor(canonicalItemId: id, name: text, category: category ?? '');
    return BarAnswer(
      link: link,
      category: category,
      picture: glyph?.glyph.emoji,
      kindPicture: glyph?.match == ItemGlyphMatch.category,
    );
  }

  @override
  Future<List<BarItem>> suggest(String typed) async {
    final watch = Stopwatch()..start();
    final engine = HouseholdSuggestionEngine()
      ..beginQuery(typed)
      ..setEveryday(everydayGroceries(typed, lang: lang))
      ..setGrocerySuggestions(
          HouseholdSuggestionSource.bundled, await bundled.suggest(typed))
      ..setGrocerySuggestions(
          HouseholdSuggestionSource.catalog,
          await catalog.suggest(typed, kGlobalGroupId,
              suggestionContext: GrocerySuggestionContext.shoppingList));
    spent.add(watch.elapsedMicroseconds);
    return [
      for (final s in engine.suggestions.take(4))
        if (await item(s.canonicalItemId, s.name) case final i?) i,
    ];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('the old word layer on the bar', () async {
    final db = memoryDb();
    final dir = Directory.systemTemp.createTempSync('old-words');
    File('${dir.path}/ref.sqlite').writeAsBytesSync(gzip.decode(
        File('assets/grocery/grocery_ref.sqlite.gz').readAsBytesSync()));
    db.attachReference(GroceryReferenceDatabase.open('${dir.path}/ref.sqlite'));
    final seed =
        (jsonDecode(File('assets/grocery/seed.json').readAsStringSync())
            as Map)['items'] as List;
    final known = <String>{
      for (final i in seed.cast<Map<String, dynamic>>())
        for (final l in const ['en', 'de', 'fr', 'es', 'nl']) ...[
          foldItemWords('${i['name_$l'] ?? ''}'),
          for (final a in i['aliases_$l'] as List? ?? const [])
            foldItemWords('$a'),
        ],
    };
    final trained = File('test/words/trained_words.txt');
    final seen =
        trained.existsSync() ? trained.readAsLinesSync().toSet() : known;
    final old = OldWords(db);
    for (final half in ['tune', 'holdout']) {
      final r = await runBar(old, loadBar(half),
          known: (t) => seen.contains(foldItemWords(t)));
      r.report('OLD $half');
      if (half == 'tune')
        print(r.misses
            .take(int.parse(Platform.environment['BAR_MISSES'] ?? '0'))
            .join('\n'));
    }
    old.spent.sort();
    print(
        'suggest median ${old.spent[old.spent.length ~/ 2]} us, p95 ${old.spent[old.spent.length * 95 ~/ 100]} us');
    await db.close();
  }, timeout: const Timeout(Duration(minutes: 30)));
}
