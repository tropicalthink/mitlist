// The word layer on the bar: BAR_MISSES=n prints what it got wrong on the tune
// half, BAR_HALF=tune leaves the holdout alone.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/words/word_list.dart';
import 'package:mitlist/services/words/word_model.dart';
import 'package:mitlist/services/words/word_names.dart';
import 'package:mitlist/services/words/words.dart';
import 'package:mitlist/utils/item_glyph.dart';

import 'bar.dart';

class NewWords implements BarSubject {
  NewWords(this.words);
  final Words words;
  String lang = 'en';
  final List<int> spent = [];

  @override
  Future<void> read(String lang) async => this.lang = lang;

  BarItem item(WordThing t) =>
      (id: t.id, en: t.names('en'), own: t.names(lang));

  @override
  Future<BarAnswer> answer(String text) async {
    final r = words.read(text, lang: lang);
    // What ItemIcon draws.
    final glyph = itemGlyphFor(
        canonicalItemId: r.thing?.id, name: text, category: r.category ?? '');
    return BarAnswer(
        link: r.thing == null ? null : item(r.thing!),
        category: r.category,
        picture: glyph?.glyph.emoji,
        kindPicture: glyph?.match == ItemGlyphMatch.category);
  }

  @override
  Future<List<BarItem>> suggest(String typed) async {
    final watch = Stopwatch()..start();
    final found = words.suggest(typed, lang: lang, limit: 4);
    spent.add(watch.elapsedMicroseconds);
    return [for (final m in found) item(m.thing)];
  }
}

void main() {
  test('the word layer on the bar', () async {
    final watch = Stopwatch()..start();
    double set(String name, double otherwise) =>
        double.parse(Platform.environment[name] ?? '$otherwise');
    final words = Words(
      WordList.parse(kWordNames)
        ..keep(Platform.environment['KEPT'] == '0'
            ? ''
            : File('assets/words/kept.tsv').readAsStringSync()),
      model: WordModel.read(
          File(Platform.environment['MODEL'] ?? 'assets/words/model.bin')
              .readAsBytesSync()
              .buffer
              .asByteData()),
      sureOfCategory: set('CAT', 0.95),
      likeEnough: set('LIKE', 0.75),
    );
    print('loaded in ${watch.elapsedMilliseconds} ms');
    final trained = wordsMet();
    final subject = NewWords(words);
    final half = Platform.environment['BAR_HALF'];
    for (final h in half == null ? ['tune', 'holdout'] : [half]) {
      final r = await runBar(subject, loadBar(h),
          known: (t) => trained.contains(foldItemWords(t)));
      r.report('NEW $h');
      final n = int.parse(Platform.environment['BAR_MISSES'] ?? '0');
      if (n > 0) print((r.misses..shuffle()).take(n).join('\n'));
    }
    final spent = subject.spent..sort();
    print('suggest median ${spent[spent.length ~/ 2]} us, '
        'p95 ${spent[spent.length * 95 ~/ 100]} us');
  });
}
