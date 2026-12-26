import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/member_names.dart';

void main() {
  test('housemates are called by their first name', () {
    expect(
      shortMemberNames({'a': 'Aylin Demir', 'j': 'Jonas Becker', 'm': 'Mira'}),
      {'a': 'Aylin', 'j': 'Jonas', 'm': 'Mira'},
    );
  });

  test('two people with one first name keep a last initial', () {
    expect(
      shortMemberNames({'1': 'Alex Brandt', '2': 'alex Kim', '3': 'Theo'}),
      {'1': 'Alex B.', '2': 'alex K.', '3': 'Theo'},
    );
  });

  test('a badge says one letter, and two where housemates share it', () {
    expect(
      badgeLetters({'a': 'Aylin Demir', 'j': 'Jonas Becker', 'm': 'mira'}),
      {'a': 'A', 'j': 'J', 'm': 'M'},
    );
    // Where the first names first differ.
    expect(
      badgeLetters({'1': 'Ana Costa', '2': 'Alex Kim', '3': 'Ben Adler'}),
      {'1': 'An', '2': 'Al', '3': 'B'},
    );
    expect(
      badgeLetters({'1': 'Ana Costa', '2': 'Anja Mohr'}),
      {'1': 'Aa', '2': 'Aj'},
    );
    // One first name twice: the last names tell them apart.
    expect(
      badgeLetters({'1': 'Alex Brandt', '2': 'alex van Kim'}),
      {'1': 'AB', '2': 'AK'},
    );
    // Nothing does.
    expect(badgeLetters({'1': 'Sam', '2': 'Sam'}), {'1': 'Sa', '2': 'Sa'});
    expect(badgeLetters({'1': '', '2': '🦊 Fox'}), {'1': '?', '2': '🦊'});
  });
}
