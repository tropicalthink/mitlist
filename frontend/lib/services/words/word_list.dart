// The things people write on a list, by their names in the app's languages,
// commonest first: what is offered while typing, and what a line is linked to.
// A name typed as it stands here is certain; everything else is for the model
// (word_model.dart). Built by intelligence/words/export.py from names/.
import 'dart:math' as math;

import '../../utils/item_glyph.dart' show foldItemWords;
import 'known_words.dart';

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
      if (word.folded.isEmpty) continue;
      (_exact[word.folded] ??= []).add(word);
      (_letter[word.folded.codeUnitAt(0)] ??= []).add(word);
      if (word.folded.contains(' ')) _several.add(word);
    }
  }

  /// The app's own, read once. Empty until its names are there
  /// ([loadKnownWords]), which only a browser's first list is drawn without.
  static WordList get shipped =>
      _shipped ??
      switch (wordNames) {
        null => _empty,
        final names => _shipped = WordList.parse(names),
      };
  static WordList? _shipped;
  static final _empty = WordList.parse('');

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

  /// [_words] by first letter, and those of several words.
  final Map<int, List<_Word>> _letter = {};
  final List<_Word> _several = [];

  /// [_several] by each two letters that follow a space in them, in the same
  /// order: who typed "to" is asked about the names with a word that begins
  /// so, not about every name there is, at every letter and for every line
  /// whose words name nothing.
  late final Map<String, List<_Word>> _inside = () {
    final by = <String, List<_Word>>{};
    for (final word in _several) {
      final name = word.folded;
      for (var at = name.indexOf(' ');
          at >= 0 && at + 3 <= name.length;
          at = name.indexOf(' ', at + 1)) {
        final words = by[name.substring(at + 1, at + 3)] ??= [];
        if (words.isEmpty || !identical(words.last, word)) words.add(word);
      }
    }
    return by;
  }();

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
      _whole(folded).any((word) => word.thing == thing) ||
      _inNumber(_plain(folded)).any((word) => word.thing == thing);

  /// Whether [text] names a thing here as it stands: in the singular or the
  /// plural, unless only [exactly] a name will do.
  bool has(String text, {bool exactly = false}) {
    final folded = foldItemWords(text);
    return exactly
        ? _exact.containsKey(folded)
        : folded.isNotEmpty && _whole(folded).isNotEmpty;
  }

  /// The language [texts] are written in, by the names in them; [lang] unless
  /// they say more for another.
  String languageOf(Iterable<String> texts, String lang) {
    final said = <String, int>{};
    for (final text in texts) {
      final folded = foldItemWords(text);
      if (folded.isEmpty) continue;
      var words = _whole(folded, lang);
      if (words.isEmpty) {
        words = [
          for (final part in folded.split(' '))
            if (part.length > 2) ..._whole(part, lang),
        ];
      }
      for (final own in {
        for (final word in words)
          if (!word.brand) word.lang
      }) {
        said[own] = (said[own] ?? 0) + 1;
      }
    }
    var best = lang;
    for (final MapEntry(:key, :value) in said.entries) {
      if (value > (said[best] ?? 0)) best = key;
    }
    return best;
  }

  /// Whether one thing goes by both names; null when either is no name here.
  /// A word means what it means in [lang] ("Pommes" are chips in a German app
  /// and apples in a French one), or in any language where it is none of
  /// [lang]'s.
  bool? same(String a, String b, String lang) {
    Set<WordThing> things(String text) {
      final words = _whole(foldItemWords(text), lang);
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
      final found = _whole(said, lang);
      if (found.isNotEmpty) return _own(found, lang).first.thing;
    }
    return _before(folded, lang)?.thing;
  }

  /// The kept thing [folded] names, when none here does.
  _Word? _before(String folded, String lang) {
    final kept =
        _kept[folded] ?? _kept[folded.replaceAllMapped(_umlaut, (m) => m[1]!)];
    return kept == null ? null : _own(kept, lang).first;
  }

  /// The names that are [folded], else those it is with a word or more in the
  /// other number ("pomme de terre", "haricot vert"). One of [lang]'s own in
  /// the other number comes before another language's as it stands: an English
  /// "raisin" is no French one.
  List<_Word> _whole(String folded, [String? lang]) {
    folded = _plain(folded);
    final exact = _exact[folded] ?? const [];
    if (exact.isNotEmpty &&
        (lang == null || exact.any((w) => w.lang == lang))) {
      return exact;
    }
    final other = _inNumber(folded);
    if (lang == null) return other;
    return [
      ...other.where((w) => w.lang == lang),
      ...(exact.isEmpty ? other.where((w) => w.lang != lang) : exact)
          .where((w) => !_meansOther(folded, w, lang)),
    ];
  }

  /// Whether [word], another language's name, says something else in a name of
  /// [lang]: the "bar" of granola bars is no French sea bass. What everybody
  /// buys is found all the same ("leche" beside "Dulce de leche").
  bool _meansOther(String folded, _Word word, String lang) {
    if (word.brand || word.thing.rank < _common || folded.contains(' ')) {
      return false;
    }
    final own = _inNames[lang] ??= {
      for (final name in _several)
        if (name.lang == lang) ...name.folded.split(' '),
    };
    return own.contains(folded) &&
        !word.thing
            .names(lang)
            .any((name) => foldItemWords(name).split(' ').contains(folded));
  }

  /// The words that stand in names of several words, by language.
  final Map<String, Set<String>> _inNames = {};

  /// The names whose words are those of [folded] in either number, the
  /// commonest first.
  List<_Word> _inNumber(String folded) {
    if (folded.isEmpty) return const [];
    final words = folded.split(' ');
    return [
      for (final word in _begin(folded))
        if (word.words.length == words.length && word.isAt(words, 0)) word,
    ]..sort((a, b) => a.thing.rank.compareTo(b.thing.rank));
  }

  /// The names that begin with the first two letters of [folded], which stay
  /// the same in the singular and the plural.
  List<_Word> _begin(String folded) {
    final two = folded.substring(0, math.min(2, folded.length)).trimRight();
    return _two[two] ??= [
      for (final word in _letter[folded.codeUnitAt(0)] ?? const <_Word>[])
        if (word.folded.startsWith(two)) word,
    ];
  }

  final Map<String, List<_Word>> _two = {};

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
          ..._own(_whole(some, lang), lang).map((w) => w.thing),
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
  WordThing? slipped(String text) => _slipped(text)?.thing;

  _Word? _slipped(String text) {
    final folded = foldItemWords(text);
    if (folded.length < 5) return null;
    final plain = folded.replaceAllMapped(_umlaut, (m) => m[1]!);
    final joined = !folded.contains(' ');
    _Word? found;
    var best = folded.length >= 9 ? 3 : 2;
    for (final word in _letter[folded.codeUnitAt(0)] ?? const <_Word>[]) {
      // ("ricemilk" is a slip from "rice milk", not two.)
      final name = joined ? word.joined : word.folded;
      var (slips, whole) = _slips(folded, name, best - 1, begun: false);
      // ("aepfl": an umlaut in two letters is no slip.)
      if (plain != folded && !whole) {
        (slips, whole) = _slips(plain, name, 1, begun: false);
      }
      if (whole && slips < best) {
        best = slips;
        found = word;
        if (best <= 1) break;
      }
    }
    // One off the singular, which no name here is ("zwiebl"), and of a commoner
    // thing ("tomte" is a tomato, no torte).
    if (found != null && best > 1) return found;
    for (final (one, word)
        in _ones[folded.codeUnitAt(0)] ?? const <(String, _Word)>[]) {
      if (folded.endsWith(one[one.length - 1]) &&
          (_slips(folded, one, 1, begun: false).$1 == 1 ||
              plain != folded && _slips(plain, one, 1, begun: false).$1 == 1)) {
        return found == null || word.thing.rank < found.thing.rank
            ? word
            : found;
      }
    }
    return found;
  }

  /// The thing [text] is short for, as people jot things down: a name with
  /// vowels left out and every other letter there ("mlch", "spnt"), or the
  /// beginnings of its words ("jogh natur"). None where it could be two things.
  WordThing? shortened(String text) => _shortened(text)?.thing;

  _Word? _shortened(String text) {
    final folded = foldItemWords(text);
    final short = folded.replaceAll(' ', '');
    if (short.length < 4) return null;
    final parts = folded.split(' ');
    final begun = parts.length > 1 && parts.every((w) => w.length >= 3);
    final found = <WordThing, _Word>{};
    for (final word in _letter[short.codeUnitAt(0)] ?? const <_Word>[]) {
      if (_shortFor(short, word.folded) ||
          begun && _begins(parts, word.folded.split(' '))) {
        found[word.thing] ??= word;
      }
    }
    return found.length == 1 ? found.values.single : null;
  }

  /// The singulars of six letters and more, by their first letter.
  late final Map<int, List<(String, _Word)>> _ones = () {
    final by = <int, List<(String, _Word)>>{};
    final seen = <String>{};
    for (final word in _words) {
      for (final one in _singularOf(word.folded)) {
        if (one.length < 6 || _exact.containsKey(one) || !seen.add(one)) {
          continue;
        }
        (by[one.codeUnitAt(0)] ??= []).add((one, word));
      }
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
  WordThing? kindOf(String text, String lang) =>
      _kindOf(foldItemWords(text), lang)?.thing;

  _Word? _kindOf(String folded, String lang) {
    final words = folded.split(' ');
    if (words.length < 2) return null;
    for (final (i, word) in words.indexed) {
      final whole = _own(_whole(word, lang), lang).firstOrNull?.thing;
      if (whole == null || !_wholes.contains(whole.id)) continue;
      final rest = [...words.take(i), ...words.skip(i + 1)].join(' ');
      final kind = _own(_whole(rest, lang), lang).firstOrNull;
      if (kind != null && kind.thing.category == whole.category) return kind;
    }
    return null;
  }

  static const _wholes = {'cheese', 'bread', 'fish', 'pasta', 'sausage'};

  /// What [query] begins, under the name [lang] shows: a word typed in full
  /// first, then by how common; from three letters also words inside a name;
  /// then the words a slip or two away. One line per thing.
  List<WordMatch> suggest(String query, {required String lang, int limit = 8}) {
    final q = _plain(foldItemWords(query));
    if (q.isEmpty || limit <= 0) return const [];
    // "fresh basil", "bio milch": what follows is the thing.
    final parts = q.split(' ');
    final plain = q.replaceAllMapped(_umlaut, (m) => m[1]!);
    var found = _matches(q, lang);
    if (found.isEmpty && plain != q) found = _matches(plain, lang);
    final (how, rest) = _afterHow(q);
    if (found.isEmpty && how) return suggest(rest, lang: lang, limit: limit);
    // What the line would be linked to comes first (Words.read), then the names
    // in it, or those near it.
    if (found.isEmpty) {
      found = [
        if (_kindOf(q, lang) ?? _fuzzy(q) case final word?) word,
        if (parts.length > 1) ..._part(parts, lang),
      ];
      if (found.isEmpty || parts.length == 1 && q.length >= 4) {
        found.addAll(_nearly(q));
      }
    }
    // A thing of before this list is offered only under its whole name.
    if (named(query, lang) case final thing? when thing.kept) {
      if (_before(q, lang) case final word? when thing.names(lang).isNotEmpty) {
        found = [word, ...found];
      }
    }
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
              ..._own(_whole(some, lang), lang).take(1),
      ];

  /// [words] with the app's own language in front.
  static List<_Word> _own(List<_Word> words, String lang) => [
        ...words.where((w) => w.lang == lang),
        ...words.where((w) => w.lang != lang),
      ];

  static const _notFood = {
    'household', 'personal care', 'health', 'baby', 'pet', 'flowers', //
  };

  /// The things everybody buys are the first so many.
  static const _common = 60;

  List<_Word> _matches(String q, String lang) {
    final starts = <_Word>[], within = <_Word>[];
    final whole = _own(_whole(q, lang), lang);
    final typed = q.split(' ');
    for (final word in _begin(q)) {
      if (word.isAt(typed, 0, begun: true)) starts.add(word);
    }
    if (q.length >= 3) {
      for (final word in _inside[q.substring(0, 2)] ?? const <_Word>[]) {
        for (var at = 1; at + typed.length <= word.words.length; at++) {
          // (Stir-fry vegetables are no fries.)
          final last = at + typed.length == word.words.length;
          if (word.isAt(typed, at, begun: true) &&
              (last || word.folded.contains(' $q'))) {
            within.add(word);
            break;
          }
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
    final begin = q.substring(0, math.min(3, q.length));
    bool traced(_Word w) =>
        w.brand ||
        w.lang == lang ||
        w.thing.rank < _common && (q.length > 3 || w.folded.startsWith(q)) ||
        foldItemWords(w.thing.name(lang))
            .split(' ')
            .any((one) => one.startsWith(begin));
    int at(_Word w) =>
        (w.brand && q.length > 3
            ? 200
            : w.lang == lang
                // ("Schinken" before "Schwammerl", as some call mushrooms.)
                ? w.thing.rank + (w.first ? 0 : 150)
                : 200 + 3 * w.thing.rank + (traced(w) ? 0 : 5000)) +
        (kind == null ||
                w.brand ||
                w.thing.category == kind ||
                // "Haricots verts" are beans, "tea towels" no tea.
                (lang == 'fr' || lang == 'es') &&
                    w.lang == lang &&
                    w.isAt(typed, 0) &&
                    w.words.length > typed.length
            ? 0
            : 10000);
    // ("Müsli" is not the start of a Spanish drumstick, but "pomme" can well be
    // that of the potatoes everybody buys.)
    // Nor is somebody who wrote "milk" after a Milka.
    final said = kind != null && _exact.containsKey(q);
    bool strange(_Word w) => w.brand
        ? said && w.thing.category != kind
        : at(w) >= 10000 && w.lang != lang && w.thing.rank >= 20;
    // A name that shows nothing of what was typed ("Masking tape" for "carro",
    // which begins the Spanish one) is for when no other does, but for what
    // everybody buys ("chees" in a German app).
    final good = [starts, within].any((words) => words.any(traced));
    // And who wrote "ham" is not on the way to a hammer.
    bool longer(_Word w) =>
        said &&
        q.length == 3 &&
        w.words.first.first.length > 3 &&
        !_notFood.contains(kind) &&
        _notFood.contains(w.thing.category);
    List<_Word> inOrder(List<_Word> words) {
      final placed = [
        for (final word in words)
          if (!strange(word) && !longer(word) && (!good || traced(word)))
            (word, at(word)),
      ]..sort((a, b) => a.$2.compareTo(b.$2));
      return [for (final (word, _) in placed) word];
    }

    return [...whole, ...inOrder(starts), ...inOrder(within)];
  }

  /// The name [q] is but for a slip, or is short for.
  _Word? _fuzzy(String q) => _slipped(q) ?? _shortened(q);

  /// What a line [text] that names nothing here is all the same: a slip of the
  /// finger, or short for a name. Never something else than what is offered
  /// first for it: "mince" begins "Minced beef" and is no slip from mint.
  WordThing? fuzzy(String text, String lang) {
    final q = _plain(foldItemWords(text));
    if (q.isEmpty) return null;
    var offered = _matches(q, lang);
    final plain = q.replaceAllMapped(_umlaut, (m) => m[1]!);
    if (offered.isEmpty && plain != q) offered = _matches(plain, lang);
    final (first, rest) = _afterHow(q);
    if (offered.isEmpty && first) return fuzzy(rest, lang);
    final thing = _fuzzy(q)?.thing;
    return offered.isEmpty || offered.first.thing == thing ? thing : null;
  }

  /// Whether [q] begins with a word that only says how, and what follows it.
  static (bool, String) _afterHow(String q) {
    final at = q.indexOf(' ');
    if (at < 0 || !_how.contains(q.substring(0, at))) return (false, q);
    final rest = q.substring(at + 1);
    return (rest.length > 1, rest);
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
      : folded = _plain(foldItemWords(name));
  final WordThing thing;
  final String name, folded, lang;
  final bool brand;

  /// Whether it is the name [lang] shows.
  late final first = thing.names(lang).firstOrNull == name;

  /// [folded] written as one word.
  late final joined = folded.replaceAll(' ', '');

  /// Its words, each in the singular and the plural.
  late final List<List<String>> words = [
    for (final word in folded.split(' '))
      (_numbers[lang] ??= {})[word] ??= numbersOf(word, lang),
  ];
  static final _numbers = <String, Map<String, List<String>>>{};

  /// Whether its words from [at] on are [typed], in either number; the last of
  /// them need only be [begun].
  bool isAt(List<String> typed, int at, {bool begun = false}) {
    if (at + typed.length > words.length) return false;
    for (var i = 0; i < typed.length; i++) {
      final word = typed[i], forms = words[at + i];
      if (word.codeUnitAt(0) != forms.first.codeUnitAt(0)) return false;
      if (!(begun && i == typed.length - 1
          ? forms.any((form) => form.startsWith(word))
          : forms.contains(word))) {
        return false;
      }
    }
    return true;
  }
}

/// [folded] with "avocado's", which folds to two words, as one.
String _plain(String folded) => folded.contains(' s')
    ? folded.replaceAllMapped(_apostrophe, (m) => 's')
    : folded;
final _apostrophe = RegExp(r'(?<=\w[aiouy]) s(?= |$)');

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

/// Words that join the others of a name, and have no number.
const _joins = {
  'a', 'al', 'and', 'au', 'aux', 'con', 'contre', 'd', 'de', 'del', 'den', //
  'der', 'des', 'die', 'do', 'du', 'e', 'en', 'et', 'for', 'fur', 'het', 'im',
  'in', 'l', 'la', 'las', 'le', 'les', 'los', 'met', 'mit', 'no', 'of', 'op',
  'ou', 'para', 'pour', 'qui', 'sans', 'sin', 'sur', 'te', 'to', 'und',
  'van', 'voor', 'with', 'y', 'zu', 'zum', 'zur',
};

/// [word] (folded) of a name in [lang], and what it may be in the other number:
/// "tomatoes" and "tomato", "kaas" and "kazen". A form nobody writes does no
/// harm; one that is another word does, so mass nouns get no "en" ("Eisen").
List<String> numbersOf(String word, String lang) {
  final n = word.length;
  if (n < 2 || _joins.contains(word)) return [word];
  bool ends(String end) => n > end.length && word.endsWith(end);
  String cut(int letters) => word.substring(0, n - letters);
  bool vowel(int at) => 'aeiouy'.contains(word[at]);
  final open = vowel(n - 1);
  final forms = <String>{word};
  switch (lang) {
    case 'en':
      if (ends('ies')) forms.addAll(['${cut(3)}y', cut(1)]);
      if (ends('ves')) forms.addAll(['${cut(3)}f', '${cut(3)}fe', cut(1)]);
      if (ends('oes') || ends('ses') || ends('xes') || ends('hes')) {
        forms.addAll([cut(2), cut(1)]);
        // (As many write them.)
        if (ends('oes')) forms.add('${cut(2)}s');
      } else if (ends('s') && !ends('ss') && !ends('us') && !ends('ies')) {
        forms.add(cut(1));
      }
      if (!ends('s') || ends('ss') || ends('us')) {
        if (ends('y') && !vowel(n - 2)) {
          forms.add('${cut(1)}ies');
        } else if (ends('s') || ends('x') || ends('ch') || ends('sh')) {
          forms.add('${word}es');
        } else {
          forms.add('${word}s');
          if (ends('o')) forms.add('${word}es');
          if (ends('f')) forms.add('${cut(1)}ves');
          if (ends('fe')) forms.add('${cut(2)}ves');
        }
      }
    case 'de':
      if (n >= 4) {
        if (ends('n')) forms.add(cut(1));
        if (ends('en') || ends('er')) forms.add(cut(2));
        if (ends('sse') && word[n - 4] == 'i') forms.add(cut(2));
        if (ends('e') || ends('s') && !ends('ss')) forms.add(cut(1));
      }
      if (ends('is') || ends('as')) {
        forms.add('${word}se');
      } else if (ends('e') || ends('el') || ends('er')) {
        forms.addAll(['${word}n', '${word}s']);
      } else if (open) {
        forms.add('${word}s');
      } else if (!ends('n') || ends('in') || ends('on')) {
        forms.addAll(['${word}e', '${word}s']);
      }
    case 'fr':
      if (ends('s') && !ends('ss') || ends('x')) {
        forms.add(cut(1));
      } else if (ends('au') || ends('eu') || ends('ou')) {
        forms.addAll(['${word}x', '${word}s']);
      } else {
        forms.add('${word}s');
        if (ends('al')) forms.add('${cut(1)}ux');
        if (ends('ail')) forms.add('${cut(2)}ux');
      }
    case 'es':
      if (ends('ces')) forms.add('${cut(3)}z');
      if (ends('es') && !vowel(n - 3)) forms.add(cut(2));
      if (ends('s')) {
        forms.addAll([cut(1), if (ends('es')) '${word}es']);
      } else if (open) {
        forms.add('${word}s');
        if (!ends('a') && !ends('e') && !ends('o')) forms.add('${word}es');
      } else {
        forms.add(ends('z') ? '${cut(1)}ces' : '${word}es');
        if (!ends('z')) forms.add('${word}s');
      }
    case 'nl':
      if (ends('s') && !ends('ss')) forms.add(cut(1));
      if (n >= 6 && ends('eren')) forms.add(cut(4));
      if (n >= 4 && ends('en')) {
        forms.addAll([cut(2), cut(1), ..._dutchSingular(cut(2))]);
      }
      if (n >= 4 && ends('ien')) forms.add(cut(1));
      if (!ends('en')) {
        if (open) {
          forms.addAll(['${word}s', '${word}en']);
          if (ends('e')) forms.add('${word}n');
        } else {
          if (n > 3) forms.add('${word}s');
          final last = word[n - 1];
          final soft = last == 's'
              ? 'z'
              : last == 'f'
                  ? 'v'
                  : last;
          if (n > 3 && vowel(n - 3) && (vowel(n - 2) || word[n - 2] == 'j')) {
            final twice = word[n - 2] == word[n - 3];
            forms.addAll(['${word}en', '${cut(twice ? 2 : 1)}${soft}en']);
          } else {
            forms.addAll(['${word}en', if (vowel(n - 2)) '$word${last}en']);
          }
        }
      }
  }
  return [...forms.where((form) => form.length > 1)];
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
