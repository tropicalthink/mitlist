import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show appDatabaseProvider;
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/screens/recipes/recipes_screen.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Search finds every recipe in the library, not only the page loaded: a
// recipe nobody has scrolled to is found by its title and by what is in it.

const _groupId = '11111111-1111-1111-1111-111111111111';

final _group = Group(
  id: _groupId,
  name: 'Home',
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

/// 60 recipes, newest first: more than the kitchen's first page of 50. The
/// oldest is the stew, with smoked paprika in it.
final _library = [
  for (var i = 0; i < 60; i++)
    Recipe(
      id: 'recipe-$i',
      title: i == 59 ? "Grandma's lentil stew" : 'Soup $i',
      description: '',
      prepTime: 10,
      cookTime: 30,
      servings: 4,
      groupId: _groupId,
      createdAt: DateTime.utc(2026, 3, 1).subtract(Duration(days: i)),
      updatedAt: DateTime.utc(2026, 3, 1).subtract(Duration(days: i)),
    ),
];

const _ingredients = {
  'recipe-59': ['lentils', 'smoked paprika'],
};

class _Groups implements GroupService {
  @override
  Future<List<Group>> listGroups({int limit = 50, int offset = 0}) async =>
      [_group];

  @override
  Future<Group> getGroup(String groupId) async => _group;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

/// A server that searches titles and ingredient names, as the backend does.
class _Server implements RecipeService {
  final searches = <String>[];

  @override
  Future<List<Recipe>> listRecipes({
    int limit = 50,
    int offset = 0,
    String? groupId,
    List<String> tags = const [],
    String? search,
  }) async {
    final q = (search ?? '').toLowerCase();
    if (q.isNotEmpty) searches.add(q);
    return _library
        .where((r) =>
            r.title.toLowerCase().contains(q) ||
            (_ingredients[r.id] ?? const []).any((name) => name.contains(q)))
        .skip(offset)
        .take(limit)
        .toList();
  }

  @override
  Future<List<RecipeTagCount>> listRecipeTags({
    String? groupId,
    int limit = 30,
  }) async =>
      const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'current_group_id': _groupId});
  });

  Future<_Server> pump(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(500, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(() => db.close());
    final server = _Server();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          groupServiceProviderAsync.overrideWith((ref) async => _Groups()),
          recipeServiceProviderAsync.overrideWith((ref) async => server),
          appDatabaseProvider.overrideWithValue(db),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RecipesScreen(),
        ),
      ),
    );
    await settle(tester);
    return server;
  }

  testWidgets('a recipe on a page not loaded is found by title and ingredient',
      (tester) async {
    final server = await pump(tester);
    final stew = find.text("Grandma's lentil stew", skipOffstage: false);
    expect(find.text('Soup 0'), findsOneWidget);
    expect(stew, findsNothing, reason: 'the stew is on the second page');

    await tester.enterText(find.byType(TextField), 'lentil');
    await settle(tester);
    expect(stew, findsOneWidget);
    expect(find.text('Soup 0'), findsNothing);

    await tester.enterText(find.byType(TextField), 'paprika');
    await settle(tester);
    expect(stew, findsOneWidget);
    expect(server.searches, ['lentil', 'paprika'],
        reason: 'one question per pause in typing');
  });
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}
