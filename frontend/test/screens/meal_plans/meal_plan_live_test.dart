import 'dart:async';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/list_provider.dart'
    show appDatabaseProvider, sseServiceProvider;
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/meal_plan_repository.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/meal_plans/meal_plan_screen.dart';
import 'package:mitlist/services/meal_plan_service.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';

import '../../support/fakes.dart';

const _groupId = '11111111-1111-1111-1111-111111111111';
const _soupId = '22222222-2222-2222-2222-222222222222';
const _curryId = '33333333-3333-3333-3333-333333333333';

/// No connection; the test pushes events by hand.
class _FakeSse extends SseService {
  _FakeSse() : super(FakeTokenStore());

  final _events = StreamController<SseEvent>.broadcast();

  @override
  Stream<SseEvent> get events => _events.stream;

  @override
  Future<void> connect(String groupId) async {}

  void emit(SseEvent event) => _events.add(event);

  @override
  void dispose() {
    _events.close();
  }
}

/// The server's meal plans; counts every fetch of a week.
class _CountingMealPlanService implements MealPlanService {
  List<dynamic> plans = [];
  int listCalls = 0;

  @override
  Future<List<dynamic>> listMealPlansRaw(
    String groupId, {
    required String from,
    required String to,
  }) async {
    listCalls++;
    return plans;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

class _RecipeService implements RecipeService {
  @override
  Future<Recipe> getRecipe(String id) async => Recipe.fromJson({
        'id': id,
        'title': id == _soupId ? 'Tomato soup' : 'Green curry',
        'created_at': '2026-01-01T00:00:00Z',
        'updated_at': '2026-01-01T00:00:00Z',
      });

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

Map<String, dynamic> _plan(String id, String recipeId, String slot) => {
      'id': id,
      'group_id': _groupId,
      'date': DateFormat('yyyy-MM-dd').format(DateTime.now()),
      'slot': slot,
      'recipe_id': recipeId,
      'servings': 2,
      'created_at': '2026-01-01T00:00:00Z',
      'updated_at': '2026-01-01T00:00:00Z',
    };

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final resync in [false, true]) {
    testWidgets(
        resync
            ? 'a resync refetches the open week once'
            : "a housemate's planned meal shows up while the planner is open, "
                'one fetch for a burst of their events', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 4000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = AppDatabase(drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ));
      addTearDown(() => db.close());
      final server = _CountingMealPlanService()
        ..plans = [_plan('plan-1', _soupId, 'lunch')];
      final sse = _FakeSse();

      await tester.pumpWidget(ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          sseServiceProvider.overrideWithValue(sse),
          mealPlanRepositoryProvider.overrideWith(
              (ref) async => MealPlanRepository(db: db, remote: server)),
          recipeRepositoryProvider.overrideWith((ref) async =>
              RecipeRepository(db: db, remote: _RecipeService())),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const MealPlanScreen(groupId: _groupId),
        ),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.text('Tomato soup'), findsOneWidget);
      final before = server.listCalls;

      server.plans = [
        _plan('plan-1', _soupId, 'lunch'),
        _plan('plan-2', _curryId, 'dinner'),
      ];
      if (resync) {
        sse.emit(const SseEvent(
            type: SseEvent.resyncType, groupId: _groupId, payload: {}));
      } else {
        for (var i = 0; i < 10; i++) {
          sse.emit(SseEvent(
            type: i == 0 ? 'meal_plan:created' : 'meal_plan:updated',
            groupId: _groupId,
            payload: const {'meal_plan_id': 'plan-2'},
          ));
          await tester.pump(const Duration(milliseconds: 50));
        }
      }
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }

      expect(find.text('Green curry'), findsOneWidget);
      expect(server.listCalls - before, 1);
    });
  }
}
