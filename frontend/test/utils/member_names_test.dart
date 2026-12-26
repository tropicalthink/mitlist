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

  test('a badge says the first and last initial, one letter for one name', () {
    expect(
      badgeLetters({'a': 'Aylin Demir', 'j': 'Jonas Becker', 'm': 'mira'}),
      {'a': 'AD', 'j': 'JB', 'm': 'M'},
    );
  });

  test('two who would wear the same are told apart by their first names', () {
    expect(
      badgeLetters({'1': 'Ana', '2': 'Alex', '3': 'Ben Adler'}),
      {'1': 'An', '2': 'Al', '3': 'BA'},
    );
    // At the first place where they differ.
    expect(
      badgeLetters({'1': 'Ana Costa', '2': 'Anja Conti', '3': 'Al Moser'}),
      {'1': 'Aa', '2': 'Aj', '3': 'AM'},
    );
    // One is the beginning of the other.
    expect(badgeLetters({'1': 'Al', '2': 'Ali'}), {'1': 'A', '2': 'Ai'});
    // Nothing tells them apart but their colours.
    expect(
      badgeLetters({'1': 'Sam Ortiz', '2': 'sam Otto'}),
      {'1': 'SO', '2': 'SO'},
    );
    expect(badgeLetters({'1': '', '2': '🦊 Fox'}), {'1': '?', '2': '🦊F'});
  });
}
