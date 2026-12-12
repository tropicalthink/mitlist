import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show grocerySeedProvider;
import 'package:mitlist/screens/recipes/recipe_creation_screen.dart';

// The ingredient and step lines of the recipe form speak the person's
// language: their counts and the remove buttons' labels.

Future<void> _pump(WidgetTester tester, Locale locale) async {
  await tester.binding.setSurfaceSize(const Size(800, 2000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(ProviderScope(
    overrides: [
      cachedGroupsProvider.overrideWith((ref) async => [
            Group(
              id: '11111111-1111-1111-1111-111111111111',
              name: 'WG',
              memberCount: 1,
              createdAt: DateTime.utc(2026, 1, 1),
              updatedAt: DateTime.utc(2026, 1, 1),
            ),
          ]),
      grocerySeedProvider.overrideWith((ref) async {}),
    ],
    child: MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const RecipeCreationScreen(
        initialTitle: 'Linsensuppe',
        initialIngredients: '200 g Linsen\n1 Zwiebel',
        initialSteps: 'Köcheln lassen.',
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('German counts and remove labels', (tester) async {
    await _pump(tester, const Locale('de'));

    expect(find.text('2 Zutaten'), findsOneWidget);
    expect(find.text('1 Schritt'), findsOneWidget);
    expect(find.byTooltip('Zutat 1 entfernen'), findsOneWidget);
    expect(find.byTooltip('Schritt 1 entfernen'), findsOneWidget);
    expect(find.textContaining('ingredient'), findsNothing);
  });

  testWidgets('French counts and remove labels', (tester) async {
    await _pump(tester, const Locale('fr'));

    expect(find.text('2 ingrédients'), findsOneWidget);
    expect(find.text('1 étape'), findsOneWidget);
    expect(find.byTooltip("Retirer l'ingrédient 2"), findsOneWidget);
    expect(find.byTooltip("Retirer l'étape 1"), findsOneWidget);
  });

  testWidgets('English is unchanged', (tester) async {
    await _pump(tester, const Locale('en'));

    expect(find.text('2 ingredients'), findsOneWidget);
    expect(find.text('1 step'), findsOneWidget);
    expect(find.byTooltip('Remove ingredient 1'), findsOneWidget);
    expect(find.byTooltip('Remove step 1'), findsOneWidget);
  });
}
