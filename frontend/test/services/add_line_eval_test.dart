// How well the add line reads what people type, measured over shopping trips in
// the app's five languages (test/fixtures/add_line_*.jsonl): how many keys and
// taps one thing costs, whether amounts and lists are read right, and whether
// a thing already on the list is recognised.
//
// Each fixture has tune rows (look at them, fix what they show) and holdout
// rows, written before any tuning: their misses are counted, never listed, so
// nobody tunes on them. The floors only go up.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/services/canonical_display.dart';
import 'package:mitlist/services/household_prior_service.dart';
import 'package:mitlist/services/scan/bundled_grocery_suggestion_service.dart';
import 'package:mitlist/services/scan/dutch_item_names.dart';
import 'package:mitlist/services/scan/everyday_groceries.dart';
import 'package:mitlist/services/scan/grocery_suggestion_service.dart';
import 'package:mitlist/services/scan/household_suggestion_engine.dart';
import 'package:mitlist/services/words/word_layer.dart';
import 'package:mitlist/services/words/word_list.dart';
import 'package:mitlist/services/words/words.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/utils/item_glyph.dart' show foldItemWords;
import 'package:mitlist/utils/list_composer_parser.dart';
import 'package:mitlist/utils/list_line_match.dart';

import '../support/grocery_seed_test_helper.dart';
import '../support/words.dart';

typedef Row = Map<String, dynamic>;

List<Row> _rows(String name) => [
      for (final line in File('test/fixtures/$name').readAsLinesSync())
        if (line.trim().isNotEmpty) jsonDecode(line) as Row,
    ];

/// What the suggested thing is called in the five languages, each word after a
/// space.
Iterable<String> _named(HouseholdSuggestion s) sync* {
  final id = s.canonicalItemId;
  if (kTinyWords) {
    for (final lang in kWordLanguages) {
      yield* [
        for (final name
            in Words.shipped.list[id ?? '']?.names(lang) ?? const <String>[])
          ' ${foldItemWords(name)}',
      ];
    }
    return;
  }
  for (final (row, en, de, fr, es, nl) in kEverydayGroceries) {
    final names = [en, de, fr, es, nl].expand((n) => n.split('/')).toList();
    if (row.isEmpty ? names.contains(s.name) : row == id) {
      yield* names.map((n) => ' ${foldItemWords(n)}');
    }
  }
  if (_catalog[id] case final item?) {
    for (final lang in ['en', 'de', 'fr', 'es']) {
      yield ' ${foldItemWords('${item['name_$lang']}')}';
    }
    for (final alias in item['aliases_nl'] as List? ?? const []) {
      yield ' ${foldItemWords('$alias')}';
    }
    yield ' ${foldItemWords(kDutchItemNames[id] ?? '')}';
  }
}

final _catalog = {
  for (final item
      in (jsonDecode(File('assets/grocery/seed.json').readAsStringSync())
          as Row)['items'] as List)
    (item as Row)['id'] as String: item,
};

/// Hits per split and class, and what was missed (tune rows only).
class _Tally {
  final Map<String, (int hit, int all)> _counts = {};
  final List<String> missed = [];

  void add(Row row, bool hit, String said) {
    for (final key in [
      '${row['split']}',
      '${row['split']} ${row['lang']}',
      if (row['class'] != null) '${row['split']} ${row['class']}',
    ]) {
      final (h, a) = _counts[key] ?? (0, 0);
      _counts[key] = (h + (hit ? 1 : 0), a + 1);
    }
    if (!hit && row['split'] == 'tune') missed.add(said);
  }

  double rate(String key) {
    final (h, a) = _counts[key]!;
    return h / a;
  }

  /// Raise these when the numbers rise; never lower them.
  void holds({required double tune, required double holdout}) {
    expect(rate('tune'), greaterThanOrEqualTo(tune), reason: 'tune');
    expect(rate('holdout'), greaterThanOrEqualTo(holdout), reason: 'holdout');
  }

  void report(String title) {
    // ignore: avoid_print
    print('$title\n  ${[
      for (final MapEntry(:key, value: (h, a)) in _counts.entries)
        '$key ${(100 * h / a).round()}%($a)',
    ].join('  ')}');
    if (Platform.environment['ADD_LINE_MISSES'] == '1') {
      // ignore: avoid_print
      print('  ${missed.join('\n  ')}');
    }
  }
}

