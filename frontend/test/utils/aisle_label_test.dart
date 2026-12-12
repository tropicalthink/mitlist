import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/utils/aisle_label.dart';

void main() {
  final de = lookupAppLocalizations(const Locale('de'));

  test('every aisle a shipped store layout names has words', () {
    final asset =
        jsonDecode(File('assets/grocery/store_aisles.json').readAsStringSync())
            as Map;
    final names = {
      for (final row in asset['aisles'] as List) (row as Map)['aisle'] as String
    };
    expect(names.difference(kShippedAisleKeys.keys.toSet()), isEmpty,
        reason: 'a new shipped aisle needs a key in kShippedAisleKeys');
    for (final code in AppLocalizations.supportedLocales) {
      final l10n = lookupAppLocalizations(code);
      for (final name in names) {
        expect(aisleLabel(l10n, name), isNotEmpty);
      }
    }
  });

  test("a store's aisle reads in the reader's language", () {
    expect(aisleLabel(de, 'Fresh Produce'), 'Obst und Gemüse');
    expect(aisleLabel(de, 'Produits laitiers'), 'Milchprodukte');
    expect(aisleLabel(de, 'Frutería'), 'Obst');
    expect(aisleLabel(lookupAppLocalizations(const Locale('nl')), 'Gemüse'),
        'Groente');
    expect(aisleLabel(lookupAppLocalizations(const Locale('fr')), 'Lácteos'),
        'Produits laitiers');
  });

  test("a scan's category aisle reads as a word, a household's as written", () {
    expect(aisleLabel(de, 'dairy'), 'Milchprodukte');
    expect(aisleLabel(de, 'Regal 3'), 'Regal 3');
    expect(aisleLabel(de, 'Dairy'), 'Dairy');
    expect(aisleLabel(de, 'candles'), 'candles');
  });
}
