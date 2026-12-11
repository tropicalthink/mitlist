import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/recipe_ingredient_line.dart';

void main() {
  group('a typed recipe line keeps the amount the person wrote', () {
    test('"1 kg flour" is 1 kg of flour', () {
      final i = ingredientFromLine('1 kg flour');
      expect((i.quantity, i.unit, i.name), ('1', 'kg', 'flour'));
    });

    test('"1 egg" is one egg', () {
      final i = ingredientFromLine('1 egg');
      expect((i.quantity, i.name), ('1', 'egg'));
    });

    test('"2 eggs" and "1,5 l milk" keep their amounts', () {
      expect(ingredientFromLine('2 eggs').quantity, '2');
      final milk = ingredientFromLine('1,5 l milk');
      expect((milk.quantity, milk.unit, milk.name), ('1.5', 'l', 'milk'));
    });

    test('a line without a number has no amount', () {
      final i = ingredientFromLine('salt');
      expect((i.quantity, i.name), ('', 'salt'));
      expect(ingredientFromLine('fresh basil').quantity, '');
    });
  });
}
