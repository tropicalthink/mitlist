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
}
