import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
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

// Approved follow-up of the second UX pass: a saved recipe can be edited.
// "Edit" in the detail menu opens the one-page form filled in; Save sends
// only what changed and works offline like creating one.

const _me = 'user-me';
const _id = 'recipe-1';

/// The server's copy of one recipe, changed by PATCH the way the API does.
class _Server implements RecipeService {
  _Server({this.owner = _me});

  final String owner;
  bool offline = false;
  Map<String, dynamic> recipe = {
    'id': _id,
    'title': 'Lentil soup',
    'description': 'Gran\'s.',
    'servings': 4,
    'visibility': 'private',
    'created_at': '2026-01-01T00:00:00Z',
    'updated_at': '2026-01-01T00:00:00Z',
  };
  List<Map<String, dynamic>> ingredients = [
    {
      'name': 'lentils',
      'quantity': '200',
      'unit': 'g',
      'raw_text': '200 g lentils'
    },
    {'name': 'onion', 'quantity': '1', 'unit': '', 'raw_text': '1 onion'},
  ];
  List<Map<String, dynamic>> steps = [
    {'name': '', 'description': 'Simmer.'},
  ];
  final List<Map<String, dynamic>> updates = [];

  void _check() {
    if (offline) {
      throw DioException(
        requestOptions: RequestOptions(path: '/recipes'),
        type: DioExceptionType.connectionError,
      );
    }
  }

  @override
  Future<Recipe> getRecipe(String id) async {
    _check();
    return Recipe.fromJson({...recipe, 'user_id': owner});
  }

  @override
  Future<List<RecipeIngredient>> getRecipeIngredients(String recipeId) async {
    _check();
    return [
      for (final (i, ing) in ingredients.indexed)
        RecipeIngredient.fromJson(
            {...ing, 'id': 'i$i', 'recipe_id': recipeId, 'position': i}),
    ];
  }

  @override
  Future<List<RecipeStep>> getRecipeSteps(String recipeId) async {
    _check();
    return [
      for (final (i, step) in steps.indexed)
        RecipeStep(
          id: 's$i',
          recipeId: recipeId,
          name: step['name'] as String,
          description: step['description'] as String,
          position: i,
        ),
    ];
  }

