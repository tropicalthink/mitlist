import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/models/meal_plan_models.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/storage/app_database.dart';

// D-57: leftovers and eating out reach the server only where it says it takes
// them (meal_plan_entries). Elsewhere they stay on the device as a failed
// change; sent without their kind they would be a recipe to cook.

const _groupId = 'g1';
const _recipeId = '11111111-1111-1111-1111-111111111111';

/// The server as the drain sees it: it records what it was sent and answers
/// with the meal as stored.
class _Server implements MealPlanService {
  final List<Map<String, dynamic>> creates = [];
  final List<Map<String, dynamic>> updates = [];

  @override
  Future<MealPlan> createMealPlanRaw(Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    creates.add(body);
    return MealPlan.fromJson({
      ...body,
      'id': 'server-${creates.length}',
      'created_at': '2026-10-01T00:00:00Z',
      'updated_at': '2026-10-01T00:00:00Z',
    });
  }

  @override
  Future<MealPlan> updateMealPlanRaw(String id, Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    updates.add(body);
    return MealPlan.fromJson({
      'id': id,
      'group_id': _groupId,
      'date': '2026-10-16',
      'slot': 'dinner',
      'kind': 'out',
      ...body,
      'created_at': '2026-10-01T00:00:00Z',
      'updated_at': '2026-10-01T00:00:00Z',
    });
  }

  @override
  Future<List<dynamic>> listMealPlansRaw(String groupId,
          {required String from, required String to}) async =>
      const [];

  @override
  Future<void> flushMealPlanNotifications(String groupId) async {}

  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('unexpected: ${i.memberName}');
}

void main() {
  late AppDatabase db;
  late _Server server;

  setUp(() {
    db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    server = _Server();
  });
  tearDown(() => db.close());

  MealPlanRepository repo({required bool entries}) => MealPlanRepository(
        db: db,
        remote: server,
        autoSync: false,
        entriesSupported: () async => entries,
      );

  CreateMealPlanRequest friday(MealEntry entry) => CreateMealPlanRequest(
      groupId: _groupId, date: '2026-10-16', entry: entry, servings: 2);

  test('a server that takes them gets the kind and the note', () async {
    final meals = repo(entries: true);
    await meals.createOfflineFirst(friday(const EatingOut(note: "at Mira's")));
    await meals.drainOutboxOnce();

    expect(server.creates.single,
        allOf(containsPair('kind', 'out'), containsPair('note', "at Mira's")));
    expect(server.creates.single.containsKey('recipe_id'), isFalse);
    expect(await MealPlanRepository.pendingChanges(db), isEmpty);
  });

  test('a recipe meal goes in the shape every server takes', () async {
    final meals = repo(entries: false);
    await meals.createOfflineFirst(friday(const RecipeMeal(_recipeId)));
    await meals.drainOutboxOnce();

    expect(server.creates.single, containsPair('recipe_id', _recipeId));
    expect(server.creates.single.containsKey('kind'), isFalse);
  });

  test(
      'a server too old for them is sent nothing; the meal stays here as a '
      'failed change that says why', () async {
    final meals = repo(entries: false);
    await meals
        .createOfflineFirst(friday(const Leftovers(recipeId: _recipeId)));
    await meals.drainOutboxOnce();

    expect(server.creates, isEmpty,
        reason: 'sent without its kind it would be the recipe to shop for');
    final ops = await db.getOutboxOpsByType(MealPlanRepository.createType);
    expect(ops.single.lastError, MealPlanRepository.entriesUnsupportedError);
    final shown =
        await meals.load(_groupId, from: '2026-10-12', to: '2026-10-18');
    expect(shown.single.entry, const Leftovers(recipeId: _recipeId));
  });

  test('turning a recipe meal into eating out waits for a server that can',
      () async {
    final meals = repo(entries: false);
    final plan = MealPlan(
      id: 'server-9',
      groupId: _groupId,
      date: DateTime(2026, 10, 16),
      slot: 'dinner',
      entry: const RecipeMeal(_recipeId),
      servings: 2,
      createdAt: DateTime(2026, 10, 1),
      updatedAt: DateTime(2026, 10, 1),
    );
    await meals.updateOfflineFirst(
        plan, UpdateMealPlanRequest.entry(plan.entry, const EatingOut()));
    await meals.drainOutboxOnce();
    expect(server.updates, isEmpty);

    await repo(entries: true).drainOutboxOnce();
    expect(server.updates, isEmpty,
        reason: 'a failed change waits for a retry, not the next drain');
    final failed = await db.getOutboxOpsByType(MealPlanRepository.updateType);
    expect(failed.single.lastError, MealPlanRepository.entriesUnsupportedError);
  });

  test('a change that sets the whole entry names its kind', () {
    expect(
        UpdateMealPlanRequest.entry(
                const EatingOut(note: 'pizza'), const RecipeMeal(_recipeId))
            .toJson(),
        {'kind': 'recipe', 'recipe_id': _recipeId});
    expect(
        UpdateMealPlanRequest.entry(
                const RecipeMeal('a'), const RecipeMeal(_recipeId))
            .toJson(),
        {'recipe_id': _recipeId});
  });

  test('a row of a kind this app does not know is left out, not fatal', () {
    final plans = MealPlanService.parseMealPlans([
      {
        'id': 'a',
        'group_id': _groupId,
        'date': '2026-10-16',
        'kind': 'takeaway',
        'servings': 2,
        'created_at': '2026-10-01T00:00:00Z',
        'updated_at': '2026-10-01T00:00:00Z',
      },
      {
        'id': 'b',
        'group_id': _groupId,
        'date': '2026-10-16',
        'recipe_id': _recipeId,
        'servings': 2,
        'created_at': '2026-10-01T00:00:00Z',
        'updated_at': '2026-10-01T00:00:00Z',
      },
    ]);
    expect(plans.map((p) => p.id), ['b']);
    expect(plans.single.entry, const RecipeMeal(_recipeId));
  });
}
