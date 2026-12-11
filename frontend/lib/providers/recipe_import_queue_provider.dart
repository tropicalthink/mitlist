import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/recipe_import_queue.dart';
import 'external_calendar_provider.dart' show currentUserIdProvider;
import 'outbox_provider.dart' show connectivityServiceProvider;
import 'recipe_provider.dart';

/// The signed-in person's recipe links waiting for the server; null signed
/// out. A new sign-in gets the queue that person left.
final recipeImportQueueProvider =
    FutureProvider<RecipeImportQueue?>((ref) async {
  final userId = await ref.watch(currentUserIdProvider.future);
  if (userId == null) return null;
  final prefs = await SharedPreferences.getInstance();
  final connectivity = ref.watch(connectivityServiceProvider);
  final queue = RecipeImportQueue(
    prefs: prefs,
    userId: userId,
    clip: (url) async => (await ref.read(recipeServiceProviderAsync.future))
        .clipRecipeFromUrl(url),
    create: (request) async => (await ref.read(recipeRepositoryProvider.future))
        .createRecipeOfflineFirst(request),
    savedRecipes: () async =>
        (await ref.read(recipeRepositoryProvider.future)).getRecipesOnce(),
    isKnownOffline: () => connectivity.isKnownOffline,
  );
  ref.onDispose(queue.dispose);
  return queue;
});
