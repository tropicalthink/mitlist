import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/utils/expense_history_guess.dart';

void main() {
  Expense past(String description, Map<String, int> owed,
          {String category = 'utilities', DateTime? date}) =>
      Expense(
        id: '$description-${date?.day}',
        groupId: 'g',
        payerId: 'me',
        amount: owed.values.fold(0, (a, b) => a + b),
        baseAmount: owed.values.fold(0, (a, b) => a + b),
        fxRate: 1,
        description: description,
        category: category,
        currency: 'EUR',
        notes: '',
        date: date ?? DateTime(2026, 3, 1),
        createdAt: date ?? DateTime(2026, 3, 1),
        splits: [
          for (final e in owed.entries)
            Split(
              id: e.key,
              expenseId: description,
              userId: e.key,
              amount: e.value,
              isSettled: false,
              createdAt: DateTime(2026, 3, 1),
            ),
        ],
      );

  test('rent split 3:2 last month comes back as shares', () {
    final guess = guessFromHistory('Rent', [
      past('Rent', {'me': 60000, 'sam': 40000}),
    ])!;

    expect(guess.category, 'utilities');
    expect(guess.split!.mode, 'shares');
    expect(guess.split!.weights, {'me': 3, 'sam': 2});
  });

  test('the newest one wins, so a correction teaches it', () {
    final guess = guessFromHistory('netflix', [
      past('Netflix', {'me': 500, 'sam': 500, 'ana': 500},
          category: 'other', date: DateTime(2026, 1, 1)),
      past('Netflix', {'me': 750, 'sam': 750},
          category: 'entertainment', date: DateTime(2026, 2, 1)),
    ])!;

    expect(guess.category, 'entertainment');
    expect(guess.split!.mode, 'equal');
    expect(guess.split!.weights.keys, unorderedEquals(['me', 'sam']));
  });

  test('digits and punctuation do not make another expense', () {
    expect(
        guessFromHistory('Lidl 12.03.', [
          past('lidl', {'me': 1000})
        ]),
        isNotNull);
    expect(
        guessFromHistory('Aldi', [
          past('Lidl', {'me': 1000})
        ]),
        isNull);
  });

  test('an awkward ratio comes back as percentages adding to 100%', () {
    final split = splitPatternOf(
        past('Internet', {'me': 3333, 'sam': 3333, 'ana': 3334}).splits)!;
    expect(split.mode, 'equal', reason: 'a cent apart is equal');

    final odd =
        splitPatternOf(past('Power', {'me': 1234, 'sam': 8766}).splits)!;
    expect(odd.mode, 'percentage');
    expect(odd.weights.values.fold<int>(0, (a, b) => a + b), 10000);
    expect(odd.weights['me'], 1234);
  });

  test('"other" is not a guess', () {
    expect(
        guessFromHistory('Stuff', [
          past('Stuff', {'me': 100}, category: 'other')
        ])!
            .category,
        isNull);
  });

  test('an equal split between everyone around then means everyone', () {
    final rent =
        past('Rent', {'me': 500, 'sam': 500}, date: DateTime(2026, 11, 1));
    // Ana joined after November's rent: everyone, so she is in it now.
    final guess = guessFromHistory('Rent', [
      rent,
      past('Pizza', {'me': 500, 'ana': 500}, date: DateTime(2026, 11, 20)),
    ])!;
    expect(guess.split!.everyoneThen, isTrue);

    // Kim was around and was left out: not everyone, Kim stays out.
    final leftOut = guessFromHistory('Rent', [
      rent,
      past('Pizza', {'me': 500, 'kim': 500}, date: DateTime(2026, 10, 3)),
    ])!;
    expect(leftOut.split!.everyoneThen, isFalse);
  });
}
