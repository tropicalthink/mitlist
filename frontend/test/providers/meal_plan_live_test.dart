import 'dart:async';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/list_provider.dart' show sseServiceProvider;
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';

const _groupId = 'g1';

/// The household's meals on the server, which a housemate changes.
class _Server implements MealPlanService {
  final meals = <Map<String, dynamic>>[];

  void plan(String slot) {
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    meals.add({
      'id': 'meal-${meals.length}',
      'group_id': _groupId,
      'date': today,
      'slot': slot,
      'recipe_id': '11111111-1111-1111-1111-111111111111',
      'servings': 2,
      'created_at': '2026-01-01T00:00:00Z',
      'updated_at': '2026-01-01T00:00:00Z',
    });
  }

  @override
  Future<List<dynamic>> listMealPlansRaw(
    String groupId, {
    required String from,
    required String to,
  }) async =>
      List.of(meals);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _NoRecipes implements RecipeRepository {
  @override
  Future<Recipe?> getRecipeOnce(String id) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _OfflineRecipes implements RecipeService {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _FakeSse extends SseService {
  final _events = StreamController<SseEvent>.broadcast();

  @override
  Stream<SseEvent> get events => _events.stream;

  void emit(String type, {String groupId = _groupId}) =>
      _events.add(SseEvent(type: type, groupId: groupId, payload: const {}));

  @override
  void dispose() => _events.close();
}

/// Waits (up to two seconds) for [read] to satisfy [done].
Future<T> _eventually<T>(
    Future<T> Function() read, bool Function(T value) done) async {
  final deadline = DateTime.now().add(const Duration(seconds: 2));
  var value = await read();
  while (!done(value) && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    value = await read();
  }
  return value;
}

void main() {
  late _Server server;
  late _FakeSse sse;
  late ProviderContainer container;

  setUp(() {
    final db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    addTearDown(db.close);
    server = _Server();
    sse = _FakeSse();
    final repo = MealPlanRepository(db: db, remote: server, autoSync: false);
    container = ProviderContainer(overrides: [
      mealPlanRepositoryProvider.overrideWith((ref) async => repo),
      recipeRepositoryProvider.overrideWith((ref) async => _NoRecipes()),
      recipeServiceProviderAsync.overrideWith((ref) async => _OfflineRecipes()),
      sseServiceProvider.overrideWithValue(sse),
    ]);
    addTearDown(container.dispose);
  });

  // Home's "Tonight" row lives for the whole app; a housemate planning
  // tonight's dinner must show there without a pull to refresh.
  test("today's meals show a meal a housemate planned", () async {
    container.listen(todayMealPlansProvider(_groupId), (_, __) {});
    expect(
        await container.read(todayMealPlansProvider(_groupId).future), isEmpty);

    server.plan('dinner');
    sse.emit('meal_plan:created');

    final meals = await _eventually(
        () => container.read(todayMealPlansProvider(_groupId).future),
        (meals) => meals.isNotEmpty);
    expect(meals.map((m) => m.plan.slot), ['dinner']);
  });

  test("the week's meal count follows a stream that had to resync", () async {
    container.listen(weekMealPlansSummaryProvider(_groupId), (_, __) {});
    expect(await container.read(weekMealPlansSummaryProvider(_groupId).future),
        isEmpty);

    server.plan('lunch');
    sse.emit(SseEvent.resyncType);

    final week = await _eventually(
        () => container.read(weekMealPlansSummaryProvider(_groupId).future),
        (plans) => plans.isNotEmpty);
    expect(week.map((m) => m.slot), ['lunch']);
  });

  test("another household's meal changes leave this one alone", () async {
    container.listen(weekMealPlansSummaryProvider(_groupId), (_, __) {});
    await container.read(weekMealPlansSummaryProvider(_groupId).future);

    server.plan('lunch');
    sse.emit('meal_plan:created', groupId: 'g2');
    await Future<void>.delayed(const Duration(seconds: 1));

    expect(await container.read(weekMealPlansSummaryProvider(_groupId).future),
        isEmpty);
  });
}
