// Regression gate for grocery resolution on the shipped catalog.
//
// Runs the production resolver and typed-suggestion ranking against the real
// bundled reference database and embedder over test/fixtures/
// resolution_gold.jsonl (everyday shopping words in English and German,
// plurals, brands, typos, and lines that are not groceries at all) and
// test/fixtures/resolution_gold_intl.jsonl (German, Dutch, French and Spanish
// words and shorthand).
//
// It guards what a person notices: an item silently linked to the wrong
// product (confident-wrong), everyday words that never link (and so never
// feed restock, aisles or expense categories), and the first suggestion
// offered while typing. Set GOLD_REPORT=1 to print every line.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/canonical_display.dart';
import 'package:mitlist/services/household_prior_service.dart';
import 'package:mitlist/services/scan/canonical_link_service.dart';
import 'package:mitlist/services/scan/canonical_resolver_service.dart';
import 'package:mitlist/services/scan/dutch_item_names.dart';
import 'package:mitlist/services/scan/everyday_groceries.dart';
import 'package:mitlist/services/scan/grocery_suggestion_service.dart';
import 'package:mitlist/services/scan/static_embedding_service.dart';
import 'package:mitlist/services/words/word_layer.dart';
import 'package:mitlist/services/words/words.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/storage/grocery_reference_database.dart';

import '../support/grocery_seed_test_helper.dart';
import '../support/words.dart';

class _GoldEntry {
  _GoldEntry(this.text, this.accept, this.lang);
  final String text;
  final Set<String> accept;
  final String? lang;
  bool get isGrocery => accept.isNotEmpty;
}

List<_GoldEntry> _loadGold(String path) => File(path)
        .readAsLinesSync()
        .where((line) => line.trim().isNotEmpty && !line.startsWith('#'))
        .map((line) {
      final json = jsonDecode(line) as Map<String, dynamic>;
      return _GoldEntry(
        json['text'] as String,
        (json['accept'] as List).cast<String>().toSet(),
        json['lang'] as String?,
      );
    }).toList();

/// Each catalog item's words per language (its name and aliases, lower case)
/// from the shipped seed; the catalog has no Dutch names, the app adds its own.
final Map<String, Map<String, Set<String>>> _wordsByLang = () {
  if (kTinyWords) {
    return {
      for (final thing in Words.shipped.list.all)
        thing.id: {
          for (final lang in const ['de', 'fr', 'es', 'nl'])
            lang: {for (final name in thing.names(lang)) name.toLowerCase()},
        },
    };
  }
  final items = (jsonDecode(File('assets/grocery/seed.json').readAsStringSync())
      as Map)['items'] as List;
  return {
    for (final raw in items)
      (raw as Map)['id'] as String: {
        for (final lang in const ['de', 'fr', 'es', 'nl'])
          lang: {
            if (raw['name_$lang'] case final String name) name.toLowerCase(),
            for (final alias in (raw['aliases_$lang'] as List? ?? const []))
              (alias as String).toLowerCase(),
            if (lang == 'nl') ...[
              kDutchItemNames[raw['id']]?.toLowerCase() ?? '',
              for (final row in kEverydayGroceries)
                if (row.$1 == raw['id']) ...row.$6.toLowerCase().split('/'),
            ],
          },
      },
  };
}();

