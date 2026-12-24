import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/recipe_edit_start.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show grocerySeedProvider;
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/recipes/recipe_creation_screen.dart';
import 'package:mitlist/screens/recipes/recipe_detail_screen.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/storage/app_database.dart';

// A recipe edit against a server from before ingredients and steps could be
// edited (v1.0.5, which refuses a body with a field it does not know): the
// form shows them but does not offer them, so no edit is queued to fail for
// good. A server that reports recipe_content_edit takes the whole edit.

const _me = 'user-me';
const _id = 'recipe-1';

/// What PATCH /recipes/{id} takes on v1.0.5.
const _v105Fields = {
  'title',
  'description',
  'description_short',
  'author',
  'rating_value',
  'rating_count',
  'nutrition_json',
  'video_url',
  'equipment_json',
  'source_url',
  'image_url',
  'image_options',
  'tags',
  'prep_time',
  'cook_time',
  'servings',
  'visibility',
  'group_id',
};

/// The server's copy of one recipe. [contentEdit] false is a v1.0.5 server:
/// a body with any other field is refused with a 400 and nothing changes.
class _Server implements RecipeService {
  _Server({required this.contentEdit});

  final bool contentEdit;
  Map<String, dynamic> recipe = {
    'id': _id,
    'title': 'Lentil soup',
    'servings': 4,
    'visibility': 'private',
    'user_id': _me,
    'created_at': '2026-01-01T00:00:00Z',
    'updated_at': '2026-01-01T00:00:00Z',
  };
  final updates = <Map<String, dynamic>>[];

  @override
  Future<Recipe> getRecipe(String id) async => Recipe.fromJson(recipe);

  @override
  Future<List<RecipeIngredient>> getRecipeIngredients(String recipeId) async =>
      [
        for (final (i, line) in const ['200 g lentils', '1 onion'].indexed)
          RecipeIngredient.fromJson({
            'id': 'i$i',
            'recipe_id': recipeId,
            'position': i,
            'name': line.split(' ').last,
            'raw_text': line,
          }),
      ];

  @override
  Future<List<RecipeStep>> getRecipeSteps(String recipeId) async => [
        RecipeStep(
          id: 's0',
          recipeId: recipeId,
          name: '',
          description: 'Simmer.',
          position: 0,
        ),
      ];

  @override
  Future<Recipe> updateRecipeRaw(String id, Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    if (!contentEdit && !_v105Fields.containsAll(body.keys)) {
      throw DioException(
        requestOptions: RequestOptions(path: '/recipes/$id'),
        response: Response(
          requestOptions: RequestOptions(path: '/recipes/$id'),
          statusCode: 400,
          data: {
            'error': 'validation_error',
            'message': 'invalid request body'
          },
        ),
        type: DioExceptionType.badResponse,
      );
    }
    updates.add(body);
    if (body['title'] case final String title) {
      recipe = {...recipe, 'title': title};
    }
    return Recipe.fromJson(recipe);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _App {
  _App(this.server)
      : db = AppDatabase(drift.DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        )) {
    repo = RecipeRepository(db: db, remote: server, autoSync: false);
  }

  final _Server server;
  final AppDatabase db;
  late final RecipeRepository repo;
  late AppLocalizations l10n;

  /// The recipe's page, with the edit route under it; [features] is the
  /// server's answer to /oauth/providers.
  Future<void> pump(WidgetTester tester,
      {required Map<String, dynamic> features}) async {
    await tester.binding.setSurfaceSize(const Size(400, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(db.close);
    final router = GoRouter(
      initialLocation: '/recipes/$_id',
      routes: [
        GoRoute(
          path: '/recipes/:recipeId',
          name: 'recipeDetail',
          builder: (context, state) {
            l10n = AppLocalizations.of(context)!;
            return RecipeDetailScreen(
                recipeId: state.pathParameters['recipeId']!);
          },
          routes: [
            GoRoute(
              path: 'edit',
              name: 'recipeEdit',
              builder: (context, state) => RecipeCreationScreen(
                editing: state.extra as RecipeEditStart,
              ),
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        recipeRepositoryProvider.overrideWith((ref) async => repo),
        currentUserIdProvider.overrideWith((ref) async => _me),
        cachedGroupsProvider.overrideWith((ref) async => [
              Group(
                id: 'g1',
                name: 'Flat',
                memberCount: 2,
                createdAt: DateTime.utc(2026, 1, 1),
                updatedAt: DateTime.utc(2026, 1, 1),
              ),
            ]),
        grocerySeedProvider.overrideWith((ref) async {}),
        serverProvidersAnswerProvider.overrideWith((ref) async => features),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ));
    await settle(tester);
    await tester.tap(find.byTooltip(l10n.commonOptions));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.recipeDetailEdit));
    await settle(tester);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text(l10n.commonSave));
    await settle(tester);
  }

  /// Sends what is queued, as the sync session would.
  Future<void> sync(WidgetTester tester) => tester.runAsync(() async {
        await db
            .customStatement('UPDATE outbox_ops SET last_attempt_at = NULL');
        await repo.drainOutboxOnce();
      });
}

void main() {
  testWidgets(
      'an older server: ingredients and steps show but are not offered, and a '
      'new title reaches it', (tester) async {
    final app = _App(_Server(contentEdit: false));
    await app.pump(tester, features: const {});

    expect(find.text('1 onion'), findsOneWidget);
    expect(find.text('Simmer.'), findsOneWidget);
    expect(find.widgetWithText(TextField, '1 onion'), findsNothing);
    expect(find.widgetWithText(TextField, 'Simmer.'), findsNothing);
    expect(
      find.text(
          'Ingredients and steps can be changed once this server is updated.'),
      findsOneWidget,
    );

    await tester.enterText(
        find.widgetWithText(TextField, 'Lentil soup'), 'Red lentil soup');
    await app.save(tester);
    await app.sync(tester);

    expect(await tester.runAsync(app.db.outboxFailedCount), 0);
    expect(app.server.updates, [
      {'title': 'Red lentil soup'}
    ]);
  });

  testWidgets(
      'a server that reports recipe_content_edit gets title, ingredients and '
      'steps in one edit', (tester) async {
    final app = _App(_Server(contentEdit: true));
    await app.pump(tester, features: const {'recipe_content_edit': true});

    await tester.enterText(
        find.widgetWithText(TextField, 'Lentil soup'), 'Red lentil soup');
    await tester.enterText(
        find.widgetWithText(TextField, '1 onion'), '2 red onions');
    await tester.enterText(
        find.widgetWithText(TextField, 'Simmer.'), 'Simmer for 20 minutes.');
    await tester.pump();
    await app.save(tester);
    await app.sync(tester);

    expect(await tester.runAsync(app.db.outboxFailedCount), 0);
    final sent = app.server.updates.single;
    expect(sent.keys.toSet(), {'title', 'ingredients', 'steps'});
    expect([for (final i in sent['ingredients'] as List) i['raw_text']],
        ['200 g lentils', '2 red onions']);
    expect([for (final s in sent['steps'] as List) s['description']],
        ['Simmer for 20 minutes.']);
  });
}
