// The bar the word layer is measured on, whatever stands behind it: words from
// recipe pages, till receipts and product taxonomies in five languages, and
// lines that name nothing to buy (test/fixtures/words_bar_README.md).
//
// The words were labelled by a reader who saw no model and no catalogue.
// Tune rows may be looked at; of the holdout only totals are ever printed.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:mitlist/utils/item_glyph.dart' show foldItemWords;

class BarRow {
  BarRow(Map<String, dynamic> j, this.holdout)
      : src = j['src'] as String,
        lang = j['lang'] as String,
        text = j['text'] as String,
        buy = j['buy'] as bool,
        thing = j['thing'] as int?,
        categories = {...?(j['c'] as List?)?.cast<String>()},
        fair = {...?(j['f'] as List?)?.cast<String>()},
        pictures = {...?(j['p'] as List?)?.cast<String>()},
        names = [...?(j['a'] as List?)?.cast<String>()];

  final String src, lang, text;
  final bool buy, holdout;

  /// Rows with the same number are one thing in five languages.
  final int? thing;
  final Set<String> categories, pictures;

  /// For a thing nobody puts on a list: the categories it can fairly be filed
  /// under all the same, by the branch its taxonomy keeps it in
  /// (intelligence/words/bar/assemble.py).
  final Set<String> fair;

  /// English names the right item may have.
  final List<String> names;

  bool get till => src == 'receipt';
}

List<BarRow> loadBar(String half) => [
      for (final line
          in File('test/fixtures/words_bar_$half.jsonl').readAsLinesSync())
        BarRow(jsonDecode(line) as Map<String, dynamic>, half != 'tune'),
    ];

/// An item as an answer: its id, and its names in English and the reader's
/// language.
typedef BarItem = ({String id, Iterable<String> en, Iterable<String> own});

class BarAnswer {
  const BarAnswer(
      {this.link, this.category, this.picture, this.kindPicture = false});

  /// The item the line is linked to without asking.
  final BarItem? link;
  final String? category;
  final String? picture;

  /// [picture] is only its category's.
  final bool kindPicture;
}

abstract class BarSubject {
  Future<void> read(String lang);
  Future<BarAnswer> answer(String text);

  /// The lines under the add line for what has been typed, first four.
  Future<List<BarItem>> suggest(String typed);
}

Set<String> forms(String name) {
  final f = foldItemWords(name);
  return {
    f,
    for (final end in const ['s', 'es', 'n', 'en', 'x', 'er', 'e'])
      if (f.length > end.length + 2 && f.endsWith(end))
        f.substring(0, f.length - end.length),
    if (f.endsWith('ies')) '${f.substring(0, f.length - 3)}y',
  };
}

bool _meet(Iterable<String> a, Iterable<String> b) {
  final left = {for (final n in a) ...forms(n)};
  return b.any((n) => forms(n).any(left.contains));
}

bool isRight(BarRow row, BarItem item) =>
    _meet(row.names, item.en) || _meet([row.text], item.own);

/// One slip of the kind fingers make: a letter dropped, doubled, swapped with
/// its neighbour or hit beside. The first letter stays.
String slip(String text, Random random) {
  const near = {
    'a': 'sq', 'b': 'vn', 'c': 'xv', 'd': 'sf', 'e': 'wr', 'f': 'dg', //
    'g': 'fh', 'h': 'gj', 'i': 'uo', 'j': 'hk', 'k': 'jl', 'l': 'k',
    'm': 'n', 'n': 'bm', 'o': 'ip', 'p': 'o', 'q': 'wa', 'r': 'et',
    's': 'ad', 't': 'ry', 'u': 'yi', 'v': 'cb', 'w': 'qe', 'x': 'zc',
    'y': 'tu', 'z': 'x',
  };
  final at = 1 + random.nextInt(text.length - 2);
  final c = text[at];
  return switch (random.nextInt(4)) {
    0 => text.replaceRange(at, at + 1, ''),
    1 => text.replaceRange(at, at + 1, c + c),
    2 => text.replaceRange(at, at + 2, text[at + 1] + c),
    _ => text.replaceRange(
        at,
        at + 1,
        near[c.toLowerCase()]?[random.nextInt(near[c.toLowerCase()]!.length)] ??
            c),
  };
}

class Tally {
  int right = 0, wrong = 0, none = 0;
  void add(bool? ok) => switch (ok) {
        true => right++,
        false => wrong++,
        null => none++,
      };
  int get all => right + wrong + none;
  double get rightRate => all == 0 ? 0 : right / all;
  double get wrongRate => all == 0 ? 0 : wrong / all;
  @override
  String toString() => '${(100 * rightRate).toStringAsFixed(1)}% right, '
      '${(100 * wrongRate).toStringAsFixed(1)}% wrong of $all';
}

class BarResult {
  final Map<String, Tally> tallies = {};
  final List<String> misses = [];
  Tally operator [](String key) => tallies.putIfAbsent(key, Tally.new);

