import 'dart:convert';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/providers/thread_provider.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/storage/app_database.dart';

import 'perf_probe.dart';

class _Offline implements MealPlanService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

/// Plan 072, thread 1: list lines name the meal they are for from every
/// meal window the device keeps (read again when a meal changes), and the
/// meal plan checks a week of meals against the household's tallies on
/// every list write. Both must stay cheap for a household that plans every
/// dinner and lunch.
void main() {
  test('every known meal reads in a few milliseconds', () async {
    final db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    addTearDown(db.close);
    final repo =
        MealPlanRepository(db: db, remote: _Offline(), autoSync: false);
    // Forty overlapping week windows, two meals a day.
    for (var w = 0; w < 40; w++) {
      final plans = [
        for (var d = 0; d < 7; d++)
          for (final slot in ['lunch', 'dinner'])
            {
              'id': 'p-${w + d}-$slot',
              'group_id': 'g1',
              'date': DateTime.utc(2026, 1, 1)
                  .add(Duration(days: w + d))
                  .toIso8601String()
                  .substring(0, 10),
              'slot': slot,
              'recipe_id': 'r${(w + d) % 30}',
              'servings': 4,
              'created_at': '2026-01-01T00:00:00Z',
              'updated_at': '2026-01-01T00:00:00Z',
            },
      ];
      await db.upsertMealPlanRange(
          groupId: 'g1', rangeKey: 'w$w', plansJson: jsonEncode(plans));
    }
    final first = await repo.knownPlans('g1');
    expect(first, isNotEmpty);
    final watch = Stopwatch()..start();
    const runs = 20;
    for (var r = 0; r < runs; r++) {
      await repo.knownPlans('g1');
    }
    watch.stop();
    final each = watch.elapsedMicroseconds / runs / 1000;
    // ignore: avoid_print
    print('known meals (${first.length}): ${each.toStringAsFixed(2)} ms');
    expect(each, lessThan(40 * slowMachine));
  });

  test('a week of meals checks against the tallies in under a millisecond', () {
    final tallies = ThreadTallies.fromRows([
      for (var m = 0; m < 400; m++)
        (meal: 'm$m', chore: null, total: 6, ticked: m.isEven ? 6 : 3),
    ]);
    final week = [for (var m = 0; m < 14; m++) 'm$m'];
    final watch = Stopwatch()..start();
    const runs = 1000;
    var allIn = 0;
    for (var r = 0; r < runs; r++) {
      for (var i = 0; i < week.length; i++) {
        if (tallies.mealAllIn(week[i], earlier: week.take(i))) allIn++;
      }
    }
    watch.stop();
    final each = watch.elapsedMicroseconds / runs / 1000;
    // ignore: avoid_print
    print('week all-in check: ${each.toStringAsFixed(4)} ms');
    expect(allIn, greaterThan(0));
    expect(each, lessThan(1 * slowMachine));
  });
}
