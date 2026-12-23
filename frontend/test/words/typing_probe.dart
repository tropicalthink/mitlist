// What somebody types who wants one of the commonest things: every name of it,
// in the singular and the plural, letter by letter from the third. What fails
// is counted; typing_test.dart holds the counts.
import 'dart:io';

import 'package:mitlist/services/words/word_list.dart';
import 'package:mitlist/services/words/words.dart';
import 'package:mitlist/utils/item_glyph.dart' show foldItemWords;

const kProbeLanguages = ['en', 'de', 'fr', 'es', 'nl'];

/// One name of a thing as somebody may write it, folded.
typedef Written = ({WordThing thing, String lang, String text});

/// The other number of a word, by language (intelligence/words/forms.py).
Map<String, Map<String, String>> readNumbers(File file) {
  final numbers = {for (final l in kProbeLanguages) l: <String, String>{}};
  for (final line in file.readAsLinesSync()) {
    final [lang, word, other] = line.split('\t');
    numbers[lang]![word] = other;
  }
  return numbers;
}

/// What only joins the words of a name: nobody changes what follows it.
const _joins = {
  'de', 'd', 'du', 'des', 'del', 'a', 'au', 'aux', 'al', 'con', 'en', 'para', //
  'pour', 'met', 'mit', 'voor', 'fur', 'of', 'with', 'for', 'and', 'sin', 'sans'
};

/// [name] with each of its words in the one number and the other.
Set<String> inBothNumbers(String name, Map<String, String> other) {
  var forms = [''];
  var joined = false;
  for (final word in foldItemWords(name).split(' ')) {
    joined = joined || _joins.contains(word);
    forms = [
      for (final form in forms)
        for (final w in {word, if (!joined) other[word] ?? word}) '$form $w',
    ];
  }
  return {for (final form in forms) form.trim()};
}

/// Every name of the [things] commonest things, as people write them.
List<Written> writtenNames(
    WordList list, Map<String, Map<String, String>> numbers,
    {int things = 400}) {
  final all = <Written>{};
  for (final thing in list.things.take(things)) {
    for (final lang in kProbeLanguages) {
      for (final name in thing.names(lang)) {
        for (final text in inBothNumbers(name, numbers[lang]!)) {
          all.add((thing: thing, lang: lang, text: text));
        }
      }
    }
  }
  return all.toList();
}

class TypingCount {
  /// Beginnings of names typed, and those that do not offer the thing.
  int typed = 0;
  final List<String> notOffered = [];

  /// Names typed in full, those read as something else or nothing, and those
  /// read as something else than the first thing offered.
  int whole = 0;
  final List<String> notRead = [], disagree = [];

  /// Names and their first words in all five apps, read as one thing with
  /// another offered first.
  int anywhere = 0;
  final List<String> disagreeAnywhere = [];

  /// Offers in another language that show no trace of what was typed, below
  /// good ones.
  int offers = 0;
  final List<String> strange = [];
}

TypingCount countTyping(Words words, List<Written> names) {
  final count = TypingCount();
  // A word that is the name of two things in one language can mean either.
  final means = <(String, String), Set<String>>{};
  for (final name in names) {
    (means[(name.lang, name.text)] ??= {}).add(name.thing.id);
  }
  final offered = <(String, String), List<WordMatch>>{};
  List<WordMatch> offer(String text, String lang) =>
      offered[(lang, text)] ??= words.suggest(text, lang: lang);
  final seen = <(String, String, String)>{};
  for (final (:thing, :lang, :text) in names) {
    for (var n = 3; n <= text.length; n++) {
      final typed = text.substring(0, n);
      if (typed.endsWith(' ') || !seen.add((lang, typed, thing.id))) continue;
      count.typed++;
      if (!offer(typed, lang).any((m) => m.thing.id == thing.id)) {
        count.notOffered.add('$lang $typed: ${thing.id} ($text), offered '
            '${offer(typed, lang).map((m) => m.name).join(', ')}');
      }
    }
    count.whole++;
    final read = words.read(text, lang: lang).thing;
    final first = offer(text, lang).firstOrNull?.thing;
    if (read == null || !means[(lang, text)]!.contains(read.id)) {
      count.notRead.add('$lang $text: ${thing.id}, read ${read?.id}');
    }
    if (read?.id != first?.id) {
      count.disagree.add('$lang $text: read ${read?.id}, offered ${first?.id}');
    }
  }
  final texts = {
    for (final name in names) ...[name.text, name.text.split(' ').first],
  }..removeWhere((text) => text.length < 3);
  for (final lang in kProbeLanguages) {
    for (final text in texts) {
      count.anywhere++;
      final read = words.read(text, lang: lang).thing;
      final first = offer(text, lang).firstOrNull?.thing;
      if (read != null && read.id != first?.id) {
        count.disagreeAnywhere
            .add('$lang $text: read ${read.id}, offered ${first?.id}');
      }
    }
  }
  for (final MapEntry(key: (lang, typed), value: matches) in offered.entries) {
    if (typed.length < 3) continue;
    bool traced(WordMatch m) =>
        m.brand ||
        m.name == m.said ||
        m.thing.rank < 60 &&
            (typed.length > 3 || foldItemWords(m.said).startsWith(typed)) ||
        foldItemWords(m.name)
            .split(' ')
            .any((w) => w.startsWith(typed.substring(0, 3)));
    final good = matches.indexWhere(traced);
    for (final (i, match) in matches.indexed) {
      count.offers++;
      if (good >= 0 &&
          i > good &&
          !traced(match) &&
          !words.list.names(match.thing, typed)) {
        count.strange.add('$lang $typed: ${match.name} (${match.said})');
      }
    }
  }
  return count;
}