String _installReferenceDb() {
  final dir = Directory.systemTemp.createTempSync('gold-ref');
  final path = '${dir.path}/grocery_ref.sqlite';
  final gz = File('assets/grocery/grocery_ref.sqlite.gz').readAsBytesSync();
  File(path).writeAsBytesSync(gzip.decode(gz));
  return path;
}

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
            for (var i = 0; i < dim; i++) ((row as List)[i] as num) * scale,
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late CanonicalResolverService resolver;
  late GrocerySuggestionService suggestions;

  setUpAll(() {
    db = memoryDb();
    if (kTinyWords) {
      attachWords(db);
    } else {
      db.attachReference(GroceryReferenceDatabase.open(_installReferenceDb()));
    }
    final embedder = kTinyWords ? null : _realEmbedder();
    resolver =
        CanonicalResolverService(db, embedder: embedder, useEnsemble: true);
    suggestions = GrocerySuggestionService(
      db,
      prior: HouseholdPriorService(db),
      embedder: embedder,
    );
  });

  tearDownAll(() => db.close());

  Future<void> expectGold(
    String path, {
    required double minLinkRate,
    required double minTopSuggestionRate,
    required double maxUnrelatedRate,
    int maxNamedElsewhere = 1 << 30,
  }) async {
    final report = Platform.environment['GOLD_REPORT'] != null;
    var groceries = 0;
    var linked = 0;
    var topSuggestionRight = 0;
    final confidentWrong = <String>[];
    final linkedNonGrocery = <String>[];
    // Suggestions under the right one that have nothing to do with what was
    // typed: another kind of item (another catalog category than the wanted
    // one) whose name shares no word stem with the query ("hafermilch"
    // offering perch and children's punch).
    var shownUnderneath = 0;
    final unrelated = <String>[];
    // Lines named in another language than the row's: an item with a name
    // in the reader's language shown under another one, or a line under the
    // first with no name in it at all (French "lait d'avoine" offering Hay
    // Milk and Condensed Milk). Better a shorter list than English in it.
    var namedLines = 0;
    final namedElsewhere = <String>[];

    for (final entry in _loadGold(path)) {
      final result = await resolver.resolve(entry.text, 'gold-household');
      final linkedId = CanonicalLinkService.acceptedCanonicalId(result);
      // The reader speaks the language the row is in.
      setGroceryDisplayLang(entry.lang ?? 'en');
      final top = await suggestions.suggest(
        entry.text,
        'gold-household',
        suggestionContext: GrocerySuggestionContext.shoppingList,
        limit: 3,
      );
      final topId = top.isEmpty ? null : top.first.canonicalItemId;
      if (entry.lang case final lang? when lang != 'en') {
        for (final (i, s) in top.indexed) {
          final words = _wordsByLang[s.canonicalItemId]?[lang] ?? const {};
          // The first line may be the item itself, named as best it can be.
          if (words.isEmpty && i == 0) continue;
          namedLines++;
          if (!words.contains(s.name.toLowerCase())) {
            namedElsewhere.add('${entry.text} → ${s.name}');
          }
        }
      }
      if (entry.isGrocery && top.length > 1) {
        final wanted = await db.getCanonicalItemsByIds(entry.accept);
        final kinds = {for (final item in wanted) item.category};
        for (final s in top.skip(1)) {
          shownUnderneath++;
          if (entry.accept.contains(s.canonicalItemId) ||
              kinds.contains(s.category) ||
              _sharesStem(entry.text, s.name) ||
              // Rows without a language: German words, answered in English
              // ("zwiebeln" offers Red onions, "Rote Zwiebeln").
              (entry.lang == null &&
                  (_wordsByLang[s.canonicalItemId]?['de'] ?? const {})
                      .any((word) => _sharesStem(entry.text, word)))) {
            continue;
          }
          unrelated.add('${entry.text} → ${s.canonicalItemId}');
        }
      }

      if (entry.isGrocery) {
        groceries++;
        if (linkedId != null) {
          if (entry.accept.contains(linkedId)) {
            linked++;
          } else {
            confidentWrong.add('${entry.text} → $linkedId');
          }
        }
        if (topId != null && entry.accept.contains(topId)) {
          topSuggestionRight++;
        }
      } else if (linkedId != null) {
        linkedNonGrocery.add('${entry.text} → $linkedId');
      }
      if (report) {
        // ignore: avoid_print
        print('${linkedId == null ? '----' : 'LINK'} '
            '${entry.text.padRight(18)} ${result.score.toStringAsFixed(2)} '
            '${result.canonicalItemId} | top=$topId | want=${entry.accept}');
      }
    }

    final linkRate = linked / groceries;
    final topRate = topSuggestionRight / groceries;
    final unrelatedRate =
        shownUnderneath == 0 ? 0.0 : unrelated.length / shownUnderneath;
    if (report) {
      // ignore: avoid_print
      print('unrelated: ${unrelated.join(', ')}');
    }
    // ignore: avoid_print
    print('$path: $groceries groceries, linked ${(linkRate * 100).round()}%, '
        'top suggestion right ${(topRate * 100).round()}%, '
        'unrelated under it ${unrelated.length}/$shownUnderneath, '
        'confident-wrong ${confidentWrong.length}, '
        'non-grocery linked ${linkedNonGrocery.length}, '
        'named in another language ${namedElsewhere.length}/$namedLines lines');
    if (report) {
      // ignore: avoid_print
      print('named in another language: ${namedElsewhere.join(', ')}');
    }

    expect(confidentWrong, isEmpty,
        reason: 'an item silently linked to the wrong product');
    expect(linkedNonGrocery, isEmpty,
        reason: 'a line that is not groceries was linked');
    expect(linkRate, greaterThanOrEqualTo(minLinkRate));
    expect(topRate, greaterThanOrEqualTo(minTopSuggestionRate));
    expect(unrelatedRate, lessThanOrEqualTo(maxUnrelatedRate),
        reason: 'suggestions with nothing to do with the words: $unrelated');
    expect(namedElsewhere.length, lessThanOrEqualTo(maxNamedElsewhere),
        reason: 'lines named in another language: $namedElsewhere');
  }

  test('shipped catalog resolves everyday shopping words', () async {
    await expectGold(
      'test/fixtures/resolution_gold.jsonl',
      minLinkRate: kGoldMinLinkRate,
      minTopSuggestionRate: kGoldMinTopSuggestionRate,
      maxUnrelatedRate: kGoldMaxUnrelatedRate,
    );
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('shipped catalog resolves German, Dutch, French and Spanish words',
      () async {
    await expectGold(
      'test/fixtures/resolution_gold_intl.jsonl',
      minLinkRate: kIntlMinLinkRate,
      minTopSuggestionRate: kIntlMinTopSuggestionRate,
      maxUnrelatedRate: kIntlMaxUnrelatedRate,
      maxNamedElsewhere: kIntlMaxNamedElsewhere,
    );
  }, timeout: const Timeout(Duration(minutes: 5)));
}

/// Floors set from the measured result, a few points under it. Raise them
/// when the catalog or resolver improves; never lower them to pass.
const double kGoldMinLinkRate = 0.96; // measured 207/212 (97.6%)
const double kGoldMinTopSuggestionRate = 0.97; // measured 210/212 (99.1%)
const double kIntlMinLinkRate = 0.95; // measured 96% of 219 (plant milks added)
const double kIntlMinTopSuggestionRate = 0.96; // measured 97% of 219

/// Ceilings on the share of the second and third suggestions that have
/// nothing to do with the words typed (see expectGold). They only go down.
const double kGoldMaxUnrelatedRate = 0.05; // measured 15/302 (was 61/365)
const double kIntlMaxUnrelatedRate = 0.05; // measured 13/285 (was 28/297)

/// Ceiling on lines named in another language than the row's (a Dutch
/// "havermelk" shown as Hafermilch, French "lait d'avoine" offering Hay
/// Milk). Only goes down.
const int kIntlMaxNamedElsewhere = 0; // of 506 lines (was 1/518)

/// Whether two texts share a word stem: a word of one starts with the first
/// four letters of a word of the other, accents folded ("lait d'avoine" and
/// "Lait de soja", "hafermilch" and "Hafermilch für Kaffee"), or one ends a
/// word of the other, as German joins words ("spinat" and Tiefkühlspinat).
bool _sharesStem(String a, String b) {
  List<String> words(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[àáâä]'), 'a')
      .replaceAll(RegExp(r'[èéêë]'), 'e')
      .replaceAll(RegExp(r'[ìíîï]'), 'i')
      .replaceAll(RegExp(r'[òóôö]'), 'o')
      .replaceAll(RegExp(r'[ùúûü]'), 'u')
      .split(RegExp(r'[^a-zß]+'))
      .where((w) => w.length >= 4)
      .toList();
  final left = words(a), right = words(b);
  final stems = {for (final w in left) w.substring(0, 4)};
  return right.any((w) => stems.contains(w.substring(0, 4))) ||
      left.any((w) => right.any((v) => v.endsWith(w) || w.endsWith(v)));
}