/// The spellings one word may have, folded: itself and without a plural
/// ending. Written apart from the app's own rules, which it judges.
Set<String> _forms(String name) => {
      foldItemWords(name),
      for (final end in const ['s', 'es', 'n', 'en', 'x', 'er'])
        if (foldItemWords(name) case final folded
            when folded.length > end.length + 2 && folded.endsWith(end))
          folded.substring(0, folded.length - end.length),
      if (_irregular[foldItemWords(name)] case final one?) one,
    };

const _irregular = {
  'tomaten': 'tomaat', 'bananen': 'banaan', 'peren': 'peer', 'uien': 'ui', //
  'druiven': 'druif', 'strawberries': 'strawberry', 'aardbeien': 'aardbei',
  'raspberries': 'raspberry',
};

bool _means(Row row, HouseholdSuggestion s) => (row['accept'] as List)
    .cast<String>()
    .any((a) => _forms(a).intersection(_forms(s.name)).isNotEmpty);

ListItem _line(String name, int at) => ListItem(
      id: 'i$at',
      listId: 'l',
      name: name,
      quantity: 1,
      unit: '',
      checked: false,
      position: at,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('amounts, several things in one line, pasted lists, recipe lines', () {
    final tally = _Tally();
    for (final row in _rows('add_line_entries.jsonl')) {
      String show(double q, String unit, String name, String note) =>
          '${q.toStringAsFixed(2)}|${unit.toLowerCase()}|${name.toLowerCase()}|${note.toLowerCase()}';
      final got = [
        for (final item in splitComposerItems(row['text'] as String))
          if (parseAddLine(item) case final p)
            show(p.quantity, p.unit.replaceAll(',', '.'), p.name, p.note),
      ];
      final want = [
        for (final w in (row['want'] as List).cast<Row>())
          show((w['q'] as num).toDouble(), w['unit'] as String,
              w['name'] as String, w['note'] as String? ?? ''),
      ];
      tally.add(row, got.join(';') == want.join(';'),
          '${row['lang']} "${row['text']}": ${got.join(' ; ')}');
    }
    tally
      ..report('ENTRIES')
      ..holds(tune: 1, holdout: .99);
  });

  // Lines real recipe pages write, with what a person read in them (the
  // recipe importer's hand-checked gold, backend/.../testdata/recipes).
  test('recipe lines from the web', () {
    final one = _Tally(), amount = _Tally(), name = _Tally();
    for (final row in _rows('add_line_recipe_lines.jsonl')) {
      final items = splitComposerItems(row['text'] as String);
      final p = parseAddLine(items.first);
      final said =
          '${row['lang']} "${row['text']}": ${items.length} ${p.quantity}|${p.unit}|${p.name}|${p.note}';
      one.add(row, items.length == 1, said);
      amount.add(
          row,
          (p.quantity - ((row['q'] as num?)?.toDouble() ?? 1)).abs() < 0.01 &&
              p.unit.isNotEmpty == row['unit'],
          said);
      name.add(row,
          foldItemWords(p.name) == foldItemWords(row['name'] as String), said);
    }
    one.report('RECIPE LINE IS ONE THING');
    amount.report('RECIPE LINE AMOUNT');
    name.report('RECIPE LINE NAME');
    one.holds(tune: .98, holdout: .96);
    amount.holds(tune: .94, holdout: .91);
    name.holds(tune: .79, holdout: .70);
  });

  test('a thing already on the list is recognised', () {
    final tally = _Tally();
    for (final row in _rows('add_line_same.jsonl')) {
      setGroceryDisplayLang(row['lang'] as String);
      final on = _line(row['on'] as String, 0);
      final found = matchingThing([on], row['typed'] as String) != null;
      tally.add(row, found == row['same'],
          '${row['lang']} ${row['on']} / ${row['typed']}: $found');
    }
    setGroceryDisplayLang(null);
    tally
      ..report('SAME')
      ..holds(tune: 1, holdout: 1);
  });

  group('typing a trip', () {
    late AppDatabase db;
    late GrocerySuggestionService catalog;
    final bundled = BundledGrocerySuggestionService();

    setUpAll(() {
      db = memoryDb();
      attachCatalog(db);
      catalog = GrocerySuggestionService(db, prior: HouseholdPriorService(db));
    });
    tearDownAll(() async {
      setGroceryDisplayLang(null);
      await db.close();
    });

    Future<List<HouseholdSuggestion>> shown(String query, String lang,
        {bool late = true}) async {
      final engine = HouseholdSuggestionEngine()
        ..beginQuery(query)
        ..setEveryday(everydayGroceries(query, lang: lang));
      if (late) {
        engine
          ..setGrocerySuggestions(
              HouseholdSuggestionSource.bundled, await bundled.suggest(query))
          ..setGrocerySuggestions(
              HouseholdSuggestionSource.catalog,
              await catalog.suggest(query, kGlobalGroupId,
                  suggestionContext: GrocerySuggestionContext.shoppingList));
      }
      return engine.suggestions.take(4).toList();
    }

    /// [within3] and [firstWhole] are floors, the rest ceilings: (tune, holdout).
    Future<void> score(
      String fixture, {
      required (double, double) within3,
      required (double, double) firstWhole,
      required (double, double) keys,
      required double unrelatedShare,
    }) async {
      final three = _Tally(), ever = _Tally(), first = _Tally();
      final atOnce = _Tally();
      final cost = <String, (int, int, int)>{};
      // Lines whose shown name has no word that begins so, and of those the
      // ones no language's name explains ("lec" offers Milk, leche).
      var lines = 0, elsewhere = 0, unrelated = 0;
      for (final row in _rows(fixture)) {
        final typed = row['typed'] as String, lang = row['lang'] as String;
        setGroceryDisplayLang(lang);
        int? found;
        for (var n = 1; n <= typed.length && found == null; n++) {
          if (typed[n - 1] == ' ') continue;
          final lines = await shown(typed.substring(0, n), lang);
          if (lines.any((s) => _means(row, s))) found = n;
        }
        // A pick is one tap; without one the word is typed out and entered.
        final taps = (found ?? typed.length) + 1;
        for (final key in ['${row['split']}', '${row['split']} $lang']) {
          final (k, full, n) = cost[key] ?? (0, 0, 0);
          cost[key] = (k + taps, full + typed.length + 1, n + 1);
        }
        final whole = await shown(typed, lang);
        final early = typed.length < 3 ? typed : typed.substring(0, 3);
        final said =
            '$lang ${row['class'] ?? ''} $typed @${found ?? '-'}: ${whole.map((s) => s.name).join(', ')}';
        three.add(row, found != null && found <= 3, said);
        ever.add(row, found != null, said);
        first.add(row, whole.isNotEmpty && _means(row, whole.first), said);
        atOnce.add(
            row,
            (await shown(early, lang, late: false)).any((s) => _means(row, s)),
            said);
        final q = foldItemWords(early);
        for (final s in await shown(early, lang)) {
          lines++;
          if (!' ${foldItemWords(s.name)}'.contains(' $q')) {
            elsewhere++;
            if (!_named(s).any((name) => name.contains(' $q'))) unrelated++;
          }
        }
      }
      three.report('SHOWN WITHIN 3 LETTERS');
      atOnce.report('SHOWN AT 3 LETTERS IN THE SAME FRAME');
      first.report('FIRST ONCE TYPED OUT');
      ever.report('SHOWN AT ALL');
      // ignore: avoid_print
      print('KEYS PER THING ${[
        for (final MapEntry(:key, value: (k, full, n)) in cost.entries)
          '$key ${(k / n).toStringAsFixed(2)} of ${(full / n).toStringAsFixed(2)}',
      ].join('  ')}');
      // ignore: avoid_print
      print('UNRELATED LINES AT 3 LETTERS '
          '${(100 * unrelated / lines).toStringAsFixed(1)}% of $lines, '
          'by another language\'s name '
          '${(100 * (elsewhere - unrelated) / lines).toStringAsFixed(1)}%');
      three.holds(tune: within3.$1, holdout: within3.$2);
      first.holds(tune: firstWhole.$1, holdout: firstWhole.$2);
      for (final (split, most) in [('tune', keys.$1), ('holdout', keys.$2)]) {
        final (k, _, n) = cost[split]!;
        expect(k / n, lessThanOrEqualTo(most), reason: '$split keys');
      }
      expect(unrelated / lines, lessThanOrEqualTo(unrelatedShare));
    }

    test(
        'keys and taps per thing, five trips a language',
        () => score('add_line_words.jsonl',
            within3: (.94, .88),
            firstWhole: (.96, .95),
            keys: (2.9, 3.42),
            unrelatedShare: .065),
        timeout: const Timeout(Duration(minutes: 10)));

    // A household with habits: things most people do not buy, every week.
    test('a household that buys its own things', () async {
      const bought = {
        'en': {
          'halloumi': 'halloumi', 'kombucha': 'kombucha', 'tahini': 'tahini', //
          'miso_paste': 'miso paste', 'chia_seeds': 'chia seeds',
          'fennel': 'fennel', 'mackerel': 'mackerel',
          'papaya': 'papaya', 'okra': 'okra', 'polenta': 'polenta',
          'cat_litter': 'cat litter', 'milk': 'milk', 'bread': 'bread',
        },
        'de': {
          'halloumi': 'halloumi', 'fennel': 'fenchel',
          'kohlrabi': 'kohlrabi', //
          'polenta': 'polenta', 'mackerel': 'makrele', 'quark': 'quark',
          'chia_seeds': 'chiasamen', 'papaya': 'papaya', 'okra': 'okra',
          'cat_litter': 'katzenstreu', 'milk': 'milch', 'bread': 'brot',
        },
      };
      final now = DateTime.now();
      var n = 0;
      for (final MapEntry(key: lang, value: things) in bought.entries) {
        for (final id in things.keys) {
          for (var week = 1; week <= 6; week++) {
            await db.insertPurchaseHistory(PurchaseHistoryTableCompanion.insert(
              id: 'p${n++}',
              groupId: 'home-$lang',
              canonicalItemId: Value(id),
              purchasedAt: now.subtract(Duration(days: 7 * week)),
            ));
          }
        }
      }
      var keys = 0, all = 0, moved = 0;
      final said = <String>[];
      for (final MapEntry(key: lang, value: things) in bought.entries) {
        setGroceryDisplayLang(lang);
        final habits = await catalog.repertoire('home-$lang');
        for (final MapEntry(key: id, value: word) in things.entries) {
          var found = word.length;
          for (var i = 1; i < word.length; i++) {
            final query = word.substring(0, i);
            final engine = HouseholdSuggestionEngine()
              ..beginQuery(query)
              ..setEveryday(everydayGroceries(query, lang: lang))
              ..setHousehold(habits.matching(query));
            List<String> names() =>
                [for (final s in engine.suggestions.take(4)) s.name];
            final atOnce = names();
            final there =
                engine.suggestions.take(4).any((s) => s.canonicalItemId == id);
            engine.setGrocerySuggestions(
                HouseholdSuggestionSource.catalog,
                await catalog.suggest(query, 'home-$lang',
                    suggestionContext: GrocerySuggestionContext.shoppingList));
            // What was on screen stays where it was when the catalog answers.
            final after = names();
            if (after.take(atOnce.length).join('|') != atOnce.join('|')) {
              moved++;
              said.add('$query: ${atOnce.join(', ')} > ${after.join(', ')}');
            }
            if (there) {
              found = i;
              break;
            }
          }
          said.add('$lang $word @$found');
          keys += found + 1;
          all++;
        }
      }
      // ignore: avoid_print
      print('HOUSEHOLD KEYS PER THING ${(keys / all).toStringAsFixed(2)}, '
          'lines that moved $moved');
      expect(keys / all, lessThanOrEqualTo(2));
      expect(moved, 0, reason: said.join('\n'));
    });

    test('a keystroke on a long list with a long history', () async {
      setGroceryDisplayLang('en');
      final items = [
        for (var i = 0; i < 500; i++)
          _line(kEverydayGroceries[i % kEverydayGroceries.length].$2, i),
      ];
      final habits = HouseholdRepertoire([
        for (final (id, en, _, _, _, _) in [
          for (var i = 0; i < 4; i++) ...kEverydayGroceries,
        ])
          (
            GrocerySuggestion(
                canonicalItemId: id, name: en, category: '', unit: ''),
            [foldItemWords(en)]
          ),
      ]);
      final took = <int>[];
      for (final word in ['tomatoes', 'brocoli', 'hazelnut sprad', 'xylofon']) {
        for (var n = 1; n <= word.length; n++) {
          final watch = Stopwatch()..start();
          final query = composerQuery(word.substring(0, n));
          (HouseholdSuggestionEngine()
                ..beginQuery(query)
                ..setListItemSuggestions(linesLike(items, query))
                ..setEveryday(everydayGroceries(query, lang: 'en'))
                ..setHousehold(habits.matching(query)))
              .suggestions;
          took.add(watch.elapsedMicroseconds);
        }
      }
      took.sort();
      // ignore: avoid_print
      print('A KEYSTROKE TAKES ${took[took.length ~/ 2]} µs, '
          'at most ${took.last} µs');
      // A frame is 16 ms; measured 1.5 ms here, unoptimised.
      expect(took[took.length ~/ 2], lessThan(8000));
    });

    // What recipes in five languages ask for: nobody picked these words for
    // the add line.
    test(
        'keys and taps per thing, words from recipes',
        () => score('add_line_recipe_words.jsonl',
            within3: (.79, .70),
            firstWhole: (.83, .78),
            keys: (4.65, 5.3),
            unrelatedShare: .02),
        timeout: const Timeout(Duration(minutes: 10)));
  });
}