  @override
  Future<Recipe> updateRecipeRaw(String id, Map<String, dynamic> body,
      {String? idempotencyKey}) async {
    _check();
    updates.add(body);
    final fields = {...body};
    final newIngredients = fields.remove('ingredients');
    final newSteps = fields.remove('steps');
    recipe = {...recipe, ...fields};
    if (newIngredients is List) {
      ingredients = newIngredients.cast<Map<String, dynamic>>();
    }
    if (newSteps is List) steps = newSteps.cast<Map<String, dynamic>>();
    return Recipe.fromJson({...recipe, 'user_id': owner});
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

  /// The detail page with the app's edit route under it.
  Future<void> pump(WidgetTester tester) async {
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
        // A server that takes ingredients and steps on an edit
        // (recipe_edit_older_server_test covers one that does not).
        serverProvidersAnswerProvider
            .overrideWith((ref) async => {'recipe_content_edit': true}),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ));
    await settle(tester);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> openEdit(WidgetTester tester) async {
    await tester.tap(find.byTooltip(l10n.commonOptions));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.recipeDetailEdit));
    await settle(tester);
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
  testWidgets('Edit opens the form filled in; a new title is all it sends',
      (tester) async {
    final app = _App(_Server());
    await app.pump(tester);
    await app.openEdit(tester);

    expect(find.text(app.l10n.recipeEditTitle), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Lentil soup'), findsOneWidget);
    expect(find.widgetWithText(TextField, '200 g lentils'), findsOneWidget);
    expect(find.widgetWithText(TextField, '1 onion'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Simmer.'), findsOneWidget);

    await tester.enterText(
        find.widgetWithText(TextField, 'Lentil soup'), 'Red lentil soup');
    await app.save(tester);

    // Back on the recipe, which shows the edit before it has synced.
    expect(find.text(app.l10n.recipeEditTitle), findsNothing);
    expect(find.text('Red lentil soup'), findsWidgets);
    expect(app.server.updates, isEmpty);

    await app.sync(tester);
    expect(app.server.updates, [
      {'title': 'Red lentil soup'}
    ]);
  });

  testWidgets('an edit shows the saved nutrition and sends only a change to it',
      (tester) async {
    final server = _Server();
    server.recipe['nutrition_json'] = '{"calories":"417 kcal"}';
    final app = _App(server);
    await app.pump(tester);
    await app.openEdit(tester);
    await tester.tap(find.text(app.l10n.recipeCreationMoreDetails));
    await tester.pumpAndSettle();

    final field = find.widgetWithText(TextField, '417\u{a0}kcal');
    expect(field, findsOneWidget);
    await tester.enterText(field, '430 kcal');
    await app.save(tester);
    await app.sync(tester);
    expect(app.server.updates, [
      {'nutrition_json': '{"note":"430 kcal"}'}
    ]);
  });

  testWidgets(
      'a changed ingredient line sends the list; untouched lines stay as saved',
      (tester) async {
    final server = _Server();
    final app = _App(server);
    await app.pump(tester);
    await app.openEdit(tester);

    await tester.enterText(
        find.widgetWithText(TextField, '1 onion'), '2 red onions');
    await tester.pump();
    await app.save(tester);
    await app.sync(tester);

    final sent = server.updates.single;
    expect(sent.keys, ['ingredients']);
    final ingredients = (sent['ingredients'] as List).cast<Map>();
    expect(ingredients.first, {
      'name': 'lentils',
      'quantity': '200',
      'unit': 'g',
      'raw_text': '200 g lentils',
    });
    // The changed line goes as written: the server reads it the way it
    // reads an imported line, so "2 red onions" is 2 of "red onions".
    expect(ingredients.last, {
      'name': '',
      'quantity': '',
      'unit': '',
      'raw_text': '2 red onions',
    });
    expect(server.ingredients.map((i) => i['raw_text']),
        ['200 g lentils', '2 red onions']);
  });

  testWidgets(
      'an edit keeps the note and group of every line; a changed line stays '
      'in its group', (tester) async {
    final server = _Server()
      ..ingredients = [
        {
          'name': 'onion',
          'quantity': '1',
          'unit': '',
          'raw_text': '1 onion, finely chopped',
          'note': 'finely chopped',
          'section': 'For the sauce',
        },
        {
          'name': 'tomatoes',
          'quantity': '400',
          'unit': 'g',
          'raw_text': '400 g tomatoes',
          'section': 'For the sauce',
        },
        {
          'name': 'spaghetti',
          'quantity': '200',
          'unit': 'g',
          'raw_text': '200 g spaghetti',
          'section': 'For the pasta',
        },
      ];
    final app = _App(server);
    await app.pump(tester);
    await app.openEdit(tester);

    await tester.enterText(
        find.widgetWithText(TextField, '200 g spaghetti'), '250 g spaghetti');
    await tester.pump();
    await app.save(tester);
    await app.sync(tester);

    final ingredients =
        (server.updates.single['ingredients'] as List).cast<Map>();
    expect(ingredients[0], {
      'name': 'onion',
      'quantity': '1',
      'unit': '',
      'raw_text': '1 onion, finely chopped',
      'note': 'finely chopped',
      'section': 'For the sauce',
    });
    expect(ingredients[1]['section'], 'For the sauce');
    expect(ingredients[2], {
      'name': '',
      'quantity': '',
      'unit': '',
      'raw_text': '250 g spaghetti',
      'section': 'For the pasta',
    });
  });

  testWidgets('an edit made offline is kept and sent once back online',
      (tester) async {
    final server = _Server();
    final app = _App(server);
    await app.pump(tester);
    server.offline = true;
    await app.openEdit(tester);

    await tester.enterText(
        find.widgetWithText(TextField, 'Simmer.'), 'Simmer for 20 minutes.');
    await tester.pump();
    await app.save(tester);
    await app.sync(tester);

    expect(find.text('Simmer for 20 minutes.'), findsOneWidget);
    expect(server.updates, isEmpty);

    server.offline = false;
    await app.sync(tester);
    expect(server.updates.single['steps'], [
      {'name': '', 'description': 'Simmer for 20 minutes.'}
    ]);
  });

  testWidgets('Save with nothing changed leaves without sending',
      (tester) async {
    final app = _App(_Server());
    await app.pump(tester);
    await app.openEdit(tester);
    await app.save(tester);

    expect(find.text(app.l10n.recipeEditTitle), findsNothing);
    await app.sync(tester);
    expect(app.server.updates, isEmpty);
  });

  testWidgets("someone else's recipe offers no Edit", (tester) async {
    final app = _App(_Server(owner: 'user-other'));
    await app.pump(tester);
    await tester.tap(find.byTooltip(app.l10n.commonOptions));
    await tester.pumpAndSettle();

    expect(find.text(app.l10n.recipeDetailAddToCookbook), findsOneWidget);
    expect(find.text(app.l10n.recipeDetailEdit), findsNothing);
  });
}
