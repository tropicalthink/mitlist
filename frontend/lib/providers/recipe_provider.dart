import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/recipe_service.dart';
import '../providers/list_provider.dart';
import '../repositories/recipe_repository.dart';

final recipeServiceProviderAsync = FutureProvider<RecipeService>((ref) async {
  return await RecipeService.create(ref);
});

final recipeRepositoryProvider = FutureProvider<RecipeRepository>((ref) async {
  final db = ref.watch(appDatabaseProvider);
  final service = await ref.read(recipeServiceProviderAsync.future);
  return RecipeRepository(
    db: db,
    remote: service,
    onLocalWrite: ref.watch(syncSchedulerProvider).noteLocalWrite,
  );
});
