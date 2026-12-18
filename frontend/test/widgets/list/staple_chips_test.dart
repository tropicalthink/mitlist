import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/utils/item_glyph.dart';
import 'package:mitlist/widgets/list/staple_chips.dart';

void main() {
  test('the row keeps three: the next staple fills a taken place', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    expect(staplesToOffer(l10n, {}), ['Milk', 'Bread', 'Eggs']);
    expect(staplesToOffer(l10n, {'bread'}), ['Milk', 'Eggs', 'Butter']);
    expect(staplesToOffer(l10n, {'milk', 'bread', 'eggs', 'butter'}),
        ['Bananas', 'Coffee']);
  });

  for (final lang in ['en', 'de', 'fr', 'es', 'nl']) {
    test('every staple has its picture in $lang', () {
      final l10n = lookupAppLocalizations(Locale(lang));
      for (final word in stapleWords(l10n)) {
        expect(itemGlyphFor(name: word), isNotNull, reason: word);
      }
    });
  }
}
