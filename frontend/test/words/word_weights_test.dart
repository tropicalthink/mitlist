import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/words/word_list.dart';

void main() {
  final list = WordList.shipped;
  double sum(Map<String, double> w) => w.values.reduce((a, b) => a + b);

  test('without a history the common things are the likely ones', () {
    final w = list.weights();
    expect(sum(w), closeTo(1, 1e-6));
    expect(w['Milk']! > 5 * w['Dragon fruit']!, isTrue);
  });

  test('what a household writes leads, and what else it may call it follows',
      () {
    final w = list.weights(household: {'Tomate': 30, 'Fassi': 30, 'Milch': 1});
    expect(sum(w), closeTo(1, 1e-6));
    expect(w.keys.take(2), ['Fassi', 'Tomate']);
    expect(w['Fassi'], greaterThan(0.25));
    // Its plural, and the same thing in the other languages.
    final cold = list.weights();
    expect(w['Tomaten']! > 5 * cold['Tomaten']!, isTrue);
    expect(w['Milch'], greaterThan(cold['Milch']!));
  });

  test('one line written once says little yet', () {
    final w = list.weights(household: {'Fassi': 1});
    expect(w['Fassi'], lessThan(0.05));
    expect(list.weights(household: const {'': 3, 'x': 0}).length,
        list.weights().length);
  });
}
