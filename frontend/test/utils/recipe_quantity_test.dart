import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/recipe_quantity.dart';

void main() {
  test('a line without an amount comes back as written at any scale', () {
    expect(formatAmount(0, '', scale: 3, locale: 'en'), '');
    expect(formatAmount(0, 'Prise', scale: 0.5, locale: 'de'), 'Prise');
  });

  test('spelled-out units agree with the number', () {
    expect(formatAmount(1, 'pint', scale: 1.5, locale: 'en'), '1½ pints');
    expect(formatAmount(2, 'ounces', scale: 0.5, locale: 'en'), '1 ounce');
    expect(formatAmount(1, 'Liter', scale: 2, locale: 'de'), '2 Liter');
    expect(formatAmount(1, 'tbsp', scale: 0.25, locale: 'en'), '¾ tsp');
  });

  test('spoons move within the language they were written in', () {
    expect(formatAmount(1, 'c. à s.', scale: 0.5, locale: 'fr'), '1½ c. à c.');
    expect(formatAmount(1, 'cda', scale: 0.5, locale: 'es'), '1½ cdta');
    // Dutch and German share "el"; the reader's language settles it.
    expect(formatAmount(1, 'tl', scale: 3, locale: 'nl'), '1 el');
  });

  test('short unit words cooks write scale like the unit they stand for', () {
    expect(formatAmount(1, 'k', scale: 0.5, locale: 'es'), '500 g');
    expect(formatAmount(2, 'eetl.', scale: 0.5, locale: 'nl'), '1 eetl.');
    expect(formatAmount(1, 'soeplepel', scale: 0.5, locale: 'nl'), '1½ tl');
    expect(formatAmount(1, 'Pr.', scale: 3, locale: 'de'), '3 Pr.');
  });

  test('an unknown unit word is kept and its amount still reads cleanly', () {
    expect(formatAmount(2, 'large', scale: 0.5, locale: 'en'), '1 large');
    expect(formatAmount(1, 'large', scale: 1 / 3, locale: 'en'), '½ large');
  });

  test('a tablespoon is never split in thirds: it reads in teaspoons', () {
    expect(formatAmount(1, 'tbsp', scale: 5 / 3, locale: 'en'), '5 tsp');
    expect(formatAmount(1, 'EL', scale: 5 / 3, locale: 'de'), '5 TL');
    expect(formatAmount(2, 'tbsp', scale: 2 / 3, locale: 'en'), '4 tsp');
  });

  test('teaspoons move up only to a clean amount of the bigger unit', () {
    expect(formatAmount(2, 'tsp', scale: 2, locale: 'en'), '4 tsp');
    expect(formatAmount(3, 'tsp', scale: 1.5, locale: 'en'), '1½ tbsp');
    expect(formatAmount(1, 'TL', scale: 4.5, locale: 'de'), '1½ EL');
  });

  test('from half a cup, cups take whole tablespoons the way a cook writes',
      () {
    expect(formatAmount(7, 'tbsp', scale: 2, locale: 'en'), '¾ cup + 2 tbsp');
    expect(formatAmount(5, 'tbsp', scale: 2, locale: 'en'), '½ cup + 2 tbsp');
    // Under half a cup, tablespoons; a clean cup amount stays in cups.
    expect(formatAmount(3, 'tbsp', scale: 2, locale: 'en'), '6 tbsp');
    expect(formatAmount(0.75, 'cup', scale: 1.5, locale: 'en'), '1⅛ cups');
  });

  test('a range keeps both ends in one unit, promoted together or not', () {
    expect(formatAmount(2, 'tbsp', quantityMax: 3, locale: 'en'), '2–3 tbsp');
    expect(
      formatAmount(2, 'Tbsp', quantityMax: 3, scale: 2, locale: 'en'),
      '4–6 Tbsp',
    );
    expect(
      formatAmount(1 / 3, 'cup', quantityMax: 0.5, scale: 2, locale: 'en'),
      '⅔–1 cup',
    );
    expect(
      formatAmount(1, 'EL', quantityMax: 2, scale: 0.5, locale: 'de'),
      '½–1 EL',
    );
    expect(
      formatAmount(400, 'g', quantityMax: 600, scale: 2, locale: 'de'),
      '0,8–1,2 kg',
    );
    expect(
      formatAmount(8, 'oz', quantityMax: 12, scale: 2, locale: 'en'),
      '16–24 oz',
    );
  });

  test('a range of counts rounds each end; ends that meet are one amount', () {
    expect(
        formatAmount(2, '', quantityMax: 3, scale: 0.5, locale: 'es'), '1–1½');
    expect(formatAmount(2, 'cloves', quantityMax: 3, scale: 2, locale: 'en'),
        '4–6 cloves');
    expect(
        formatAmount(2, '', quantityMax: 2.1, scale: 1.5, locale: 'en'), '3');
  });
}
