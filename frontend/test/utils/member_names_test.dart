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
}