  void report(String title) {
    // ignore: avoid_print
    print('== $title\n${[
      for (final MapEntry(:key, :value) in tallies.entries)
        '  ${key.padRight(34)} $value',
    ].join('\n')}');
  }
}

/// [known] says whether a subject was built from exactly this word; those it
/// was not are counted apart ("unseen").
Future<BarResult> runBar(BarSubject subject, List<BarRow> rows,
    {bool Function(String text)? known, bool suggestions = true}) async {
  suggestions = suggestions && Platform.environment['BAR_SUGGEST'] != '0';
  final result = BarResult();
  final byLang = <String, List<BarRow>>{};
  for (final r in rows) {
    (byLang[r.lang] ??= []).add(r);
  }
  final linked = <int, Map<String, String?>>{};
  for (final MapEntry(key: lang, value: rows) in byLang.entries) {
    await subject.read(lang);
    final random = Random(7);
    for (final row in rows) {
      final a = await subject.answer(row.text);
      final kind = row.till ? 'till' : 'words';
      if (!row.buy) {
        result['nothing to buy: link'].add(a.link == null ? true : false);
        // A paper folding machine is a household thing, bought or not; "Remove
        // meal" is nothing.
        final category = a.category == null || row.fair.contains(a.category);
        final what = const {'app', 'chore'}.contains(row.src)
            ? 'no goods at all'
            : 'goods nobody lists';
        result['$what: category'].add(category);
        result['nothing to buy: category'].add(category);
        result['nothing to buy: picture'].add(a.picture == null ||
            a.kindPicture && row.fair.contains(a.category));
        if (!row.holdout && (a.link != null || !category)) {
          result.misses.add(
              'NOTHING $lang "${row.text}" -> ${a.link?.id} ${a.category} ${a.picture}');
        }
        continue;
      }
      final groups = [
        kind,
        if (!row.till) '$kind $lang',
        if (known != null && !row.till && !known(row.text)) 'unseen',
      ];
      final link = a.link == null ? null : isRight(row, a.link!);
      final cat =
          a.category == null ? null : row.categories.contains(a.category);
      final pic = a.picture == null
          ? null
          : a.kindPicture
              ? cat ?? false
              : row.pictures.contains(a.picture);
      for (final g in groups) {
        result['$g: link'].add(link);
        result['$g: category'].add(cat);
        if (!g.contains(' ')) result['$g: picture'].add(pic);
      }
      if (!row.holdout && (link == false || cat == false || pic == false)) {
        result.misses.add(
            'WRONG $lang ${row.src} "${row.text}" -> ${link == false ? 'LINK' : ''} ${a.link?.id} '
            '${cat == false ? 'CAT' : ''} ${a.category} ${pic == false ? 'PIC' : ''} ${a.picture}  want ${row.names} ${row.categories} ${row.pictures}');
      }
      if (row.thing case final thing?) {
        (linked[thing] ??= {})[lang] = a.link?.id;
      }
      if (row.till) continue;
      if (row.text.length >= 5) {
        final t = await subject.answer(slip(row.text, random));
        result['one slip: link']
            .add(t.link == null ? null : isRight(row, t.link!));
        result['one slip: category'].add(
            t.category == null ? null : row.categories.contains(t.category));
      }
      if (suggestions) {
        bool any(List<BarItem> s) => s.take(4).any((i) => isRight(row, i));
        final cut = row.text.length < 3 ? row.text : row.text.substring(0, 3);
        final at3 = any(await subject.suggest(cut));
        result['offered at 3 letters'].add(at3);
        final whole = await subject.suggest(row.text);
        result['offered typed out'].add(any(whole)
            ? true
            : whole.isEmpty
                ? null
                : false);
        result['first typed out']
            .add(whole.isEmpty ? null : isRight(row, whole.first));
      }
    }
  }
  for (final ids in linked.values) {
    final got = ids.values.nonNulls.toList();
    for (var i = 0; i < 5; i++) {
      for (var j = i + 1; j < 5; j++) {
        final a = i < got.length ? got[i] : null,
            b = j < got.length ? got[j] : null;
        result['same thing in two languages']
            .add(a == null || b == null ? null : a == b);
      }
    }
  }
  return result;
}

/// Words either layer was built from: the old catalog's names and aliases, and
/// what the model was trained on (intelligence/words/corpus.py writes the list,
/// which is not committed).
Set<String> wordsMet() {
  final seed = (jsonDecode(File('assets/grocery/seed.json').readAsStringSync())
      as Map)['items'] as List;
  return {
    ...File('test/words/trained_words.txt').readAsLinesSync(),
    for (final i in seed.cast<Map<String, dynamic>>())
      for (final l in const ['en', 'de', 'fr', 'es', 'nl'])
        for (final name in [i['name_$l'], ...?(i['aliases_$l'] as List?)])
          if (name != null) foldItemWords('$name'),
  };
}
