import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/cook_mode.dart';
import 'package:mitlist/models/recipe_models.dart';

void main() {
  // ---------------------------------------------------------------------------
  // cookScale
  // ---------------------------------------------------------------------------
  group('cookScale', () {
    test('base 0 returns 1.0', () {
      expect(cookScale(0, 4), 1.0);
    });

    test('base -1 returns 1.0', () {
      expect(cookScale(-1, 4), 1.0);
    });

    test('base 4, selected 4 returns 1.0', () {
      expect(cookScale(4, 4), 1.0);
    });

    test('base 4, selected 6 returns 1.5', () {
      expect(cookScale(4, 6), 1.5);
    });

    test('base 2, selected 1 returns 0.5', () {
      expect(cookScale(2, 1), 0.5);
    });
  });

  // ---------------------------------------------------------------------------
  // formatScaledQuantity
  // ---------------------------------------------------------------------------
  group('formatScaledQuantity', () {
    test('300 × 1.0 → "300"', () {
      expect(formatScaledQuantity(300, 1.0), '300');
    });

    test('300 × 1.5 → "450"', () {
      expect(formatScaledQuantity(300, 1.5), '450');
    });

    test('0.5 × 1 → "½"', () {
      expect(formatScaledQuantity(0.5, 1.0), '½');
    });

    test('1.25 × 1 → "1¼"', () {
      expect(formatScaledQuantity(1.25, 1.0), '1¼');
    });

    test('1.5 × 1 → "1½"', () {
      expect(formatScaledQuantity(1.5, 1.0), '1½');
    });

    test('1.75 × 1 → "1¾"', () {
      expect(formatScaledQuantity(1.75, 1.0), '1¾');
    });

    test('0.25 × 1 → "¼"', () {
      expect(formatScaledQuantity(0.25, 1.0), '¼');
    });

    test('0.75 × 1 → "¾"', () {
      expect(formatScaledQuantity(0.75, 1.0), '¾');
    });

    test('0.33 × 1 → "0.33"', () {
      expect(formatScaledQuantity(0.33, 1.0), '0.33');
    });

    test('trailing zeros stripped: 1.20 × 1 → "1.2"', () {
      expect(formatScaledQuantity(1.20, 1.0), '1.2');
    });

    test('trailing .00 stripped: 5.00 × 2 → "10"', () {
      expect(formatScaledQuantity(5.0, 2.0), '10');
    });

    test('2 × 0.5 → "1"', () {
      expect(formatScaledQuantity(2.0, 0.5), '1');
    });
  });

  // ---------------------------------------------------------------------------
  // parseStepDurations
  // ---------------------------------------------------------------------------
  group('parseStepDurations', () {
    test('simmer 10 min → 10 minutes', () {
      final result = parseStepDurations('simmer for 10 min');
      expect(result, [const Duration(minutes: 10)]);
    });

    test('bake 1 hour → 60 minutes', () {
      final result = parseStepDurations('bake for 1 hour');
      expect(result, [const Duration(hours: 1)]);
    });

    test('1 hr 30 min → 90 minutes', () {
      final result = parseStepDurations('cook for 1 hr 30 min');
      expect(result, [const Duration(minutes: 90)]);
    });

    test('1–2 hours → 60 minutes (lower bound)', () {
      final result = parseStepDurations('rest for 1–2 hours');
      expect(result, [const Duration(hours: 1)]);
    });

    test('90 seconds → 90 seconds', () {
      final result = parseStepDurations('blanch for 90 seconds');
      expect(result, [const Duration(seconds: 90)]);
    });

    test('no duration → empty list', () {
      final result = parseStepDurations('stir the mixture well');
      expect(result, isEmpty);
    });

    test('two durations in one step → two entries', () {
      final result = parseStepDurations('cook 10 minutes then rest 5 minutes');
      expect(result.length, 2);
      expect(result[0], const Duration(minutes: 10));
      expect(result[1], const Duration(minutes: 5));
    });

    test('case insensitive: 30 MIN', () {
      final result = parseStepDurations('wait 30 MIN');
      expect(result, [const Duration(minutes: 30)]);
    });

    test('1 hour 30 minutes combined → 90 minutes', () {
      final result = parseStepDurations('braise for 1 hour 30 minutes');
      expect(result, [const Duration(minutes: 90)]);
    });

    // Recipes often write the unit right after the number.
    const unspaced = {
      'cuire 1h30 à 180°': [Duration(minutes: 90)],
      'braise 1h30.': [Duration(minutes: 90)],
      'simmer 20min': [Duration(minutes: 20)],
      'laisser reposer 45mn': [Duration(minutes: 45)],
      'bake 2h': [Duration(hours: 2)],
      '1h 30min ruhen lassen': [Duration(minutes: 90)],
      '1Std. 30Min. backen': [Duration(minutes: 90)],
      'rest 10mins, then 2hrs': [Duration(minutes: 10), Duration(hours: 2)],
      // A bare "s" still needs its space: "1990s" is no timer.
      'a recipe from the 1990s': <Duration>[],
      'blanch 30 s': [Duration(seconds: 30)],
      'add 4mint leaves': <Duration>[],
      'stir 2minced cloves': <Duration>[],
    };
    for (final MapEntry(key: step, value: durations) in unspaced.entries) {
      test('no space before the unit: "$step"', () {
        expect(parseStepDurations(step), durations);
      });
    }
  });

  // ---------------------------------------------------------------------------
  // matchIngredients
  // ---------------------------------------------------------------------------

  RecipeIngredient ing(String id, String name,
          {double qty = 100, String unit = 'g'}) =>
      RecipeIngredient(
        id: id,
        recipeId: 'r1',
        name: name,
        quantity: qty,
        unit: unit,
        rawText: '',
      );

  group('matchIngredients', () {
    test('basic hit', () {
      final ings = [ing('1', 'flour')];
      final matches = matchIngredients('Add the flour and stir.', ings);
      expect(matches.length, 1);
      expect(matches.first.ingredient.name, 'flour');
    });

    test('case-insensitive match', () {
      final ings = [ing('1', 'Flour')];
      final matches = matchIngredients('Add the flour', ings);
      expect(matches.length, 1);
    });

    test('longest-first wins: "red onion" over "onion"', () {
      final ings = [ing('1', 'onion'), ing('2', 'red onion')];
      final matches = matchIngredients('Dice the red onion finely.', ings);
      expect(matches.length, 1);
      expect(matches.first.ingredient.name, 'red onion');
    });

    test('plural match: "eggs" matches ingredient "egg"', () {
      final ings = [ing('1', 'egg')];
      final matches = matchIngredients('Beat the eggs well.', ings);
      expect(matches.length, 1);
    });

    test('no partial-word hit: "flour" must not match "flourish"', () {
      final ings = [ing('1', 'flour')];
      final matches = matchIngredients('Let your creativity flourish.', ings);
      expect(matches, isEmpty);
    });

    test('each region matched once', () {
      final ings = [ing('1', 'flour'), ing('2', 'flour')];
      final matches = matchIngredients('Add flour and more flour.', ings);
      // Two occurrences, two matches (different positions).
      expect(matches.length, 2);
    });

    test('ingredients shorter than 3 chars skipped', () {
      final ings = [ing('1', 'og')]; // 2 chars
      final matches = matchIngredients('Add og to the pot.', ings);
      expect(matches, isEmpty);
    });

    test('matches returned in order of start offset', () {
      final ings = [ing('1', 'butter'), ing('2', 'sugar')];
      final matches = matchIngredients('Mix the sugar and butter.', ings);
      expect(matches.length, 2);
      expect(matches[0].ingredient.name, 'sugar');
      expect(matches[1].ingredient.name, 'butter');
    });
  });
  // "Add 2 minced garlic" showed a 2-minute timer, "4 mint leaves" a
  // 4-minute one and "cut into 4 sections" a 4-second one; German, French,
  // Spanish and Dutch steps, and "1,5", showed none.
  group('parseStepDurations reads whole words in every language', () {
    const cases = <String, List<Duration>>{
      'Add 2 minced garlic': [],
      'Tear in 4 mint leaves': [],
      'Cut into 4 sections': [],
      'Add 4 handfuls of spinach and 3 sauces': [],
      '1 Stunde ruhen lassen': [Duration(hours: 1)],
      '1,5 Stunden backen': [Duration(minutes: 90)],
      '2 Std. gehen lassen': [Duration(hours: 2)],
      '10 Min. köcheln': [Duration(minutes: 10)],
      '20 Minuten garen': [Duration(minutes: 20)],
      '30 Sekunden rühren': [Duration(seconds: 30)],
      'Laisser reposer 1 heure': [Duration(hours: 1)],
      'Cuire 1 h 30 min': [Duration(minutes: 90)],
      'Fouetter 45 secondes': [Duration(seconds: 45)],
      'Hornear 1 hora': [Duration(hours: 1)],
      'Cocer 15 minutos': [Duration(minutes: 15)],
      'Batir 30 segundos': [Duration(seconds: 30)],
      '1 uur laten rijzen': [Duration(hours: 1)],
      '2 uren in de oven': [Duration(hours: 2)],
      '1 minuut roeren': [Duration(minutes: 1)],
      '5 minuten koken': [Duration(minutes: 5)],
      '30 seconden kneden': [Duration(seconds: 30)],
      'Rest 30 s': [Duration(seconds: 30)],
      'Bake 1.5 hours': [Duration(minutes: 90)],
    };
    for (final MapEntry(key: step, value: timers) in cases.entries) {
      test(step, () => expect(parseStepDurations(step), timers));
    }
  });

  // "Chill 1/2 hour" set a 2-hour timer, "1 1/2 hours" too; "½ Stunde" and
  // "45 mn" set none; "1 Std. 30 Min." set two and "cuire 1 h 30" one hour.
  group('parseStepDurations reads fractions and hours with minutes', () {
    const cases = <String, List<Duration>>{
      'Chill 1/2 hour': [Duration(minutes: 30)],
      'Bake 1 1/2 hours': [Duration(minutes: 90)],
      'Bake 1½ hours': [Duration(minutes: 90)],
      '½ Stunde ruhen lassen': [Duration(minutes: 30)],
      'Rest ¼ hour': [Duration(minutes: 15)],
      'Cook 3/4 hour, then 10 minutes': [
        Duration(minutes: 45),
        Duration(minutes: 10),
      ],
      'Backen, 1 Std. 30 Min.': [Duration(minutes: 90)],
      '1 Stunde und 10 Minuten garen': [Duration(minutes: 70)],
      'Hornear 1 hora y 30 minutos': [Duration(minutes: 90)],
      'Bake 1 hour and 15 minutes': [Duration(minutes: 75)],
      'Cuire 1 heure et 20 minutes': [Duration(minutes: 80)],
      'Bak 1 uur en 15 minuten': [Duration(minutes: 75)],
      'Cuire 1 h 30': [Duration(minutes: 90)],
      'Cuire 2 h 15 à feu doux': [Duration(minutes: 135)],
      'Laisser reposer 45 mn': [Duration(minutes: 45)],
    };
    for (final MapEntry(key: step, value: timers) in cases.entries) {
      test(step, () => expect(parseStepDurations(step), timers));
    }
  });

  // "Cuire 20/25 min" threw while cook mode built the step: "20/25" is no
  // fraction a cook writes, so it is no amount. It is a range, read as its
  // lower bound like "20-25 min".
  group('parseStepDurations reads a slash range as its lower bound', () {
    const cases = <String, List<Duration>>{
      'Cuire 20-25 min': [Duration(minutes: 20)],
      'Cuire 20/25 min': [Duration(minutes: 20)],
      'Bake 10/12 minutes': [Duration(minutes: 10)],
      '4/5 min': [Duration(minutes: 4)],
      'Simmer 2 10-15 minutes': [Duration(minutes: 10)],
      'Simmer 2 10/15 minutes': [Duration(minutes: 10)],
      'Bake 1 hour 10/15 minutes': [Duration(minutes: 70)],
      'Chill 1/2 hour': [Duration(minutes: 30)],
    };
    for (final MapEntry(key: step, value: timers) in cases.entries) {
      test(step, () => expect(parseStepDurations(step), timers));
    }
  });
}
