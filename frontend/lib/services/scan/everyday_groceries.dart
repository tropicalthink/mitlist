// What the add line offers in the frame of a keystroke, and the questions the
// app asks of words, answered by the word list (lib/services/words/): on the
// first screen of a first launch, with nothing read or fetched.
import '../../utils/item_glyph.dart' show foldItemWords;
import '../canonical_display.dart' show groceryDisplayLang;
import '../words/words.dart';

/// One match of what was typed.
class EverydayGrocery {
  const EverydayGrocery({
    required this.canonicalItemId,
    required this.name,
    this.brand = false,
  });

  /// A name of its own beside the thing's: Milka and Lindt are both chocolate,
  /// and two different lines.
  final bool brand;

  /// The catalog item, or null where the catalog has none.
  final String? canonicalItemId;

  /// The word as people write it, in the reader's language.
  final String name;
}

/// What [query] begins, in the reader's language [lang] ([WordList.suggest]).
List<EverydayGrocery> everydayGroceries(
  String query, {
  required String lang,
  int limit = 8,
}) =>
    [
      for (final match
          in Words.shipped.suggest(query, lang: lang, limit: limit))
        EverydayGrocery(
          canonicalItemId: match.thing.id,
          name: match.name,
          brand: match.brand,
        ),
    ];

/// Whether [name] names something on the list, in any language, in the
/// singular or the plural.
bool isEverydayWord(String name) => Words.shipped.list.has(name);

/// Whether [name] is written as the list writes it.
bool isEverydayName(String name) => Words.shipped.list.has(name, exactly: true);

/// Whether [a] and [b] are the same thing on a list in other words: the
/// singular and the plural ("tomato", "Tomatoes"), another word for it
/// ("zucchini", "courgettes"), or the same word in another language ("milk",
/// "Milch"). "Beans" and "Kidney beans" are not.
bool sameEverydayThing(String a, String b) {
  // "Filter 3" and "Filter 4", which folding leaves without their numbers.
  if (_figures(a) != _figures(b)) return false;
  final one = foldItemWords(a), other = foldItemWords(b);
  if (one.isEmpty || other.isEmpty) return false;
  if (one == other) return true;
  if (Words.shipped.list.same(a, b, groceryDisplayLang) case final same?) {
    return same;
  }
  final wordsA = one.split(' '), wordsB = other.split(' ');
  if (wordsA.length != wordsB.length) return false;
  for (final (i, word) in wordsA.indexed) {
    if (word != wordsB[i] &&
        !singularsOf(word).contains(wordsB[i]) &&
        !singularsOf(wordsB[i]).contains(word)) {
      return false;
    }
  }
  return true;
}

String _figures(String name) => name.replaceAll(_notDigits, '');
final _notDigits = RegExp(r'\D+');

/// The word for the thing [canonicalItemId] in [lang].
String? everydayName(String canonicalItemId, String lang) =>
    Words.shipped.list[canonicalItemId]?.names(lang).firstOrNull;
