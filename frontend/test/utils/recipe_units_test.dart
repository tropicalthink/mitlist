import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/recipe_units.dart';
import 'package:mitlist/utils/recipe_units_data.dart';

const _contract = '../contracts/recipes/units.json';
const _data = 'lib/utils/recipe_units_data.dart';

void main() {
  test('the app reads the same unit table as the server', () {
    final json = File(_contract).readAsStringSync();
    if (Platform.environment['RECIPE_UNITS_WRITE'] == '1') {
      File(_data).writeAsStringSync(
        '// Generated from contracts/recipes/units.json, the server\'s ingredient unit\n'
        '// lexicon (IngredientUnits). Do not edit: run\n'
        '// RECIPE_UNITS_WRITE=1 flutter test test/utils/recipe_units_test.dart\n'
        "const recipeUnitsJson = r'''\n$json''';\n",
      );
      return;
    }
    expect(recipeUnitsJson, json,
        reason: '$_data is stale: run RECIPE_UNITS_WRITE=1 flutter test '
            'test/utils/recipe_units_test.dart');
  });

  group('ingredientUnit', () {
    test('knows a unit however a page in any of five languages writes it', () {
      for (final (written, code) in [
        ('g', 'g'),
        ('Kg', 'kg'),
        ('EL', 'tbsp'),
        ('Esslöffel', 'tbsp'),
        ('c. à s.', 'tbsp'),
        ('c.à.s', 'tbsp'),
        ('cucharadita', 'tsp'),
        ('Teelöffel', 'tsp'),
        ('fl. oz.', 'fl oz'),
        ('Zehen', 'clove'),
        ('Stück', 'piece'),
      ]) {
        expect(ingredientUnit(written)?.code, code, reason: written);
      }
    });

    test('says what a unit measures and whether it stands alone', () {
      expect(ingredientUnit('ml')?.kind, UnitKind.volume);
      expect(ingredientUnit('lb')?.kind, UnitKind.mass);
      expect(ingredientUnit('Dose')?.kind, UnitKind.count);
      expect(ingredientUnit('Prise')?.loose, isTrue);
      expect(ingredientUnit('g')?.loose, isFalse);
    });

    test('no unit and an unknown word are not units', () {
      expect(ingredientUnit(''), isNull);
      expect(ingredientUnit('Schale'), isNull);
    });
  });

  group('convertUnitAmount', () {
    test('converts within mass and within volume', () {
      expect(convertUnitAmount(500, from: 'g', to: 'kg'), 0.5);
      expect(convertUnitAmount(1.5, from: 'kg', to: 'Gramm'), 1500);
      expect(convertUnitAmount(1, from: 'tsp', to: 'EL'), closeTo(1 / 3, 1e-9));
      expect(convertUnitAmount(1, from: 'cup', to: 'ml'), 240);
    });

    test('a count adds to a count, with or without a word for it', () {
      expect(convertUnitAmount(2, from: '', to: ''), 2);
      expect(convertUnitAmount(2, from: '', to: 'Stück'), 2);
      expect(convertUnitAmount(1, from: 'cans', to: 'Dose'), 1);
      expect(convertUnitAmount(1, from: 'Schale', to: 'schale'), 1);
    });

    test('refuses what does not add up', () {
      expect(convertUnitAmount(1, from: 'tbsp', to: 'g'), isNull);
      expect(convertUnitAmount(3, from: 'cloves', to: ''), isNull);
      expect(convertUnitAmount(1, from: 'pinch', to: 'g'), isNull);
      expect(convertUnitAmount(1, from: 'Schale', to: 'g'), isNull);
    });
  });
}
