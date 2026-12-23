// The things people write on a list, by their names in the app's languages,
// commonest first: what is offered while typing, and what a line is linked to.
// A name typed as it stands here is certain; everything else is for the model
// (word_model.dart). Built by intelligence/words/export.py from names/.
import '../../utils/item_glyph.dart' show foldItemWords;
import 'word_names.dart';

const kWordLanguages = ['en', 'de', 'fr', 'es', 'nl'];

/// One thing.
class WordThing {
  WordThing(this.rank, this.id, this.category, this._names,
      {this.kept = false});

  /// One of the things the app knew before it had this list. Households have
  /// them in their history, so they keep their names and are found when typed
  /// in full, but they are not offered.
  final bool kept;

  /// How common it is: 0 is what everybody buys.
  final int rank;
  final String id, category;

  final List<List<String>> _names;

  /// Its names in [lang], the one to show first.
  List<String> names(String lang) {
    final at = kWordLanguages.indexOf(lang);
    return at < 0 ? const [] : _names[at];
  }

  /// What a reader of [lang] calls it.
  String name(String lang) => [
        ...names(lang),
        ...names('en'),
        for (final all in _names) ...all,
      ].first;
}

/// Something to offer: the thing, under the name to show, for the name [said]
/// that the words begin.
typedef WordMatch = ({WordThing thing, String name, String said, bool brand});

class WordList {
  WordList._(this.things, this._words, this._byId) {
    for (final word in _words) {
      (_exact[word.folded] ??= []).add(word);
      if (word.folded.isEmpty) continue;
      (_letter[word.folded.codeUnitAt(0)] ??= []).add(word);
      if (word.folded.contains(' ')) _several.add(word);
    }
    for (final word in _words) {
      for (final one in _singularOf(word.folded)) {
        if (!_exact.containsKey(one)) (_one[one] ??= []).add(word);
      }
    }
  }

  /// The app's own, read once.
  static final shipped = WordList.parse(kWordNames);

  /// [text]: "id, category, en, de, fr, es, nl" with tabs between and
  /// "/" between a language's names; lines "@id, names, language" are brands.
  factory WordList.parse(String text) {
    text = text.replaceAll('~~', 'Œ').replaceAll('~', 'œ');
    final things = <WordThing>[];
    final byId = <String, WordThing>{};
    final words = <_Word>[], brands = <_Word>[];
    for (final line in text.split('\n')) {
      if (line.isEmpty) continue;
      final f = line.split('\t');
      if (line.startsWith('@')) {
        if (byId[f[0].substring(1)] case final thing?) {
          for (final name in f[1].split('/')) {
            brands.add(_Word(thing, name, f[2], true));
          }
        }
        continue;
      }
      final names = [
        for (var i = 2; i < 7; i++)
          f[i].isEmpty ? const <String>[] : f[i].split('/'),
      ];
      final thing = WordThing(things.length, f[0], f[1], names);
      things.add(thing);
      byId[thing.id] = thing;
      for (final (i, lang) in kWordLanguages.indexed) {
        for (final name in names[i]) {
          words.add(_Word(thing, name, lang, false));
        }
      }
    }
    return WordList._(things, words..addAll(brands), byId);
  }

  final List<WordThing> things;
  final Map<String, WordThing> _byId;

  /// Every name of every thing, whatever the language, commonest thing first.
  final List<_Word> _words;
  final Map<String, List<_Word>> _exact = {};
  final Map<String, List<_Word>> _one = {};

  /// [_words] by first letter, and those of several words.
  final Map<int, List<_Word>> _letter = {};
  final List<_Word> _several = [];

  WordThing? operator [](String id) => _byId[id];

  /// Every name of the thing [id], folded.
  Set<String> namesOf(String id) => _folded[id] ??= {
        if (_byId[id] case final thing?)
          for (final names in thing._names)
            for (final name in names) foldItemWords(name),
      };
  final Map<String, Set<String>> _folded = {};

  /// Whether [folded] is one of [thing]'s names, in the singular or the plural.
  bool names(WordThing thing, String folded) =>
      _whole(folded).any((word) => word.thing == thing);

  /// Whether [text] names a thing here as it stands: in the singular or the
  /// plural, unless only [exactly] a name will do.
  bool has(String text, {bool exactly = false}) {
    final folded = foldItemWords(text);
    return exactly
        ? _exact.containsKey(folded)
        : folded.isNotEmpty && _whole(folded).isNotEmpty;
  }

