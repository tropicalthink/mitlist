import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/moments/memory/keepsakes.dart';
import 'package:mitlist/utils/household_cooks.dart';

/// Plan 072, tier 4: keepsakes come from the household's own rows, only
/// when true, at most one a week, and about things, never people.
void main() {
  group('addMonths', () {
    test('keeps the day, or the month\'s last when it is shorter', () {
      expect(addMonths(DateTime(2026, 1, 31), 1), DateTime(2026, 2, 28));
      expect(addMonths(DateTime(2024, 1, 31), 1), DateTime(2024, 2, 29));
      expect(addMonths(DateTime(2026, 3, 15), 1), DateTime(2026, 4, 15));
      expect(addMonths(DateTime(2026, 11, 30), 2), DateTime(2027, 1, 30));
      expect(addMonths(DateTime(2024, 2, 29), 12), DateTime(2025, 2, 28));
    });
  });

  group('householdKeepsakes', () {
    test('nothing before the first month', () {
      expect(
        householdKeepsakes(
          groupId: 'g',
          name: 'Linden Street',
          createdAt: DateTime(2026, 12, 1),
          now: DateTime(2026, 12, 31),
        ),
        isEmpty,
      );
    });

    test('the first month, on its day', () {
      final facts = householdKeepsakes(
        groupId: 'g',
        name: 'Linden Street',
        createdAt: DateTime(2026, 11, 20, 9),
        now: DateTime(2026, 12, 20, 10),
      );
      expect(facts.single.kind, KeepsakeKind.householdMonth);
      expect(facts.single.at, DateTime(2026, 12, 20, 9));
      expect(facts.single.title, 'Linden Street');
    });

    test('years count up', () {
      final facts = householdKeepsakes(
        groupId: 'g',
        name: 'Home',
        createdAt: DateTime(2024, 6, 1),
        now: DateTime(2026, 7, 1),
      );
      expect([
        for (final f in facts) (f.kind, f.count)
      ], [
        (KeepsakeKind.householdMonth, 1),
        (KeepsakeKind.householdYears, 1),
        (KeepsakeKind.householdYears, 2),
      ]);
    });
  });

  group('recipeKeepsakes', () {
    final now = DateTime(2026, 12, 20);
    RecipeCook cook(int i, {String recipe = 'r1', int daysAgo = 0}) =>
        RecipeCook(
          id: '$recipe-$i',
          groupId: 'g',
          recipeId: recipe,
          cookedAt: now.subtract(Duration(days: daysAgo)),
        );

    test('the 10th cook, when every cook is in the year', () {
      final cooks = HouseholdCooks(groupId: 'g', cooks: [
        for (var i = 0; i < 10; i++) cook(i, daysAgo: 100 - i * 10),
      ]);
      final facts = recipeKeepsakes(cooks: cooks, recipes: [
        (id: 'r1', title: 'Curry', groupId: 'g', cookCount: 10),
      ]);
      expect(facts.single.id, 'cooks:r1:10');
      expect(facts.single.title, 'Curry');
      expect(facts.single.at, now.subtract(const Duration(days: 10)));
    });

    test('older cooks than the year shift which one was the 10th', () {
      // 3 cooks older than a year, 8 in the list: the 10th is the 7th here.
      final cooks = HouseholdCooks(groupId: 'g', cooks: [
        for (var i = 0; i < 8; i++) cook(i, daysAgo: 80 - i * 10),
      ]);
      final facts = recipeKeepsakes(cooks: cooks, recipes: [
        (id: 'r1', title: 'Curry', groupId: 'g', cookCount: 11),
      ]);
      expect(facts.single.at, now.subtract(const Duration(days: 20)));
    });

    test('no all-time count, or another household\'s: nothing', () {
      final cooks = HouseholdCooks(groupId: 'g', cooks: [
        for (var i = 0; i < 12; i++) cook(i, daysAgo: i),
      ]);
      expect(
        recipeKeepsakes(cooks: cooks, recipes: [
          (id: 'r1', title: 'Curry', groupId: 'g', cookCount: null),
          (id: 'r1', title: 'Curry', groupId: 'other', cookCount: 12),
        ]),
        isEmpty,
      );
    });

    test('below 10 cooks: nothing', () {
      final cooks = HouseholdCooks(groupId: 'g', cooks: [
        for (var i = 0; i < 9; i++) cook(i, daysAgo: i),
      ]);
      expect(
        recipeKeepsakes(cooks: cooks, recipes: [
          (id: 'r1', title: 'Curry', groupId: 'g', cookCount: 9),
        ]),
        isEmpty,
      );
    });
  });

  group('keepsakeOnBoard', () {
    final now = DateTime(2026, 12, 20, 12);
    KeepsakeFact fact(String id, int daysAgo) => KeepsakeFact(
          id: id,
          kind: KeepsakeKind.householdMonth,
          at: now.subtract(Duration(days: daysAgo)),
          title: 'Home',
        );

    test('up for two weeks after it came true', () {
      expect(keepsakeOnBoard([fact('a', 0)], now: now)?.id, 'a');
      expect(keepsakeOnBoard([fact('a', 13)], now: now)?.id, 'a');
      expect(keepsakeOnBoard([fact('a', 14)], now: now), isNull);
    });

    test('not before it is true', () {
      expect(keepsakeOnBoard([fact('a', -1)], now: now), isNull);
    });

    test('one a week: a second within the week waits for it', () {
      final facts = [fact('a', 3), fact('b', 1)];
      // b arrives a week after a, four days from now: a is still up.
      expect(keepsakeOnBoard(facts, now: now)?.id, 'a');
      expect(
        keepsakeOnBoard(facts, now: now.add(const Duration(days: 4)))?.id,
        'b',
      );
    });

    test('taken down stays down, and still holds its week', () {
      final facts = [fact('a', 3), fact('b', 1)];
      expect(keepsakeOnBoard(facts, now: now, removed: {'a'}), isNull);
      expect(
        keepsakeOnBoard(facts,
            now: now.add(const Duration(days: 4)), removed: {'a'})?.id,
        'b',
      );
    });

    test('the same on every phone, whatever order the facts come in', () {
      final a = [fact('x', 2), fact('y', 2), fact('z', 30)];
      final b = [fact('z', 30), fact('y', 2), fact('x', 2)];
      expect(
          keepsakeOnBoard(a, now: now)?.id, keepsakeOnBoard(b, now: now)?.id);
    });
  });
}
