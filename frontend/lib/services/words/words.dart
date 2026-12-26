// What the app knows about words: the names in [WordList], and [WordModel] for
// everything nobody wrote down.
import 'dart:math' as math;
import 'dart:typed_data';

import '../../utils/item_glyph.dart';
import 'word_list.dart';
import 'word_model.dart';

export 'word_list.dart' show WordMatch, WordThing, singularsOf;

/// What a line is: the thing it surely names, and its category. Null is "do not
/// know", which is better than a guess: a wrong picture or a wrong link is
/// worse than none.
typedef WordReading = ({WordThing? thing, String? category});

/// [text] with the letters its figures look like, or null when none stands
/// where only a letter can ("500g", "7up", "Filter 3").
String? lettersFor(String text) {
  const like = {'0': 'o', '1': 'i', '3': 'e', '4': 'a', '5': 's', '8': 'b'};
  final plain = text.replaceAllMapped(
      RegExp(r'\b(?=0\p{L}{2}|\p{L})[\p{L}013458]*\p{L}[\p{L}013458]*\b',
          unicode: true),
      (m) => m[0]!.replaceAllMapped(RegExp('[013458]'), (d) => like[d[0]!]!));
  return plain == text ? null : plain;
}

class Words {
  Words(WordList list,
      {this.model, this.sureOfCategory = 0.98, this.likeEnough = 0.75})
      : _list = (() => list);

  Words._shipped()
      : _list = (() => WordList.shipped),
        sureOfCategory = 0.98,
        likeEnough = 0.75;

  /// The app's own. Its list is there at once; [model] and the kept names come
  /// with [loadWords] (word_assets.dart), and until then a word the list does
  /// not have is one nobody knows.
  static final shipped = Words._shipped();

  /// Read when first asked for: a launch onto Home asks for no word.
  late final WordList list = _list();
  final WordList Function() _list;
  WordModel? model;

  /// From how sure on a guess is said, tuned on test/fixtures/words_bar_tune.
  final double sureOfCategory;

  /// How like a thing has to be to be offered for words it does not have.
  final double likeEnough;

  WordReading read(String text, {required String lang}) {
    final found = _read(text, lang);
    if (found.thing != null) return found;
    // "M1lk": a figure a reader or a finger put where a letter was.
    final plain = lettersFor(text);
    if (plain == null) return found;
    final other = _read(plain, lang);
    return other.thing == null ? found : other;
  }

  WordReading _read(String text, String lang) {
    final named = list.named(text, lang);
    if (named != null) return (thing: named, category: named.category);
    final kind = list.kindOf(text, lang);
    if (kind != null) return (thing: kind, category: kind.category);
    final guess = model?.guess(text);
    final slipped = list.fuzzy(text, lang);
    // A slip of the finger, if the letters as they stand do not say
    // something else.
    if (slipped != null &&
        (guess == null ||
            guess.categoryChance < sureOfCategory ||
            guess.chances[slipped.category]! > 0.1)) {
      return (thing: slipped, category: slipped.category);
    }
    final sure = guess != null && guess.categoryChance >= sureOfCategory;
    return (thing: null, category: sure ? guess.category : null);
  }

  /// The category to file the line [text] under when it is linked to nothing:
  /// its aisle, its picture. Empty where that is not sure, or nothing one buys.
  String kindOf(String text, {required String lang}) {
    if (model == null) return '';
    if (_kinds.length > 2000) _kinds.clear();
    return _kinds[(lang, text)] ??= read(text, lang: lang).category ?? '';
  }

  final Map<(String, String), String> _kinds = {};

  /// What [typed] begins; where no name does, the things that lie nearest.
  List<WordMatch> suggest(String typed, {required String lang, int limit = 8}) {
    final found = list.suggest(typed, lang: lang, limit: limit);
    if (found.isNotEmpty) return found;
    return [
      for (final (thing, _) in nearest(typed, limit: 3))
        (thing: thing, name: thing.name(lang), said: '', brand: false),
    ].take(limit).toList(growable: false);
  }

  /// The things whose names lie nearest to [text], the likest first.
  List<(WordThing, double)> nearest(String text, {int limit = 3}) {
    final folded = foldItemWords(text);
    if (folded.length < 4) return const [];
    final model = this.model;
    if (model == null) return const [];
    final at = model.place(folded);
    final length = _length(at);
    if (length == 0) return const [];
    _place(model, list.things.length);
    final dim = model.dim, places = _places!;
    final near = <(WordThing, double)>[];
    for (final thing in list.things) {
      var like = 0.0;
      final row = thing.rank * dim;
      for (var i = 0; i < dim; i++) {
        like += places[row + i] * at[i];
      }
      like /= length;
      if (like >= likeEnough) near.add((thing, like));
    }
    near.sort((a, b) => b.$2.compareTo(a.$2));
    return near.take(limit).toList(growable: false);
  }

  /// Where each thing lies: the middle of its names, all of length one. The
  /// first [_placed] of them so far.
  Float32List? _places;
  var _placed = 0;

  void _place(WordModel model, int until) {
    final dim = model.dim;
    final out = _places ??= Float32List(list.things.length * dim);
    for (; _placed < math.min(until, list.things.length); _placed++) {
      final row = _placed * dim;
      final sum = Float32List.sublistView(out, row, row + dim);
      for (final lang in kWordLanguages) {
        for (final name in list.things[_placed].names(lang)) {
          final at = model.place(foldItemWords(name));
          final length = _length(at);
          if (length == 0) continue;
          for (var i = 0; i < dim; i++) {
            sum[i] += at[i] / length;
          }
        }
      }
      final length = _length(sum);
      if (length == 0) continue;
      for (var i = 0; i < dim; i++) {
        sum[i] /= length;
      }
    }
  }

  /// Works out where things lie a little at a time, so neither the first
  /// [nearest] nor this costs a frame.
  Future<void> warm() async {
    final slice = Stopwatch();
    while (model != null && _placed < list.things.length) {
      slice
        ..reset()
        ..start();
      while (_placed < list.things.length && slice.elapsedMilliseconds < 2) {
        _place(model!, _placed + 4);
      }
      await Future<void>.delayed(const Duration(milliseconds: 6));
    }
  }

  static double _length(Float32List v) {
    var sum = 0.0;
    for (final x in v) {
      sum += x * x;
    }
    return math.sqrt(sum);
  }
}
