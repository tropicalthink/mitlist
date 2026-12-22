import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/utils/recipe_nutrition.dart';

String _plain(String s) => s.replaceAll('\u{a0}', ' ');

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final de = lookupAppLocalizations(const Locale('de'));

  test('an imported recipe reads in the reader\'s language', () {
    final n = RecipeNutrition.fromMap({
      'calories': '417 kcal',
      'carbohydrateContent': '10 g',
      'fatContent': '26 g',
      'proteinContent': '33 g',
      'saturatedFatContent': '7.4 g',
      'sodiumContent': '1,331 mg',
      'servingSize': '1 serving',
    });
    expect(_plain(n.mainLine(en)),
        '417 kcal · 33 g protein · 10 g carbs · 26 g fat');
    expect(_plain(n.moreLine(en)), '7.4 g saturated fat · 1,331 mg sodium');
    expect(n.heading(en), 'Nutrition per serving');
    expect(_plain(n.mainLine(de)),
        '417 kcal · 33 g Eiweiß · 10 g Kohlenhydrate · 26 g Fett');
    expect(_plain(n.moreLine(de)),
        '7,4 g gesättigte Fettsäuren · 1.331 mg Natrium');
  });

  test('energy is read however the page writes it', () {
    for (final (written, want) in [
      ('1743', '1,743 kcal'),
      ('435 calories', '435 kcal'),
      ('488kcals', '488 kcal'),
      ('1,039 kcal', '1,039 kcal'),
      ('1500 kJ', '359 kcal'),
      ('1500 kJ / 358 kcal', '358 kcal'),
      ('kcal: 358', '358 kcal'),
      ('312,5 kcal', '313 kcal'),
      ('298 Kalorien', '298 kcal'),
      ('298 calorías', '298 kcal'),
    ]) {
      expect(
          _plain(RecipeNutrition.fromMap({'calories': written}).mainLine(en)),
          want,
          reason: written);
    }
  });

  test('weights with decimal commas, other units or none', () {
    for (final (key, written, want) in [
      ('fatContent', '150,8g', '151 g fat'),
      ('fatContent', '7,9', '7.9 g fat'),
      ('fatContent', '12 grams fat', '12 g fat'),
      ('sodiumContent', '830', '830 mg sodium'),
      ('sodiumContent', '1.2 g', '1.2 g sodium'),
      ('sodiumContent', '143 milligrams', '143 mg sodium'),
    ]) {
      final n = RecipeNutrition.fromMap({key: written});
      expect(_plain(n.allInOne(en)), want, reason: '$key $written');
    }
    expect(RecipeNutrition.fromMap({'fatContent': '12 %'}).isEmpty, isTrue);
  });

  test('the heading says what the values are for', () {
    String heading(String size) =>
        _plain(RecipeNutrition.fromMap({'calories': '325', 'servingSize': size})
            .heading(en));
    expect(heading(''), 'Nutrition per serving');
    expect(heading('4 Portionen'), 'Nutrition per serving');
    expect(heading('1 Person'), 'Nutrition per serving');
    expect(heading('2 pancakes'), 'Nutrition per serving (2 pancakes)');
    expect(heading('100 g'), 'Nutrition per 100 g');
  });

  test('all zeros, junk and old recipes without any show nothing', () {
    for (final json in ['{}', '', '[1]', 'not json']) {
      expect(RecipeNutrition.parse(json).isEmpty, isTrue, reason: json);
    }
    expect(
        RecipeNutrition.fromMap({'calories': '0 kcal', 'fatContent': '0 g'})
            .isEmpty,
        isTrue);
  });

  test('a person\'s own words stay as they are', () {
    final n =
        RecipeNutrition.parse(RecipeNutrition.noteJson('520 kcal, light'));
    expect(n.mainLine(en), '520 kcal, light');
    expect(n.moreLine(en), '');
    expect(n.heading(en), 'Nutrition');
  });
}
