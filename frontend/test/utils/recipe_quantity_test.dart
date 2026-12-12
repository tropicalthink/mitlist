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

  test('an unknown unit word is kept and its amount still reads cleanly', () {
    expect(formatAmount(2, 'large', scale: 0.5, locale: 'en'), '1 large');
    expect(formatAmount(1, 'large', scale: 1 / 3, locale: 'en'), '½ large');
  });
}