  /// Whether one thing goes by both names; null when either is no name here.
  /// A word means what it means in [lang] ("Pommes" are chips in a German app
  /// and apples in a French one), or in any language where it is none of
  /// [lang]'s.
  bool? same(String a, String b, String lang) {
    Set<WordThing> things(String text) {
      final words = _whole(foldItemWords(text));
      final own = words.where((w) => w.lang == lang);
      return {for (final w in own.isEmpty ? words : own) w.thing};
    }

    final one = things(a), other = things(b);
    if (one.isEmpty || other.isEmpty) return null;
    return one.any(other.contains);
  }

  /// Every thing with an id, the kept ones too.
  Iterable<WordThing> get all => _byId.values;

  /// Takes in the things of before this list ([WordThing.kept]): [text] is
  /// "id, category, en, de, fr, es, nl".
  void keep(String text) {
    for (final line in text.split('\n')) {
      if (line.isEmpty) continue;
      final f = line.split('\t');
      if (_byId.containsKey(f[0])) continue;
      final thing = WordThing(
          things.length,
          f[0],
          f[1],
          [
            for (var i = 2; i < 7; i++) f[i].isEmpty ? const [] : [f[i]]
          ],
          kept: true);
      _byId[thing.id] = thing;
      for (final (i, lang) in kWordLanguages.indexed) {
        for (final name in thing._names[i]) {
          final word = _Word(thing, name, lang, false);
          (_kept[word.folded] ??= []).add(word);
        }
      }
    }
  }

  final Map<String, List<_Word>> _kept = {};

