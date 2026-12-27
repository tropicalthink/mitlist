import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/l10n/first/first_words_of_app.dart';
import 'package:mitlist/utils/item_glyph.dart';
import 'package:mitlist/widgets/list/staple_chips.dart';

void main() {
  test('the row keeps three: the next staple fills a taken place', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    expect(
        staplesToOffer(FirstWordsOfApp(l10n), {}), ['Milk', 'Bread', 'Eggs']);
    expect(staplesToOffer(FirstWordsOfApp(l10n), {'bread'}),
        ['Milk', 'Eggs', 'Butter']);
    expect(
        staplesToOffer(
            FirstWordsOfApp(l10n), {'milk', 'bread', 'eggs', 'butter'}),
        ['Bananas', 'Coffee']);
  });

  for (final lang in ['en', 'de', 'fr', 'es', 'nl']) {
    test('every staple has its picture in $lang', () {
      final l10n = lookupAppLocalizations(Locale(lang));
      for (final word in stapleWords(FirstWordsOfApp(l10n))) {
        expect(itemGlyphFor(name: word), isNotNull, reason: word);
      }
    });
  }
}
