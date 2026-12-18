// How many catalog items get their own picture, only their kind's, or
// nothing; and where the five languages disagree about the picture.
//
//   dart run tool/item_glyph_coverage.dart [--dump build/item_glyphs.tsv]
//
// test/utils/item_glyph_test.dart holds the same numbers to floors.

import 'dart:convert';
import 'dart:io';

import 'package:mitlist/utils/item_glyph.dart';
import 'package:sqlite3/sqlite3.dart';

const languages = ['en', 'de', 'fr', 'es', 'nl'];

/// One catalog item, with its name in each language ('' when it has none:
/// the catalog names Dutch through aliases only).
class CatalogItem {
  CatalogItem(this.id, this.category, this.names);
  final String id;
  final String category;
  final Map<String, String> names;
}

class GlyphCoverage {
  GlyphCoverage(this.items, this.head);

  final List<CatalogItem> items;

  /// Ids of the items households buy most often (see [loadHead]).
  final Set<String> head;

  ({int item, int category, int none, int total}) linked(
      {bool headOnly = false}) {
    var item = 0, category = 0, none = 0, total = 0;
    for (final it in items) {
      if (headOnly && !head.contains(it.id)) continue;
      total++;
      final found = itemGlyphFor(
          canonicalItemId: it.id, name: it.names['en']!, category: it.category);
      if (found == null) {
        none++;
      } else if (found.match == ItemGlyphMatch.item) {
        item++;
      } else {
        category++;
      }
    }
    return (item: item, category: category, none: none, total: total);
  }

  /// Share of names in [lang] that draw an item picture with no catalog link.
  ({int item, int total}) typed(String lang, {bool headOnly = false}) {
    var item = 0, total = 0;
    for (final it in items) {
      if (headOnly && !head.contains(it.id)) continue;
      final name = it.names[lang]!;
      if (name.isEmpty) continue;
      total++;
      if (itemGlyphFor(name: name)?.match == ItemGlyphMatch.item) item++;
    }
    return (item: item, total: total);
  }

  /// Items whose names draw a different picture in different languages, or
  /// another one than their catalog link: at least one of them is wrong.
  List<String> disagreements({bool headOnly = false}) {
    final out = <String>[];
    for (final it in items) {
      if (headOnly && !head.contains(it.id)) continue;
      final linked = itemGlyphFor(
          canonicalItemId: it.id, name: it.names['en']!, category: it.category);
      final seen = <String, String>{};
      for (final lang in languages) {
        final name = it.names[lang]!;
        if (name.isEmpty) continue;
        final found = itemGlyphFor(name: name);
        if (found?.match == ItemGlyphMatch.item) {
          seen[lang] = found!.glyph.emoji;
        }
      }
      final pictures = {
        ...seen.values,
        if (linked?.match == ItemGlyphMatch.item) linked!.glyph.emoji,
      };
      if (pictures.length > 1) {
        out.add('${it.id} linked=${linked?.glyph.emoji} '
            '${seen.entries.map((e) => '${e.key}:${it.names[e.key]}=${e.value}').join(' ')}');
      }
    }
    return out;
  }
}

/// The catalog as the app ships it (the native reference database), with
/// each item's first Dutch alias as its Dutch name.
List<CatalogItem> loadCatalog({String root = '.'}) {
  final dir = Directory.systemTemp.createTempSync('glyphs');
  try {
    final path = '${dir.path}/ref.sqlite';
    File(path).writeAsBytesSync(gzip.decode(
        File('$root/assets/grocery/grocery_ref.sqlite.gz').readAsBytesSync()));
    final db = sqlite3.open(path);
    try {
      final dutch = <String, String>{};
      for (final r in db.select(
          'SELECT canonical_item_id, alias_text FROM item_aliases_table '
          "WHERE lang = 'nl' ORDER BY rowid")) {
        dutch.putIfAbsent(
            r['canonical_item_id'] as String, () => r['alias_text'] as String);
      }
      return [
        for (final r in db.select('SELECT id, name_en, name_de, name_fr, '
            'name_es, category FROM canonical_items_table ORDER BY rowid'))
          CatalogItem(r['id'] as String, r['category'] as String, {
            'en': r['name_en'] as String,
            'de': r['name_de'] as String,
            'fr': r['name_fr'] as String,
            'es': r['name_es'] as String,
            'nl': dutch[r['id']] ?? '',
          }),
      ];
    } finally {
      db.dispose();
    }
  } finally {
    dir.deleteSync(recursive: true);
  }
}

/// The catalog has no sales counts, so the head is what the shipped store
/// layouts place (the items a supermarket walk is ordered by) and what the
/// resolution gold sets, people's own words, link to.
Set<String> loadHead({String root = '.'}) {
  final aisles = jsonDecode(
          File('$root/assets/grocery/store_aisles.json').readAsStringSync())
      as Map<String, dynamic>;
  final head = {
    for (final row in aisles['aisles'] as List)
      (row as Map<String, dynamic>)['canonical_item_id'] as String,
  };
  for (final path in const [
    'test/fixtures/resolution_gold.jsonl',
    'test/fixtures/resolution_gold_intl.jsonl',
  ]) {
    for (final line in File('$root/$path').readAsLinesSync()) {
      if (line.trim().isEmpty || line.startsWith('#')) continue;
      final accept = (jsonDecode(line)['accept'] as List).cast<String>();
      if (accept.isNotEmpty) head.add(accept.first);
    }
  }
  return head;
}

String pct(int n, int of) => '${(100 * n / of).toStringAsFixed(1)}%';

void main(List<String> args) {
  final items = loadCatalog();
  final ids = {for (final it in items) it.id};
  final cover = GlyphCoverage(items, loadHead().intersection(ids));
  for (final headOnly in [false, true]) {
    final l = cover.linked(headOnly: headOnly);
    stdout.writeln('${headOnly ? 'head' : 'catalog'} (${l.total}): '
        'item ${pct(l.item, l.total)}, kind ${pct(l.category, l.total)}, '
        'none ${pct(l.none, l.total)}');
    stdout.writeln('  typed: ${languages.map((lang) {
      final t = cover.typed(lang, headOnly: headOnly);
      return '$lang ${pct(t.item, t.total)}';
    }).join(', ')}');
    stdout.writeln(
        '  disagreements: ${cover.disagreements(headOnly: headOnly).length}');
  }
  final dump = args.indexOf('--dump');
  if (dump >= 0) {
    final out = StringBuffer();
    for (final it in items) {
      final linked = itemGlyphFor(
          canonicalItemId: it.id, name: it.names['en']!, category: it.category);
      out.writeln([
        it.id,
        it.category,
        cover.head.contains(it.id) ? 'head' : '',
        '${linked?.glyph.emoji ?? '-'}${linked?.match == ItemGlyphMatch.category ? '?' : ''}',
        for (final lang in languages)
          '${it.names[lang]}=${itemGlyphFor(name: it.names[lang]!)?.glyph.emoji ?? '-'}',
      ].join('\t'));
    }
    File(args[dump + 1]).writeAsStringSync(out.toString());
    File('${args[dump + 1]}.disagree')
        .writeAsStringSync(cover.disagreements().join('\n'));
  }
}