  /// How likely each name is to be what a line of a household's list says, all
  /// together one, the likeliest first: for whoever reads words off a photo.
  ///
  /// [household] is every spelling it has used and how often
  /// (AppDatabase.getHouseholdVocabulary). The more of it, the more it counts,
  /// up to three quarters; a fifth of that goes to the other names of what it
  /// writes ("Tomate" says "Tomaten" is likely too). The rest is the list's,
  /// by how common a thing is.
  Map<String, double> weights({Map<String, int> household = const {}}) {
    final weights = <String, double>{};
    void add(String name, double weight) =>
        weights[name] = (weights[name] ?? 0) + weight;
    final written = {
      for (final MapEntry(key: name, value: times) in household.entries)
        if (times > 0 && name.trim().isNotEmpty) name.trim(): times,
    };
    final times = written.values.fold(0, (sum, n) => sum + n);
    final theirs = 0.75 * times / (times + 20);
    for (final MapEntry(key: name, value: n) in written.entries) {
      final share = theirs * n / times;
      final others = {
        for (final word in _whole(foldItemWords(name)).take(1))
          for (final names in word.thing._names) ...names,
      }..remove(name);
      add(name, others.isEmpty ? share : share * 0.8);
      for (final other in others) {
        add(other, share * 0.2 / others.length);
      }
    }
    double common(WordThing thing) => 1 / (20 + thing.rank);
    final names = <WordThing, Set<String>>{};
    for (final word in _words) {
      (names[word.thing] ??= {}).add(word.name);
    }
    final all = things.fold(0.0, (sum, thing) => sum + common(thing));
    for (final MapEntry(key: thing, value: names) in names.entries) {
      for (final name in names) {
        add(name, (1 - theirs) * common(thing) / all / names.length);
      }
    }
    return Map.fromEntries(
        weights.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
  }

  /// The thing [text] names in full, in the singular or the plural. Where one
  /// word names two things, what it means in [lang], the app's language, wins
  /// (a Spanish "pan" is no English one), then the commoner.
  WordThing? named(String text, String lang) {
    final folded = foldItemWords(text);
    if (folded.isEmpty) return null;
    final plain = folded.replaceAllMapped(_umlaut, (m) => m[1]!);
    // "2 kg organic carrots, washed": what is left without what only says how.
    final bare = folded.split(' ').where((w) => !_how.contains(w)).join(' ');
    // ("Müsli Riegel" is the granola bar written as one word.)
    for (final said in {folded, plain, bare, folded.replaceAll(' ', '')}) {
      final found = _whole(said);
      if (found.isEmpty) continue;
      return (found.where((w) => w.lang == lang).firstOrNull ?? found.first)
          .thing;
    }
    final before = _kept[folded] ?? _kept[plain];
    return before == null ? null : _own(before, lang).first.thing;
  }

  /// The names that are [folded], else those it is the singular or plural of.
  List<_Word> _whole(String folded) =>
      _exact[folded] ??
      ([
        ...?_one[folded],
        for (final one in _singularOf(folded)) ...?_exact[one],
      ]..sort((a, b) => a.thing.rank.compareTo(b.thing.rank)));

  /// Which of [things] a till's line is ("ORANGE NET", "Traubendirektsaft"):
  /// one of them named in full with at most two words more, none of which names
  /// a thing itself, so tuna steaks are not the tuna.
  WordThing? onReceipt(String text, Set<String> things, String lang) {
    final words = [
      for (final w in foldItemWords(text).split(' '))
        if (w.isNotEmpty && !_how.contains(w) && int.tryParse(w) == null) w,
    ];
    bool known(WordThing thing) => things.contains(thing.id);
    for (var size = words.length; size > 0; size--) {
      if (words.length - size > 2) return null;
      for (var at = 0; at + size <= words.length; at++) {
        final some = words.sublist(at, at + size).join(' ');
        final found = [
          ..._own(_whole(some), lang).map((w) => w.thing),
          if (size == 1) ..._parted(some, things),
        ];
        // ("grain" is only the singular of a French word nobody wrote.)
        if (found.isEmpty ||
            size == 1 && !_said(some, lang) && !found.any(known)) {
          continue;
        }
        final thing = found.where((t) => things.contains(t.id)).firstOrNull;
        final rest = [...words.take(at), ...words.skip(at + size)];
        return rest.any((w) => w.length > 2 && _said(w, lang)) ? null : thing;
      }
    }
    return null;
  }

  /// Whether [word] is a name as it stands, or one of [lang]'s in the plural.
  bool _said(String word, String lang) =>
      _exact.containsKey(word) || _whole(word).any((w) => w.lang == lang);

  /// The one of [things] whose name [word] is with something put inside:
  /// "Traubendirektsaft" is Traubensaft, "Apfelkirschsaft" no Apfelsaft.
  Iterable<WordThing> _parted(String word, Set<String> things) sync* {
    for (final name in _letter[word.codeUnitAt(0)] ?? const <_Word>[]) {
      final whole = name.folded;
      if (whole.length > word.length - 4 ||
          whole.contains(' ') ||
          !things.contains(name.thing.id)) {
        continue;
      }
      var head = 0;
      while (head < whole.length && whole[head] == word[head]) {
        head++;
      }
      final tail = whole.length - head;
      if (head < 4 || tail < 4 || !word.endsWith(whole.substring(head))) {
        continue;
      }
      final inside = word.substring(head, word.length - tail);
      final said = _letter[inside.codeUnitAt(0)] ?? const <_Word>[];
      if (!said.any((w) => w.folded.startsWith(inside))) yield name.thing;
    }
  }

  /// The thing whose name [text] is but for a slip of the finger, two from
  /// nine letters on: the nearest, and of those as near the commonest.
  WordThing? slipped(String text) {
    final folded = foldItemWords(text);
    if (folded.length < 5) return null;
    final plain = folded.replaceAllMapped(_umlaut, (m) => m[1]!);
    final joined = !folded.contains(' ');
    WordThing? found;
    var best = folded.length >= 9 ? 3 : 2;
    for (final word in _letter[folded.codeUnitAt(0)] ?? const <_Word>[]) {
      // ("ricemilk" is a slip from "rice milk", not two.)
      final name = joined ? word.folded.replaceAll(' ', '') : word.folded;
      var (slips, whole) = _slips(folded, name, best - 1, begun: false);
      // ("aepfl": an umlaut in two letters is no slip.)
      if (plain != folded && !whole) {
        (slips, whole) = _slips(plain, name, 1, begun: false);
      }
      if (whole && slips < best) {
        best = slips;
        found = word.thing;
        if (best <= 1) break;
      }
    }
    if (found != null) return found;
    // One off the singular, which no name here is ("zwiebl").
    for (final (one, thing)
        in _ones[folded.codeUnitAt(0)] ?? const <(String, WordThing)>[]) {
      if (folded.endsWith(one[one.length - 1]) &&
          (_slips(folded, one, 1, begun: false).$1 == 1 ||
              plain != folded && _slips(plain, one, 1, begun: false).$1 == 1)) {
        return thing;
      }
    }
    return null;
  }

  /// The thing [text] is short for, as people jot things down: a name with
  /// vowels left out and every other letter there ("mlch", "spnt"), or the
  /// beginnings of its words ("jogh natur"). None where it could be two things.
  WordThing? shortened(String text) {
    final folded = foldItemWords(text);
    final short = folded.replaceAll(' ', '');
    if (short.length < 4) return null;
    final parts = folded.split(' ');
    final begun = parts.length > 1 && parts.every((w) => w.length >= 3);
    final found = <WordThing>{};
    for (final word in _letter[short.codeUnitAt(0)] ?? const <_Word>[]) {
      if (_shortFor(short, word.folded) ||
          begun && _begins(parts, word.folded.split(' '))) {
        found.add(word.thing);
      }
    }
    return found.length == 1 ? found.single : null;
  }

  /// The singulars of six letters and more, by their first letter.
  late final Map<int, List<(String, WordThing)>> _ones = () {
    final by = <int, List<(String, WordThing)>>{};
    for (final MapEntry(key: one, value: words) in _one.entries) {
      if (one.length < 6) continue;
      (by[one.codeUnitAt(0)] ??= []).add((one, words.first.thing));
    }
    return by;
  }();

  static bool _begins(List<String> parts, List<String> words) {
    if (parts.length != words.length) return false;
    for (final (i, part) in parts.indexed) {
      if (!words[i].startsWith(part)) return false;
    }
    return true;
  }

  /// "Gouda cheese": a kind of thing named beside what it is, and nothing
  /// else. The kind, or null.
  WordThing? kindOf(String text, String lang) {
    final words = foldItemWords(text).split(' ');
    if (words.length < 2) return null;
    for (final (i, word) in words.indexed) {
      final whole = _own(_whole(word), lang).firstOrNull?.thing;
      if (whole == null || !_wholes.contains(whole.id)) continue;
      final rest = [...words.take(i), ...words.skip(i + 1)].join(' ');
      final kind = _own(_whole(rest), lang).firstOrNull?.thing;
      if (kind != null && kind.category == whole.category) return kind;
    }
    return null;
  }

  static const _wholes = {'cheese', 'bread', 'fish', 'pasta', 'sausage'};

  /// What [query] begins, under the name [lang] shows: a word typed in full
  /// first, then by how common; from three letters also words inside a name;
  /// then the words a slip or two away. One line per thing.
  List<WordMatch> suggest(String query, {required String lang, int limit = 8}) {
    final q = foldItemWords(query);
    if (q.isEmpty || limit <= 0) return const [];
    // "fresh basil", "bio milch": what follows is the thing.
    final parts = q.split(' ');
    final plain = q.replaceAllMapped(_umlaut, (m) => m[1]!);
    var found = _matches(q, lang);
    if (found.isEmpty && plain != q) found = _matches(plain, lang);
    if (found.isEmpty && parts.length > 1) {
      if (parts[1].length > 1 && _how.contains(parts[0])) {
        return suggest(parts.skip(1).join(' '), lang: lang, limit: limit);
      }
      found = _part(parts, lang);
    }
    if (found.isEmpty && q.length >= 4) found = _nearly(q);
    final seen = <WordThing>{};
    return [
      for (final word in found)
        if (seen.add(word.thing))
          (
            thing: word.thing,
            name: word.brand || word.lang == lang
                ? word.name
                : word.thing.name(lang),
            said: word.name,
            brand: word.brand,
          ),
    ].take(limit).toList(growable: false);
  }

  /// The names standing in a longer line ("parmesan cheese", "table salt"),
  /// the longest first.
  List<_Word> _part(List<String> parts, String lang) => [
        for (var size = parts.length - 1; size > 0; size--)
          for (var at = 0; at + size <= parts.length; at++)
            if (parts.sublist(at, at + size).join(' ') case final some
                when some.length > 2)
              ..._own(_whole(some), lang).take(1),
      ];

  /// [words] with the app's own language in front.
  static List<_Word> _own(List<_Word> words, String lang) => [
        ...words.where((w) => w.lang == lang),
        ...words.where((w) => w.lang != lang),
      ];

  List<_Word> _matches(String q, String lang) {
    final starts = <_Word>[], within = <_Word>[];
    final whole = _own(_whole(q), lang);
    for (final word in _letter[q.codeUnitAt(0)] ?? const <_Word>[]) {
      if (word.folded.startsWith(q)) starts.add(word);
    }
    if (q.length >= 3) {
      for (final word in _several) {
        if (!word.folded.startsWith(q) && word.folded.contains(' $q')) {
          within.add(word);
        }
      }
    }
    // Once the word is a whole one ("tea"), more of its kind come before what
    // only begins with the same letters (teaspoons). Another language's name
    // for a rare thing says less than the app's own.
    final kind = whole
        .where((w) => w.lang == lang && !w.brand)
        .firstOrNull
        ?.thing
        .category;
    int at(_Word w) =>
        (w.brand && q.length > 3
            ? 200
            : w.lang == lang
                ? w.thing.rank
                : 200 + 3 * w.thing.rank) +
        (kind == null || w.brand || w.thing.category == kind ? 0 : 10000);
    // ("Müsli" is not the start of a Spanish drumstick, but "pomme" can well be
    // that of the potatoes everybody buys.)
    // Nor is somebody who wrote "milk" after a Milka.
    final said = kind != null && _exact.containsKey(q);
    bool strange(_Word w) => w.brand
        ? said && w.thing.category != kind
        : at(w) >= 10000 && w.lang != lang && w.thing.rank >= 20;
    starts
      ..removeWhere(strange)
      ..sort((a, b) => at(a).compareTo(at(b)));
    within
      ..removeWhere(strange)
      ..sort((a, b) => at(a).compareTo(at(b)));
    return [...whole, ...starts, ...within];
  }

  /// The words [q] begins but for a slip, two from eight letters on: the
  /// nearest first, and a word typed to its end before one still going on;
  /// beside a word all but typed out, only more of its kind.
  List<_Word> _nearly(String q) {
    final most = q.length >= 8 ? 2 : 1;
    final near = [for (var i = 0; i < 4; i++) <_Word>[]];
    for (final word in _letter[q.codeUnitAt(0)] ?? const <_Word>[]) {
      // Four letters with one wrong are another word: a lamp is no lamb.
      if (q.length == 4 && _oneWrong(q, word.folded)) continue;
      final (slips, whole) = _slips(q, word.folded, most);
      if (slips > 0 && slips <= most) {
        near[(slips - 1) * 2 + (whole ? 0 : 1)].add(word);
      }
    }
    final kind = near[0].firstOrNull?.thing.category;
    return [
      for (final group in near)
        for (final word in group)
          if (kind == null || word.thing.category == kind) word,
    ];
  }
}

class _Word {
  _Word(this.thing, this.name, this.lang, this.brand)
      : folded = foldItemWords(name);
  final WordThing thing;
  final String name, folded, lang;
  final bool brand;
}

final _umlaut = RegExp('([aou])e');

/// Words that only say how the thing is: they name no other thing. Folded.
const _how = {
  'fresh', 'frische', 'frischer', 'frisches', 'frais', 'fraiche', 'verse', //
  'vers', 'fresco', 'fresca', 'frescos', 'frescas', 'organic', 'bio',
  'biologisch', 'biologische', 'biologique', 'ecologico', 'ecologica',
  'large', 'small', 'big', 'gross', 'grosse', 'klein', 'kleine', 'groot',
  'grote', 'grand', 'grande', 'petit', 'petite', 'grandes', 'kg', 'g', 'ml',
  'cl', 'l', 'x', 'st', 'stuck', 'pack', 'packung', 'paquet', 'pak', 'ripe',
  'reife', 'mur', 'mure', 'maduro', 'rijpe', 'pcs', 'some', 'of',
};

bool _oneWrong(String typed, String word) {
  if (word.length < typed.length) return false;
  var wrong = 0;
  for (var i = 0; i < typed.length; i++) {
    if (typed.codeUnitAt(i) != word.codeUnitAt(i)) wrong++;
  }
  return wrong == 1;
}

/// Whether [short] is [word] without some of its vowels, doubled letters and
/// spaces: at most two vowels, and so that it cannot be said, with three
/// consonants in a row that the word does not have.
bool _shortFor(String short, String word) {
  bool vowel(int c) => const {0x61, 0x65, 0x69, 0x6f, 0x75, 0x79}.contains(c);
  var i = 0, together = 0, most = 0, gone = 0;
  var left = false;
  for (var j = 0; j < word.length; j++) {
    final c = word.codeUnitAt(j);
    if (i < short.length && short.codeUnitAt(i) == c) {
      i++;
      if (vowel(c)) {
        together = 0;
        left = false;
      } else if (++together > most && left) {
        most = together;
      }
    } else if (vowel(c)) {
      left = true;
      if (++gone > 2) return false;
    } else if (c != 0x20 && (j == 0 || word.codeUnitAt(j - 1) != c)) {
      return false;
    }
  }
  return i == short.length && most >= 3;
}

/// How many slips [typed] is from [word], or from beginning it when [begun],
/// and whether that is all of it; more than [most] is answered as [most] + 1.
/// The first letter has to be right: people know how a word starts, and short
/// words are all one letter from another.
(int, bool) _slips(String typed, String word, int most, {bool begun = true}) {
  final m = typed.length, n = word.length;
  if (n < 4 ||
      m > n + most ||
      (!begun && n > m + most) ||
      typed.codeUnitAt(0) != word.codeUnitAt(0)) {
    return (most + 1, false);
  }
  var before = List<int>.filled(n + 1, 0);
  var above = List<int>.generate(n + 1, (j) => j);
  for (var i = 1; i <= m; i++) {
    final row = List<int>.filled(n + 1, i);
    final a = typed.codeUnitAt(i - 1);
    var best = i;
    for (var j = 1; j <= n; j++) {
      final b = word.codeUnitAt(j - 1);
      var d = above[j - 1] + (a == b ? 0 : 1);
      if (above[j] + 1 < d) d = above[j] + 1;
      if (row[j - 1] + 1 < d) d = row[j - 1] + 1;
      if (i > 1 &&
          j > 1 &&
          a == word.codeUnitAt(j - 2) &&
          typed.codeUnitAt(i - 2) == b &&
          before[j - 2] + 1 < d) {
        d = before[j - 2] + 1;
      }
      row[j] = d;
      if (d < best) best = d;
    }
    // A swap can still bring the next letter back by one.
    if (best > most + 1) return (most + 1, false);
    before = above;
    above = row;
  }
  if (!begun) return (above[n], above[n] <= most);
  // The word in full with letters after it ("milky") is another word.
  var slips = above[n] + (m > n && typed.startsWith(word) ? 1 : 0);
  for (var j = 0; j < n; j++) {
    if (above[j] < slips) slips = above[j];
  }
  return (slips, above[n] <= slips);
}

/// What one word (folded) may be the plural of, in any of the languages:
/// "tomatoes" of "tomato", "peren" of "peer", "eier" of "ei".
Set<String> singularsOf(String word) {
  final n = word.length;
  String cut(int letters) => word.substring(0, n - letters);
  return {
    if (n >= 4 && word.endsWith('s') && !word.endsWith('ss')) cut(1),
    if (n >= 4 && word.endsWith('x')) cut(1),
    if (n >= 5 && word.endsWith('es')) cut(2),
    if (n >= 5 && word.endsWith('ies')) '${cut(3)}y',
    if (n >= 5 && word.endsWith('ves')) ...['${cut(3)}f', '${cut(3)}fe'],
    if (n >= 5 && word.endsWith('n')) cut(1),
    if (n >= 4 && word.endsWith('er')) cut(2),
    if (n >= 6 && word.endsWith('eren')) cut(4),
    if (n >= 4 && word.endsWith('en')) ...{cut(2), ..._dutchSingular(cut(2))},
  };
}

/// "tomat" is "tomaat", "druiv" is "druif", "fless" is "fles".
Iterable<String> _dutchSingular(String stem) sync* {
  if (stem.length < 3) return;
  final last = stem[stem.length - 1], before = stem[stem.length - 2];
  final head = stem.substring(0, stem.length - 1);
  if ('aeou'.contains(before) && !'aeiou'.contains(last)) {
    yield '$head$before$last';
  }
  if (last == 'v') yield '${head}f';
  if (last == before) yield head;
}

/// What [folded] may be the plural of: by its last word ("bell pepper") or,
/// as French and Spanish write it, its first ("pomme de terre").
Set<String> _singularOf(String folded) {
  final words = folded.split(' ');
  return {
    for (final last in singularsOf(words.last))
      [...words.take(words.length - 1), last].join(' '),
    if (words.length > 1)
      for (final first in singularsOf(words.first))
        [first, ...words.skip(1)].join(' '),
  };
}
