import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/grocery_merge.dart';

void main() {
  group('planGroceryAdd', () {
    test('tops up the same grocery item under its own name and unit', () {
      final add = planGroceryAdd(
        const [GroceryLine(name: 'Zwiebel', canonicalItemId: 'onion')],
        name: 'Zwiebeln',
        amount: 2,
        canonicalItemId: 'onion',
      )!;
      expect(add.into, 0);
      expect((add.name, add.unit, add.amount), ('Zwiebel', '', 2.0));
    });

    test('converts into the unit of the line it tops up', () {
      const lines = [
        GroceryLine(name: 'Mehl', unit: 'kg', canonicalItemId: 'flour'),
        GroceryLine(name: 'Butter', unit: 'tbsp'),
      ];
      final flour = planGroceryAdd(lines,
          name: 'Weizenmehl',
          amount: 500,
          unit: 'g',
          canonicalItemId: 'flour')!;
      expect((flour.into, flour.unit, flour.amount), (0, 'kg', 0.5));
      final butter =
          planGroceryAdd(lines, name: 'butter', amount: 1, unit: 'TL')!;
      expect((butter.into, butter.name, butter.amount), (1, 'Butter', 0.333));
    });

    test('a spoon is never summed into grams: a line of its own', () {
      final add = planGroceryAdd(
        const [GroceryLine(name: 'Flour', unit: 'g', canonicalItemId: 'flour')],
        name: 'flour',
        amount: 2,
        unit: 'tbsp',
        canonicalItemId: 'flour',
      )!;
      expect(add.into, isNull);
      expect((add.name, add.unit, add.amount, add.canonicalItemId),
          ('flour', 'tbsp', 2.0, 'flour'));
    });

    test('an unmeasured or loose ingredient is covered by any line of it', () {
      const lines = [
        GroceryLine(name: 'Salz', unit: 'kg', canonicalItemId: 'salt'),
      ];
      expect(
          planGroceryAdd(lines,
              name: 'salt',
              amount: 1,
              canonicalItemId: 'salt',
              measured: false),
          isNull);
      expect(planGroceryAdd(lines, name: 'Salz', amount: 1, unit: 'Prise'),
          isNull);
    });

    test('something new is a new line carrying its grocery item', () {
      final add = planGroceryAdd(
        const [GroceryLine(name: 'Milk', unit: 'l')],
        name: 'Eggs',
        amount: 6,
        canonicalItemId: 'eggs',
      )!;
      expect(add.into, isNull);
      expect(
          (add.name, add.amount, add.canonicalItemId), ('Eggs', 6.0, 'eggs'));
    });
  });

  test('sameGroceryLine matches the grocery item, else the name', () {
    const lines = [
      GroceryLine(name: 'Zwiebel', canonicalItemId: 'onion'),
      GroceryLine(name: 'Black  Pepper', unit: 'g'),
    ];
    expect(sameGroceryLine(lines, name: 'Onions', canonicalItemId: 'onion'), 0);
    expect(sameGroceryLine(lines, name: 'black pepper '), 1);
    expect(sameGroceryLine(lines, name: 'Salt'), isNull);
  });
}
