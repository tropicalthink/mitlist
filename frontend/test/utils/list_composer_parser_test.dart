import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/list_composer_parser.dart';

void main() {
  group('parseComposerItem', () {
    test('plain name → quantity 1, no unit', () {
      final r = parseComposerItem('milk');
      expect(r.name, 'milk');
      expect(r.quantity, 1);
      expect(r.unit, '');
    });

    test('multi-word name with no leading number stays whole', () {
      final r = parseComposerItem('almond milk');
      expect(r.name, 'almond milk');
      expect(r.quantity, 1);
      expect(r.unit, '');
    });

    test('leading integer is parsed as quantity', () {
      final r = parseComposerItem('2 milk');
      expect(r.name, 'milk');
      expect(r.quantity, 2);
      expect(r.unit, '');
    });

    test('quantity + unit + name', () {
      final r = parseComposerItem('2 kg flour');
      expect(r.name, 'flour');
      expect(r.quantity, 2);
      expect(r.unit, 'kg');
    });

    test('comma decimals are accepted', () {
      final r = parseComposerItem('1,5 l water');
      expect(r.name, 'water');
      expect(r.quantity, 1.5);
      expect(r.unit, 'l');
    });

    test('multi-word name after quantity + unit', () {
      final r = parseComposerItem('3 cans black beans');
      expect(r.name, 'black beans');
      expect(r.quantity, 3);
      expect(r.unit, 'cans');
    });

    test('non-positive quantity falls back to whole string', () {
      final r = parseComposerItem('0 milk');
      expect(r.name, '0 milk');
      expect(r.quantity, 1);
      expect(r.unit, '');
    });

    test('over-long second token is not treated as a unit', () {
      final r = parseComposerItem('2 supercalifragilistic apples');
      expect(r.quantity, 2);
      expect(r.unit, '');
      expect(r.name, 'supercalifragilistic apples');
    });

    test('second token containing a digit is not a unit', () {
      final r = parseComposerItem('2 x3 widgets');
      expect(r.quantity, 2);
      expect(r.unit, '');
      expect(r.name, 'x3 widgets');
    });

    test('quantity with trailing whitespace and no name falls back', () {
      final r = parseComposerItem('5   ');
      expect(r.name, '5');
      expect(r.quantity, 1);
    });
  });

  group('an amount after the name', () {
    test('with a unit', () {
      final r = parseComposerItem('milk 2 l');
      expect((r.name, r.quantity, r.unit), ('milk', 2, 'l'));
      final f = parseComposerItem('Mehl 1,5kg');
      expect((f.name, f.quantity, f.unit), ('Mehl', 1.5, 'kg'));
    });

    test('with an x', () {
      expect(parseComposerItem('eggs x6').quantity, 6);
      expect(parseComposerItem('eggs 6x').quantity, 6);
      expect(parseComposerItem('eggs 6x').name, 'eggs');
    });

    test('a bare number at the end is part of the name', () {
      final r = parseComposerItem('nappies size 4');
      expect((r.name, r.quantity), ('nappies size 4', 1));
    });
  });

  group('splitComposerItems', () {
    test('a pasted list, one item per line, bullets dropped', () {
      expect(
        splitComposerItems('- Milk\n• eggs\n\n1. Bread\n[ ] 2 kg flour\n'),
        ['Milk', 'eggs', 'Bread', '2 kg flour'],
      );
    });

    test('a dictated list split at its commas and its last "and"', () {
      expect(splitComposerItems('Milk, eggs and bread'),
          ['Milk', 'eggs', 'bread']);
      expect(splitComposerItems('Milch, Eier und Brot'),
          ['Milch', 'Eier', 'Brot']);
    });

    test('one name stays whole', () {
      expect(splitComposerItems('Mac and cheese'), ['Mac and cheese']);
      expect(splitComposerItems('1,5 kg flour'), ['1,5 kg flour']);
      expect(splitComposerItems('Tomatoes'), ['Tomatoes']);
    });

    test('a sentence with a comma is not a list', () {
      const note = 'Ask Sam, the one from the bakery on the corner';
      expect(splitComposerItems(note), [note]);
    });
  });

  // The add line read any short second word as a unit: "2 oat milk" was two
  // "oat" of milk. Only a unit the app's languages write is one.
  group('a second word is a unit only when it is one', () {
    for (final (text, name, quantity) in [
      ('2 oat milk', 'oat milk', 2.0),
      ('3 Bio Eier', 'Bio Eier', 3.0),
      ('2 rote Zwiebeln', 'rote Zwiebeln', 2.0),
      ('4 pommes vertes', 'pommes vertes', 4.0),
      ('2 aguacates maduros', 'aguacates maduros', 2.0),
      ('6 grote eieren', 'grote eieren', 6.0),
    ]) {
      test('"$text" is $quantity × $name', () {
        final r = parseComposerItem(text);
        expect(r.name, name);
        expect(r.quantity, quantity);
        expect(r.unit, '');
      });
    }

    for (final (text, unit, name) in [
      ('500 g Mehl', 'g', 'Mehl'),
      ('2 KG flour', 'KG', 'flour'),
      ('3 cans black beans', 'cans', 'black beans'),
      ('2 bottles red wine', 'bottles', 'red wine'),
      ('2 Stück Butter', 'Stück', 'Butter'),
      ('1 Pck. Hefe', 'Pck.', 'Hefe'),
      ('2 Dosen Tomaten', 'Dosen', 'Tomaten'),
      ('2 Flaschen Wasser', 'Flaschen', 'Wasser'),
      ('1 Bund Petersilie', 'Bund', 'Petersilie'),
      ('3 boîtes de thon', 'boîtes', 'thon'),
      ('2 latas atún', 'latas', 'atún'),
      ('2 blikken tomaten', 'blikken', 'tomaten'),
      ('1 fles wijn', 'fles', 'wijn'),
      ('2 cups flour', 'cups', 'flour'),
      ('1 tbsp olive oil', 'tbsp', 'olive oil'),
    ]) {
      test('"$text" has the unit $unit', () {
        final r = parseComposerItem(text);
        expect(r.unit, unit);
        expect(r.name, name);
      });
    }

    test('"2 x milk" is two of milk', () {
      final r = parseComposerItem('2 x milk');
      expect(r.name, 'milk');
      expect(r.quantity, 2);
      expect(r.unit, '');
    });
  });

  // "2 cans of beans" was two cans of "of beans": the word joining a unit to
  // its thing is not part of the thing's name.
  group('a connector after a unit is not part of the name', () {
    for (final (text, unit, name) in [
      ('2 cans of beans', 'cans', 'beans'),
      ('200 g de farine', 'g', 'farine'),
      ("100 g d'amandes", 'g', 'amandes'),
      ('1 l d’huile', 'l', 'huile'),
      ('2 pots de la confiture', 'pots', 'confiture'),
      ("1 bouteille de l'eau", 'bouteille', 'eau'),
      ('2 latas de atún', 'latas', 'atún'),
      ('100 g del queso', 'g', 'queso'),
      ('2 pakken van melk', 'pakken', 'melk'),
      ('2 Dosen von Tomaten', 'Dosen', 'Tomaten'),
    ]) {
      test('"$text" is $unit of $name', () {
        final r = parseComposerItem(text);
        expect(r.unit, unit);
        expect(r.name, name);
      });
    }

    test('without a unit the word stays', () {
      expect(parseComposerItem('2 of everything').name, 'of everything');
      expect(parseComposerItem('3 de Pommes').name, 'de Pommes');
    });
  });

  // Units written out in full, in each of the app's languages.
  group('spelled-out units', () {
    for (final (text, unit, name) in [
      ('2 Esslöffel Zucker', 'Esslöffel', 'Zucker'),
      ('3 Teelöffel Salz', 'Teelöffel', 'Salz'),
      ('1 Päckchen Backpulver', 'Päckchen', 'Backpulver'),
      ('2 Tassen Mehl', 'Tassen', 'Mehl'),
      ('1 Kasten Wasser', 'Kasten', 'Wasser'),
      ('1 Netz Zwiebeln', 'Netz', 'Zwiebeln'),
      ('2 Rollen Küchenpapier', 'Rollen', 'Küchenpapier'),
      ('1 Tafel Schokolade', 'Tafel', 'Schokolade'),
      ('2 cuillères de sucre', 'cuillères', 'sucre'),
      ("2 c. à soupe d'huile", 'c. à soupe', 'huile'),
      ('1 cuillère à café de sel', 'cuillère à café', 'sel'),
      ('1 brique lait', 'brique', 'lait'),
      ('1 barquette de fraises', 'barquette', 'fraises'),
      ('2 tazas de harina', 'tazas', 'harina'),
      ('1 docena de huevos', 'docena', 'huevos'),
      ('1 cartón de leche', 'cartón', 'leche'),
      ('3 rebanadas pan', 'rebanadas', 'pan'),
      ('2 kopjes bloem', 'kopjes', 'bloem'),
      ('1 krat bier', 'krat', 'bier'),
      ('1 pot pindakaas', 'pot', 'pindakaas'),
      ('2 rollen keukenpapier', 'rollen', 'keukenpapier'),
      ('2 pounds beef', 'pounds', 'beef'),
      ('8 ounces cheese', 'ounces', 'cheese'),
      ('1 gallon milk', 'gallon', 'milk'),
      ('2 pints cream', 'pints', 'cream'),
      ('1 quart stock', 'quart', 'stock'),
      ('1 carton eggs', 'carton', 'eggs'),
      ('2 loaves bread', 'loaves', 'bread'),
      ('1 head lettuce', 'head', 'lettuce'),
      ('2 sticks butter', 'sticks', 'butter'),
      ('1 tub yogurt', 'tub', 'yogurt'),
      ('4 rolls paper towels', 'rolls', 'paper towels'),
      ('2 kilograms rice', 'kilograms', 'rice'),
      ('250 milliliters cream', 'milliliters', 'cream'),
      ('1 dozen eggs', 'dozen', 'eggs'),
    ]) {
      test('"$text" has the unit $unit', () {
        final r = parseComposerItem(text);
        expect(r.unit, unit);
        expect(r.name, name);
      });
    }
  });

  // "1 1/2 cups flour" was 1 × "1/2 cups flour", and "1/2 cup milk" or
  // "½ tsp salt" had no amount at all, so recipes never scaled them.
  group('a fraction is an amount', () {
    for (final (text, quantity, unit, name) in [
      ('1/2 cup milk', 0.5, 'cup', 'milk'),
      ('1 1/2 cups flour', 1.5, 'cups', 'flour'),
      ('½ tsp salt', 0.5, 'tsp', 'salt'),
      ('1½ cups sugar', 1.5, 'cups', 'sugar'),
      ('1 ½ cups sugar', 1.5, 'cups', 'sugar'),
      ('¾ l Milch', 0.75, 'l', 'Milch'),
      ('⅓ cup oil', 1 / 3, 'cup', 'oil'),
      ('2 1/2 lemons', 2.5, '', 'lemons'),
      ('1/4 onion', 0.25, '', 'onion'),
      ('1,5 kg Kartoffeln', 1.5, 'kg', 'Kartoffeln'),
    ]) {
      test('"$text" is $quantity $unit $name', () {
        final r = parseComposerItem(text);
        expect(r.quantity, closeTo(quantity, 1e-9));
        expect(r.unit, unit);
        expect(r.name, name);
      });
    }

    for (final text in ['1/2', '1 1/2', '1/0 cake', '½']) {
      test('"$text" is a name', () {
        final r = parseComposerItem(text);
        expect(r.name, text);
        expect(r.quantity, 1);
      });
    }
  });

  // "12/5 dentist" was the dentist 2.4 times. A fraction is an amount only
  // as a cook writes one: under 1, in halves, thirds, quarters or eighths.
  group('a date or another ratio is not an amount', () {
    for (final text in [
      '12/5 dentist',
      '3/12 birthday party',
      '24/12 Weihnachten',
      '3/2 pick up parcel',
      '1/5 rent',
    ]) {
      test('"$text" is a name', () {
        final r = parseComposerItem(text);
        expect(r.name, text);
        expect(r.quantity, 1);
        expect(r.unit, '');
      });
    }

    // Nor is it the end of a whole number: "2 12/5" is 2 of "12/5 dentist".
    for (final (text, quantity, name) in [
      ('2 12/5 dentist', 2.0, '12/5 dentist'),
      ('1 3/2 cake', 1.0, '3/2 cake'),
    ]) {
      test('"$text" is $quantity × "$name"', () {
        final r = parseComposerItem(text);
        expect(r.quantity, quantity);
        expect(r.name, name);
      });
    }

    for (final (text, quantity) in [
      ('3/4 cup milk', 0.75),
      ('5/8 tsp salt', 0.625),
      ('2/3 onion', 2 / 3),
      ('2 3/4 cups flour', 2.75),
    ]) {
      test('"$text" is still $quantity', () {
        expect(parseComposerItem(text).quantity, closeTo(quantity, 1e-9));
      });
    }
  });

  test('a picked suggestion keeps the amount typed before it', () {
    expect(composerQuery('2 mil'), 'mil');
    expect(composerWithName('2 mil', 'Milk'), '2 Milk');
    expect(composerWithName('500 g flo', 'Flour'), '500 g Flour');
    expect(composerWithName('eg x6', 'Eggs'), 'Eggs x6');
    expect(composerWithName('oat mil', 'Oat milk'), 'Oat milk');
    expect(composerWithName('', 'Milk'), 'Milk');
    // Of several, the one being typed.
    expect(composerQuery('milk, eggs, 2 bre'), 'bre');
    expect(composerQuery('milk, '), '');
    expect(composerQuery('1,5 kg flo'), 'flo');
    expect(
        composerWithName('milk, eggs, 2 bre', 'Bread'), 'milk, eggs, 2 Bread');
  });
}
