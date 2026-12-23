import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../repositories/grocery_repository.dart';
import '../services/grocery_expense_category_service.dart';
import '../services/household_prior_service.dart';
import '../services/learning_service.dart';
import '../services/restock_service.dart';
import '../services/scan/canonical_link_service.dart';
import '../services/scan/canonical_resolver_service.dart';
import '../services/scan/grocery_suggestion_service.dart';
export 'outbox_provider.dart' show connectivityServiceProvider;
export 'scan_pipeline_provider.dart';
import 'list_provider.dart';

final canonicalResolverServiceProvider =
    Provider<CanonicalResolverService>((ref) {
  return CanonicalResolverService(
    ref.watch(appDatabaseProvider),
    prior: ref.watch(householdPriorServiceProvider),
  );
});

final canonicalLinkServiceProvider = Provider<CanonicalLinkService>((ref) {
  return CanonicalLinkService(ref.watch(canonicalResolverServiceProvider));
});

final groceryExpenseCategoryServiceProvider =
    Provider<GroceryExpenseCategoryService>((ref) {
  return GroceryExpenseCategoryService(ref.watch(canonicalLinkServiceProvider));
});

final householdPriorServiceProvider = Provider<HouseholdPriorService>((ref) {
  return HouseholdPriorService(ref.watch(appDatabaseProvider));
});

/// What typed words begin: the household's own things, then the word list's.
final grocerySuggestionServiceProvider =
    Provider<GrocerySuggestionService>((ref) {
  return GrocerySuggestionService(
    ref.watch(appDatabaseProvider),
    prior: ref.watch(householdPriorServiceProvider),
  );
});

/// On-device purchase-cadence restock predictor. Pure reads, no network.
final restockServiceProvider = Provider<RestockService>((ref) {
  return RestockService(
    ref.watch(appDatabaseProvider),
    prior: ref.watch(householdPriorServiceProvider),
    learning: ref.watch(learningServiceProvider),
  );
});

/// Where every correction a person makes is learned.
final learningServiceProvider = Provider<LearningService>((ref) {
  return LearningService(
    ref.watch(appDatabaseProvider),
    onLocalWrite: ref.watch(syncSchedulerProvider).noteLocalWrite,
  );
});

/// Grocery graph repository — handles delta sync + SSE invalidation.
final groceryRepositoryProvider =
    FutureProvider<GroceryRepository>((ref) async {
  final db = ref.watch(appDatabaseProvider);
  return GroceryRepository.create(db, ref);
});

/// Changes whenever [groupId]'s purchase history does.
final purchaseRevisionProvider =
    StreamProvider.autoDispose.family<String, String>((ref, groupId) {
  return ref.watch(appDatabaseProvider).watchGroupPurchaseRevision(groupId);
});

/// Changes whenever someone in [groupId] waves an offered item away.
final wavedAwayProvider =
    StreamProvider.autoDispose.family<int, String>((ref, groupId) {
  return ref.watch(learningServiceProvider).watchWavedAway(groupId);
});

/// What [groupId] is running low on, computed on-device. Read again after
/// every purchase, so a just-checked item leaves the strip, and when a
/// housemate waved something away.
final runningLowProvider = FutureProvider.autoDispose
    .family<List<RestockSuggestion>, String>((ref, groupId) async {
  await ref.watch(purchaseRevisionProvider(groupId).future);
  await ref.watch(wavedAwayProvider(groupId).future);
  // More than are shown: what is on the list already is left out there.
  return ref.read(restockServiceProvider).due(groupId: groupId, limit: 40);
});

/// Best-effort shell preload for the grocery graph.
///
/// This must stay bounded: the app shell watches it during normal navigation,
/// and widget tests should not be held open by a persistent SSE loop.
final groceryGraphSyncProvider =
    FutureProvider.family<void, String>((ref, groupId) async {
  final repo = await ref.watch(groceryRepositoryProvider.future);
  try {
    await repo.pullDelta(groupId).timeout(const Duration(seconds: 3));
  } catch (_) {
    // Non-critical preload; list and scan flows still work from local data.
  }
});
