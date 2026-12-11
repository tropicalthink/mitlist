import 'dart:convert';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/recipes/cook_mode_screen.dart';
import 'package:mitlist/screens/recipes/recipe_detail_screen.dart';
import 'package:mitlist/services/recipe_import_queue.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/widgets/app_button.dart';

const _url = 'https://example.com/spaghetti-al-pomodoro';

/// What POST /recipes/clip answers for a page with two ingredient groups, a
/// note and only a total time.
const _clip = RecipeClipResponse(
  title: 'Spaghetti al pomodoro',
  sourceUrl: _url,
  instructionsMd: 'Cook the sauce.\n\nBoil the pasta.',
  prepTimeMinutes: null,
  cookTimeMinutes: null,
  totalTimeMinutes: 45,
  servings: 'Serves 4',
  servingsCount: 4,
  ingredients: [
    RecipeClipIngredient(
      rawText: '1 onion, finely chopped',
      name: 'onion',
      quantity: 1,
      note: 'finely chopped',
      section: 'For the sauce',
    ),
    RecipeClipIngredient(
      rawText: '400 g tomatoes',
      name: 'tomatoes',
      quantity: 400,
      unit: 'g',
      section: 'For the sauce',
    ),
    RecipeClipIngredient(
      rawText: '200 g spaghetti',
      name: 'spaghetti',
      quantity: 200,
      unit: 'g',
      section: 'For the pasta',
    ),
  ],
  imageUrl: null,
  imageOptions: [],
  tags: [],
);

/// The server: keeps each create body as it came over the wire and answers
/// reads from it.
class _Server implements RecipeService {
  final recipes = <String, Map<String, dynamic>>{};

  @override
  Future<Recipe> createRecipeRaw(Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    final id = 'server-${recipes.length + 1}';
    recipes[id] = {
      ...jsonDecode(jsonEncode(body)) as Map<String, dynamic>,
      'id': id,
      'created_at': '2026-12-11T10:00:00Z',
      'updated_at': '2026-12-11T10:00:00Z',
    };
    return getRecipe(id);
  }

  @override
  Future<Recipe> getRecipe(String id) async => Recipe.fromJson(recipes[id]!);

  @override
  Future<List<RecipeIngredient>> getRecipeIngredients(String recipeId) async {
    final lines = recipes[recipeId]!['ingredients'] as List;
    return [
      for (final (i, line) in lines.indexed)
        RecipeIngredient.fromJson({
          ...(line as Map).cast<String, dynamic>(),
          'id': '$recipeId-$i',
          'recipe_id': recipeId,
          'position': i,
        }),
    ];
  }

  @override
  Future<List<RecipeStep>> getRecipeSteps(String recipeId) async {
    final steps = recipes[recipeId]!['steps'] as List;
    return [
      for (final (i, step) in steps.indexed)
        RecipeStep(
          id: '$recipeId-step-$i',
          recipeId: recipeId,
          description: (step as Map)['description'] as String,
          position: i,
        ),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

RecipeRepository _device(WidgetTester tester, _Server server) {
  final db = AppDatabase(drift.DatabaseConnection(
    NativeDatabase.memory(),
    closeStreamsSynchronously: true,
  ));
  addTearDown(db.close);
  return RecipeRepository(db: db, remote: server, autoSync: false);
}

Future<void> _openDetail(
    WidgetTester tester, RecipeRepository repo, String id) async {
  final router = GoRouter(initialLocation: '/r/$id', routes: [
    GoRoute(
      path: '/r/:recipeId',
      builder: (_, __) => RecipeDetailScreen(recipeId: id),
      routes: [
        GoRoute(
          path: 'cook',
          name: 'recipeCook',
          builder: (_, state) {
            final extra = state.extra as Map<String, Object?>?;
            return CookModeScreen(
              recipeId: id,
              recipe: extra?['recipe'] as Recipe?,
              ingredients: extra?['ingredients'] as List<RecipeIngredient>?,
              steps: extra?['steps'] as List<RecipeStep>?,
              servings: extra?['servings'] as int?,
            );
          },
        ),
      ],
    ),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [recipeRepositoryProvider.overrideWith((ref) async => repo)],
    child: MaterialApp.router(
      routerConfig: router,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  ));
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void _expectStructure() {
  expect(find.text('For the sauce'), findsOneWidget);
  expect(find.text('For the pasta'), findsOneWidget);
  expect(find.text('onion, finely chopped'), findsOneWidget);
  expect(find.text('Total'), findsOneWidget);
  expect(find.text('45 min'), findsOneWidget);
}

void main() {
  testWidgets(
      'an imported recipe shows its groups and notes, saved and reloaded '
      'on another device', (tester) async {
    await tester.binding.setSurfaceSize(const Size(500, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final server = _Server();
    final phone = _device(tester, server);
    final request = recipeRequestFromClip(_clip, url: _url);

    final local = await tester
        .runAsync(() => phone.createRecipeOfflineFirst(request));
    await _openDetail(tester, phone, local!.id);
    _expectStructure();

    await tester.runAsync(phone.drainOutboxOnce);
    expect(server.recipes, hasLength(1));

    final tablet = _device(tester, server);
    await _openDetail(tester, tablet, server.recipes.keys.single);
    _expectStructure();

    await tester.tap(find.widgetWithText(AppButton, 'Cook'));
    await tester.pumpAndSettle();
    expect(find.text('For the sauce'), findsOneWidget);
    expect(find.text('For the pasta'), findsOneWidget);
    expect(find.text('1 onion, finely chopped'), findsOneWidget);
    expect(find.text('400 g tomatoes'), findsOneWidget);
  });

  test('an import saves the servings its yield names', () {
    expect(recipeRequestFromClip(_clip, url: _url).servings, 4);

    // An older server sends no count: the first number in the yield.
    const older = RecipeClipResponse(
      title: 'Soup',
      sourceUrl: _url,
      instructionsMd: '',
      prepTimeMinutes: null,
      cookTimeMinutes: null,
      servings: 'Serves 4',
      ingredients: [],
      imageUrl: null,
      imageOptions: [],
      tags: [],
    );
    expect(recipeRequestFromClip(older, url: _url).servings, 4);
  });
}
