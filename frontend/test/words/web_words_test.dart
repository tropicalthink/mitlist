import 'dart:io';
import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_language.dart';
import 'package:mitlist/l10n/first/first_words_of_app.dart';
import 'package:mitlist/services/words/word_names.dart';
import 'package:mitlist/utils/item_glyph.dart';
import 'package:mitlist/utils/item_glyph_words.dart';
import 'package:mitlist/utils/item_pictures.dart';
import 'package:mitlist/widgets/list/staple_chips.dart';

import '../../tool/gen_web_words.dart';

void main() {
  test('a browser knows the things a phone knows', () {
    final text = File('web/known_words.txt').readAsStringSync();
    expect(text == webWords(), isTrue,
        reason: 'run dart run tool/gen_web_words.dart');
    // As known_words_web.dart takes it apart.
    final end = text.indexOf('\n\n');
    expect(text.substring(end + 2), kWordNames);
    final read = ItemPictures.parse(text.substring(0, end));
    expect(read.romance, kItemPictures.romance);
    expect(read.words.length, kItemPictures.words.length);
    for (final (i, words) in read.words.indexed) {
      final its = kItemPictures.words[i];
      expect((words.glyph, words.words, words.form),
          (its.glyph, its.words, its.form));
      expect(
          identical(words.glyph, kKindOnly), identical(its.glyph, kKindOnly));
    }
  });

  test('what the first list offers has its picture before that', () {
    for (final language in ['en', 'de', 'fr', 'es', 'nl']) {
      final words =
          stapleWords(FirstWordsOfApp(appLocalizationsFor(Locale(language))));
      final pictures = kStaplePictures.entries.toList();
      for (final (i, word) in words.indexed) {
        expect(pictures[i].key.split('|'), contains(foldItemWords(word)));
        expect(pictures[i].value, itemGlyphFor(name: word)?.glyph);
      }
    }
  });
}
