import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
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
    List<StepDuration> waits(String text) => parseStepDurations(text);
    StepDuration min(int low, [int? high]) => StepDuration(
        Duration(minutes: low), high == null ? null : Duration(minutes: high));

    test('simmer 10 min → 10 minutes', () {
      expect(waits('simmer for 10 min'), [min(10)]);
    });

    test('bake 1 hour → 60 minutes', () {
      expect(waits('bake for 1 hour'), [min(60)]);
    });

    test('1 hr 30 min → one 90-minute wait', () {
      expect(waits('cook for 1 hr 30 min'), [min(90)]);
    });

    test('a range keeps both ends: 1–2 hours', () {
      expect(waits('rest for 1–2 hours'), [min(60, 120)]);
    });

    test('90 seconds → 90 seconds', () {
      expect(waits('blanch for 90 seconds'),
          [const StepDuration(Duration(seconds: 90))]);
    });

    test('no duration → empty list', () {
      expect(waits('stir the mixture well'), isEmpty);
    });

    test('two durations in one step → two entries', () {
      expect(waits('cook 10 minutes then rest 5 minutes'), [min(10), min(5)]);
    });

    test('case insensitive: 30 MIN', () {
      expect(waits('wait 30 MIN'), [min(30)]);
    });

    test('1 hour 30 minutes combined → 90 minutes', () {
      expect(waits('braise for 1 hour 30 minutes'), [min(90)]);
    });

    test('reads waits in every app language', () {
      final cases = <String, List<StepDuration>>{
        '10 Minuten köcheln lassen': [min(10)],
        'ca. 1 Stunde im Ofen backen': [min(60)],
        '10-12 Min. backen': [min(10, 12)],
        'cuire 1 heure 30 à couvert': [min(90)],
        "laisser mijoter jusqu'à 20 min": [min(20)],
        'hornear de 10 a 15 minutos': [min(10, 15)],
        'laat 15 minuten rusten': [min(15)],
        'kook het 1 uur op laag vuur': [min(60)],
        'rest for ½ hour': [min(30)],
        'braise 1½ hours': [min(90)],
        'unos cinco minutos': [min(5)],
        '45 minutos o una hora': [min(45, 60)],
        'laat een minuut of 8 bakken': [min(8)],
        'eine halbe Stunde ruhen lassen': [min(30)],
        'laissez reposer une demi-heure': [min(30)],
        'Ahora enrollamos el pan': [],
        'dip a second wrapper; une seconde arche': [],
      };
      cases.forEach((text, expected) {
        expect(waits(text), expected, reason: text);
      });
    });
  });

  group('formatStepDuration', () {
    final en = lookupAppLocalizations(const Locale('en'));
    final de = lookupAppLocalizations(const Locale('de'));
    const tenToTwelve =
        StepDuration(Duration(minutes: 10), Duration(minutes: 12));

    test('a range shows both ends in the reader\'s words', () {
      expect(formatStepDuration(tenToTwelve, en), '10–12 min');
      expect(formatStepDuration(tenToTwelve, de), '10–12 Min.');
    });

    test('hours and minutes read as one length', () {
      const ninety = StepDuration(Duration(minutes: 90));
      expect(formatStepDuration(ninety, en), '1 h 30 min');
      expect(formatStepDuration(ninety, de), '1 Std. 30 Min.');
    });

    test('a range of half hours stays in hours', () {
      const wait = StepDuration(Duration(hours: 3), Duration(minutes: 210));
      expect(formatStepDuration(wait, en), '3–3½ h');
    });
  });

  group('formatCountdown', () {
    test('minutes and seconds, then hours in front', () {
      expect(formatCountdown(const Duration(minutes: 4, seconds: 5)), '04:05');
      expect(formatCountdown(const Duration(hours: 1, minutes: 5)), '1:05:00');
    });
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

    test('one-letter names are skipped, two-letter ones are not', () {
      expect(matchIngredients('Add x to the pot.', [ing('1', 'x')]), isEmpty);
      final matches = matchIngredients('Das Öl erhitzen.', [ing('1', 'Öl')]);
      expect(matches.single.ingredient.name, 'Öl');
    });

    test('finds an ingredient in every app language', () {
      final cases = <String, (String, String)>{
        'Zwiebeln fein würfeln.': ('Zwiebel', 'Zwiebeln'),
        'Épluchez les oignons.': ('oignon', 'oignons'),
        'Picamos las cebollas.': ('cebolla', 'cebollas'),
        'Snijd de uien fijn.': ('ui', 'uien'),
        'Die Äpfel schälen.': ('Apfel', 'Äpfel'),
        'Dice the onion finely.': ('red onion', 'onion'),
        'Season with salt.': ('salt and pepper', 'salt'),
        'Die Knoblauchzehe hacken.': ('Knoblauch', 'Knoblauchzehe'),
        'Die Sahne steif schlagen.': ('Schlagsahne', 'Sahne'),
        'Ajoutez les œufs.': ('oeufs', 'œufs'),
      };
      cases.forEach((text, c) {
        final (name, word) = c;
        final hits = matchIngredients(text, [ing('1', name)]);
        expect(hits, hasLength(1), reason: text);
        expect(text.substring(hits.single.start, hits.single.end), word,
            reason: text);
      });
    });

    test('a shared or purpose word does not name an ingredient', () {
      final broth = [ing('1', 'vegetable or chicken broth')];
      expect(
          matchIngredients('Cook the vegetables until soft.', broth), isEmpty);
      final baguette = [ing('1', 'Baguette zum Aufbacken')];
      final hits = matchIngredients(
          'Die Baguettes im Ofen 10 Minuten backen.', baguette);
      expect(hits.map((h) => h.start), ['Die '.length]);
    });

    test('a word only part of another word is no hit in English', () {
      final ings = [ing('1', 'butter'), ing('2', 'onion')];
      expect(
          matchIngredients('Spread the buttercream; use a tablespoon.', ings),
          isEmpty);
    });

    test('matches returned in order of start offset', () {
      final ings = [ing('1', 'butter'), ing('2', 'sugar')];
      final matches = matchIngredients('Mix the sugar and butter.', ings);
      expect(matches.length, 2);
      expect(matches[0].ingredient.name, 'sugar');
      expect(matches[1].ingredient.name, 'butter');
    });
  });
}
