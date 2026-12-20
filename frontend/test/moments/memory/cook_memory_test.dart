import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/moments/memory/cook_memory.dart';
import 'package:mitlist/utils/household_cooks.dart';

/// Plan 072, law 3: what the house remembers about a recipe just cooked is
/// said only when it is true. Gold cases, true and false.
void main() {
  RecipeCook cook(String id, String recipe, {int daysAgo = 1}) => RecipeCook(
        id: id,
        groupId: 'g',
        recipeId: recipe,
        cookedAt: DateTime(2026, 12, 20).subtract(Duration(days: daysAgo)),
      );

  group('cookMemoryAfter', () {
    const gold = <(int?, int, CookMemory?, String)>[
      (0, 0, FirstCook(), 'nobody cooked it: the first time'),
      (4, 4, CookedTimes(5), 'the 5th'),
      (9, 9, CookedTimes(10), 'the 10th'),
      (19, 3, CookedTimes(20), 'the 20th, most of them over a year ago'),
      (29, 0, CookedTimes(30), 'every 10th after 10'),
      (1, 1, null, 'the 2nd says nothing'),
      (5, 5, null, 'the 6th says nothing'),
      (10, 10, null, 'the 11th says nothing'),
      (14, 14, null, 'the 15th says nothing: only 5, then every 10th'),
      (null, 0, null, 'unknown all-time count: never the first'),
      (null, 4, null, 'a year of cooks alone is not a count'),
      (0, 1, null, 'a stale count behind what this phone saw: the 2nd'),
      (3, 4, CookedTimes(5), 'the larger count stands'),
      (-1, 0, null, 'a broken count says nothing'),
    ];
    for (final (counted, seen, expected, why) in gold) {
      test(why, () {
        expect(
          cookMemoryAfter(countedBefore: counted, seenBefore: seen),
          expected,
        );
      });
    }
  });

  group('cookMemoryFor', () {
    test('the first cook of a recipe this household knows all of', () {
      final cooks = HouseholdCooks(
          groupId: 'g', cooks: [cook('new', 'r1')], unsent: {'new'});
      expect(
        cookMemoryFor(cooks,
            recipeId: 'r1', recipeGroupId: 'g', serverCount: 0, cookId: 'new'),
        const FirstCook(),
      );
    });

    test('a replay of the same cook is not counted twice', () {
      final cooks = HouseholdCooks(groupId: 'g', cooks: [
        cook('new', 'r1'),
        for (var i = 0; i < 4; i++) cook('c$i', 'r1', daysAgo: 10 + i),
      ], unsent: {
        'new'
      });
      expect(
        cookMemoryFor(cooks,
            recipeId: 'r1', recipeGroupId: 'g', serverCount: 4, cookId: 'new'),
        const CookedTimes(5),
      );
    });

    test('another household\'s recipe: its count is not this house\'s', () {
      final cooks = HouseholdCooks(groupId: 'g', cooks: const []);
      expect(
        cookMemoryFor(cooks,
            recipeId: 'r1',
            recipeGroupId: 'other',
            serverCount: 0,
            cookId: 'new'),
        isNull,
      );
    });

    test('no server count (offline copy, older server): nothing', () {
      final cooks = HouseholdCooks(groupId: 'g', cooks: [cook('new', 'r1')]);
      expect(
        cookMemoryFor(cooks,
            recipeId: 'r1',
            recipeGroupId: 'g',
            serverCount: null,
            cookId: 'new'),
        isNull,
      );
    });

    test('a housemate cooked it yesterday and the count has not caught up', () {
      // The recipe was read before Sam's cook reached the server: its count
      // says 0, but this phone has seen Sam's cook. Not the first.
      final cooks = HouseholdCooks(groupId: 'g', cooks: [
        cook('new', 'r1'),
        cook('sam', 'r1', daysAgo: 1),
      ], unsent: {
        'new'
      });
      expect(
        cookMemoryFor(cooks,
            recipeId: 'r1', recipeGroupId: 'g', serverCount: 0, cookId: 'new'),
        isNull,
      );
    });
  });

  group('writtenOrdinal', () {
    const gold = <(int, String, String)>[
      (5, 'en', '5th'),
      (21, 'en', '21st'),
      (22, 'en', '22nd'),
      (23, 'en', '23rd'),
      (11, 'en', '11th'),
      (12, 'en', '12th'),
      (13, 'en', '13th'),
      (111, 'en', '111th'),
      (10, 'de', '10.'),
      (10, 'fr', '10e'),
      (10, 'es', '10.ª'),
      (10, 'nl', '10e'),
    ];
    for (final (n, lang, written) in gold) {
      test('$n in $lang', () => expect(writtenOrdinal(n, lang), written));
    }
  });
}
