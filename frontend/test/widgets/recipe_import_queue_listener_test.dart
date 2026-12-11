import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/recipe_models.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/providers/recipe_import_queue_provider.dart';
import 'package:mitlist/services/recipe_import_queue.dart';
import 'package:mitlist/widgets/recipe_import_queue_listener.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fakes.dart';

const _url = 'https://example.com/lentil-soup';

void main() {
  testWidgets('a link queued offline imports when the connection returns',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final connectivity = FakeConnectivityService(initiallyOnline: false);
    final created = <CreateRecipeRequest>[];
    final queue = RecipeImportQueue(
      prefs: await SharedPreferences.getInstance(),
      userId: 'user-1',
      clip: (url) async => RecipeClipResponse(
        title: 'Lentil soup',
        sourceUrl: url,
        instructionsMd: 'Simmer.',
        prepTimeMinutes: null,
        cookTimeMinutes: null,
        servings: null,
        ingredients: const [],
        imageUrl: null,
        imageOptions: const [],
        tags: const [],
      ),
      create: (request) async => created.add(request),
      savedRecipes: () async => const [],
      isKnownOffline: () => connectivity.isKnownOffline,
    );
    addTearDown(queue.dispose);
    queue.enqueue([_url]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          connectivityServiceProvider.overrideWithValue(connectivity),
          recipeImportQueueProvider.overrideWith((ref) async => queue),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => RecipeImportQueueListener(child: child!),
          home: const Scaffold(body: Text('Home')),
        ),
      ),
    );
    await tester.pump();
    expect(created, isEmpty);

    connectivity.setOnline(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(created.map((r) => r.sourceUrl), [_url]);
    expect(find.text('Imported 1 recipe from a saved link.'), findsOneWidget);

    connectivity.setOnline(true);
    await tester.pump(const Duration(milliseconds: 300));
    expect(created, hasLength(1));
  });
}
