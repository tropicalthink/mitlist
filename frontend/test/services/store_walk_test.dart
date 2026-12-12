import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/store_walk.dart';

void main() {
  const walk = [
    'produce',
    'bakery',
    'meat',
    'dairy',
    'frozen',
    'pantry',
    'snacks',
    'beverages',
    'household',
    'personal care',
  ];

  test('one trip puts the next list in walking order', () {
    final shoppingList = ['dairy', 'produce', 'household', 'bakery', 'dairy'];
    final learned = const StoreWalk()
        .learn(['produce', 'bakery', 'dairy', 'dairy', 'household']);

    expect(learned.order(shoppingList, (k) => k),
        ['produce', 'bakery', 'dairy', 'dairy', 'household']);
  });

  test('a trip of two ticks teaches nothing', () {
    expect(const StoreWalk().learn(['dairy', 'produce']).isEmpty, isTrue);
  });

  test('an odd trip moves a kind halfway, not all the way', () {
    final usual = const StoreWalk().learn(['produce', 'bakery', 'dairy']);
    final odd = usual.learn(['dairy', 'bakery', 'produce']);
    expect(odd.places['produce'], 0.5);
    expect(odd.places['dairy'], 0.5);
  });

  test('unknown kinds keep their order after the known ones', () {
    final learned = const StoreWalk().learn(['produce', 'bakery', 'dairy']);
    expect(learned.order(['x1', 'dairy', 'x2', 'produce'], (k) => k),
        ['produce', 'dairy', 'x1', 'x2']);
  });

  // The number: how often a shopper turns back on realistic lists, as
  // written (the order things were added), after one learned trip and
  // after three. A trip only teaches the kinds it had, so one trip leaves
  // the rest at the end of the list.
  test('backtracks on 200 random lists, before and after learning', () {
    final random = Random(64);
    List<String> list() => [
          for (var i = 0; i < 6 + random.nextInt(14); i++)
            walk[random.nextInt(walk.length)],
        ];
    List<String> walked(List<String> l) =>
        l..sort((a, b) => walk.indexOf(a) - walk.indexOf(b));
    var before = 0, afterOne = 0, afterThree = 0;
    for (var n = 0; n < 200; n++) {
      final one = const StoreWalk().learn(walked(list()));
      final three = one.learn(walked(list())).learn(walked(list()));
      final next = list();
      before += walkBacktracks(next, walk);
      afterOne += walkBacktracks(one.order(next, (k) => k), walk);
      afterThree += walkBacktracks(three.order(next, (k) => k), walk);
    }
    String per(int n) => (n / 200).toStringAsFixed(2);
    // ignore: avoid_print
    print('walk backtracks per list: as written ${per(before)}, '
        'after one trip ${per(afterOne)}, after three ${per(afterThree)}');
    expect(afterOne, lessThan(before * 0.6));
    expect(afterThree, lessThan(afterOne / 2));
  });
}
