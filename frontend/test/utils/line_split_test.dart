import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/line_split.dart';

void main() {
  test('reads the receipt lines the scan writes into the notes', () {
    final lines =
        parseExpenseLines('OATLY HAFER 2.19\nMILCH 1L 1,09\nPFAND -0.75\n'
            'Thanks for shopping');
    expect(
        [for (final l in lines) l.name], ['OATLY HAFER', 'MILCH 1L', 'PFAND']);
    expect([for (final l in lines) l.cents], [219, 109, -75]);
    expect(parseExpenseLines('Dinner 30.00'), isEmpty,
        reason: 'one line is not an itemised expense');
  });

  test('the parts add up to the total, lines scaled to it', () {
    const lines = [
      ExpenseLine('Milk', 100),
      ExpenseLine('Oat milk', 200),
      ExpenseLine('Beer', 301),
    ];
    final parts = lineSplitAmounts(
        lines,
        [
          {'mo', 'ana'},
          {'ana'},
          {'mo'},
        ],
        1000);
    expect(parts.values.fold<int>(0, (a, b) => a + b), 1000);
    // Mo: 50 + 301 = 351 of 601; Ana: 50 + 200 = 250 of 601.
    expect(parts['mo'], 584);
    expect(parts['ana'], 416);
  });

  test('the person who keeps the list does not own the milk', () {
    const evidence = LineEvidence(addedBy: {
      'c:milk': {'mo': 6},
      'c:bread': {'mo': 4},
      'c:oat': {'ana': 3},
    });
    expect(
        defaultLinePeople(
            keys: ['c:milk'], members: ['mo', 'ana'], evidence: evidence),
        {'mo', 'ana'});
    expect(
        defaultLinePeople(
            keys: ['c:oat'], members: ['mo', 'ana'], evidence: evidence),
        {'ana'});
  });

  test('what the household chose last time wins, for people still here', () {
    const evidence = LineEvidence(
      addedBy: {
        'c:oat': {'ana': 3},
      },
      chosen: {
        'c:oat': {'mo', 'ana'},
        'beer': {'kim'},
      },
    );
    expect(
        defaultLinePeople(
            keys: ['c:oat'], members: ['mo', 'ana'], evidence: evidence),
        {'mo', 'ana'});
    expect(
        defaultLinePeople(
            keys: ['beer'], members: ['mo', 'ana'], evidence: evidence),
        {'mo', 'ana'},
        reason: 'Kim has left; everyone it is');
  });

  test(
      'a discount shared by someone with no other line still adds up to the total',
      () {
    // Ana's oat milk, Mo's bread, and the receipt's discount for everyone:
    // Cy's part of the discount alone is less than nothing.
    const lines = [
      ExpenseLine('Oat milk', 249),
      ExpenseLine('Bread', 300),
      ExpenseLine('Rabatt', -50),
    ];
    final parts = lineSplitAmounts(
        lines,
        [
          {'ana'},
          {'mo'},
          {'ana', 'mo', 'cy'},
        ],
        499);
    expect(parts.values.fold<int>(0, (a, b) => a + b), 499);
    expect(parts.containsKey('cy'), isFalse,
        reason: 'nobody owes less than nothing');
  });
}
