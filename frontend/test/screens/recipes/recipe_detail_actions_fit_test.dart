import 'dart:io';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show grocerySeedProvider;
import 'package:mitlist/providers/recipe_provider.dart';
import 'package:mitlist/repositories/recipe_repository.dart';
import 'package:mitlist/screens/recipes/recipe_detail_screen.dart';
import 'package:mitlist/services/recipe_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';

class _Server implements RecipeService {
  @override
  Future<Recipe> getRecipe(String id) async => Recipe.fromJson({
        'id': id,
        'user_id': 'me',
        'title': 'Linsensuppe',
        'description': '',
        'servings': 4,
        'visibility': 'private',
        'created_at': '2026-01-01T00:00:00Z',
        'updated_at': '2026-01-01T00:00:00Z',
      });

  @override
  Future<List<RecipeIngredient>> getRecipeIngredients(String recipeId) async =>
      [
        RecipeIngredient(
            id: 'i1', recipeId: recipeId, name: 'Linsen', rawText: 'Linsen'),
      ];

  @override
  Future<List<RecipeStep>> getRecipeSteps(String recipeId) async => [
        RecipeStep(
            id: 's1', recipeId: recipeId, name: '', description: 'Kochen.'),
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

// The recipe's two actions sit side by side at the bottom. At 360 wide in
// German, "Zur Liste hinzufügen" used to wrap onto a second line.
void main() {
  // The bundled body font, so widths are the ones a phone draws (the test
  // font gives every glyph a square box).
  setUpAll(() async {
    final loader = FontLoader('Inter')
      ..addFont(File('assets/fonts/InterVariable.ttf')
          .readAsBytes()
          .then((bytes) => ByteData.view(bytes.buffer)));
    await loader.load();
  });

  for (final lang in ['en', 'de', 'fr', 'es', 'nl']) {
    testWidgets('the add-to-list action fits on one line at 360 wide ($lang)',
        (tester) async {
      await _expectActionsFit(tester, Locale(lang));
    });
  }
}

Future<void> _expectActionsFit(WidgetTester tester, Locale locale) async {
  {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 780);
    addTearDown(tester.view.reset);
    final db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    addTearDown(db.close);
    final repo = RecipeRepository(db: db, remote: _Server(), autoSync: false);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        recipeRepositoryProvider.overrideWith((ref) async => repo),
        currentUserIdProvider.overrideWith((ref) async => 'me'),
        cachedGroupsProvider.overrideWith((ref) async => []),
        grocerySeedProvider.overrideWith((ref) async {}),
      ],
      child: MaterialApp(
        theme: MitlistTheme.light,
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const RecipeDetailScreen(recipeId: 'r1'),
      ),
    ));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    final l10n = await AppLocalizations.delegate.load(locale);
    final add = find.text(l10n.recipeDetailAddToList);
    final cook = find.descendant(
      of: find.byType(SafeArea).last,
      matching: find.text(l10n.recipeDetailCook),
    );
    expect(add, findsOneWidget);
    expect(cook, findsOneWidget);
    debugPrint(
        'fit $locale: add ${tester.getSize(add)} cook ${tester.getSize(cook)}');
    // Both labels share one style: one line each means one height.
    expect(tester.getSize(add).height, tester.getSize(cook).height);
    expect(tester.takeException(), isNull);
  }
}
