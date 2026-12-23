// What the app knows about words: the names in [WordList], and [WordModel] for
// everything nobody wrote down.
import 'dart:math' as math;
import 'dart:typed_data';

import '../../utils/item_glyph.dart';
import 'word_list.dart';
import 'word_model.dart';

export 'word_list.dart' show WordMatch, WordThing;

/// What a line is: the thing it surely names, its category, its picture. Null
/// is "do not know", which is better than a guess: a wrong picture or a wrong
/// link is worse than none.
typedef WordReading = ({WordThing? thing, String? category, String? picture});

class Words {
  Words(this.list,
      {this.model,
      this.sureOfCategory = 0.9,
      this.sureOfPicture = 0.9,
      this.likeEnough = 0.75});

  /// The app's own. Its list is there at once; [model] and the kept names come
  /// with [loadWords] (word_assets.dart), and until then a word the list does
  /// not have is one nobody knows.
  static final shipped = Words(WordList.shipped);

  final WordList list;
  WordModel? model;

  /// From how sure on a guess is said, tuned on test/fixtures/words_bar_tune.
  final double sureOfCategory, sureOfPicture;

  /// How like a thing has to be to be offered for words it does not have.
  final double likeEnough;

  WordReading read(String text, {required String lang}) {
    final named = list.named(text, lang);
    if (named != null) {
      return (
        thing: named,
        category: named.category,
        picture: _picture(named, text)
      );
    }
    final guess = model?.guess(text);
    final slipped = list.slipped(text);
    // A slip of the finger, if the letters as they stand do not say
    // something else.
    if (slipped != null &&
        (guess == null ||
            guess.categoryChance < sureOfCategory ||
            guess.chances[slipped.category]! > 0.1)) {
      return (
        thing: slipped,
        category: slipped.category,
        picture: _picture(slipped, text)
      );
    }
    if (guess == null) return (thing: null, category: null, picture: null);
    final category =
        guess.categoryChance >= sureOfCategory ? guess.category : null;
    return (
      thing: null,
      category: category,
      picture: _byName(text, category) ??
          (guess.pictureChance >= sureOfPicture ? guess.picture : null),
    );
  }

  static String? _picture(WordThing thing, String text) =>
      thing.picture.isNotEmpty ? thing.picture : _byName(text, thing.category);

  /// The picture the hand-made table of words has for [text], which the model
  /// learned from and does not quite reach.
  static String? _byName(String text, String? category) {
    final found = itemGlyphFor(name: text, category: category ?? '');
    return found?.match == ItemGlyphMatch.item ? found!.glyph.emoji : null;
  }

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

  /// Works out where things lie a little at a time, so the first [nearest]
  /// costs no frame.
  Future<void> warm() async {
    while (model != null && _placed < list.things.length) {
      _place(model!, _placed + 40);
      await Future<void>.delayed(const Duration(milliseconds: 4));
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
