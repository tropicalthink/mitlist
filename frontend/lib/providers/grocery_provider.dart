import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../repositories/grocery_repository.dart';
import '../services/grocery_expense_category_service.dart';
import '../services/household_prior_service.dart';
import '../services/learning_service.dart';
import '../services/restock_service.dart';
import '../services/scan/bundled_grocery_suggestion_service.dart';
import '../services/scan/canonical_link_service.dart';
import '../services/scan/canonical_resolver_service.dart';
import '../services/scan/grocery_suggestion_service.dart';
import '../services/scan/scan_pipeline_service.dart';
import '../services/scan/static_embedding_service.dart';
export 'outbox_provider.dart' show connectivityServiceProvider;
import 'list_provider.dart';
import 'ocr_provider.dart';

/// On-device static semantic embedder (pure Dart, no ML runtime).
///
/// Loads the Model2Vec-distilled vocab + catalog bundles lazily. Returns an
/// instance that degrades gracefully (returns []) if the bundle is absent.
final staticEmbeddingServiceProvider = Provider<StaticEmbeddingService>((ref) {
  final service = StaticEmbeddingService();
  ref.onDispose(service.dispose);
  return service;
});

final canonicalResolverServiceProvider =
    Provider<CanonicalResolverService>((ref) {
  return CanonicalResolverService(
    ref.watch(appDatabaseProvider),
    // No classifier voter: its labels stop short of the current catalog, it
    // cannot run in tests, and resolution/gold_test measures the shipped
    // catalog + embedder without it (0 confident-wrong). An unmeasured voter
    // on top would make that gate describe a different system.
    embedder: ref.watch(staticEmbeddingServiceProvider),
    useEnsemble: true,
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

/// Local, offline grocery autocomplete over the canonical seed (alias-powered).
/// When the embedder bundle is present, results are semantically blended.
final grocerySuggestionServiceProvider =
    Provider<GrocerySuggestionService>((ref) {
  return GrocerySuggestionService(
    ref.watch(appDatabaseProvider),
    prior: ref.watch(householdPriorServiceProvider),
    embedder: ref.watch(staticEmbeddingServiceProvider),
  );
});

/// Canonical-name autocomplete that does not wait for the first-run Drift seed.
final bundledGrocerySuggestionServiceProvider =
    Provider<BundledGrocerySuggestionService>((ref) {
  return BundledGrocerySuggestionService();
});

/// On-device purchase-cadence restock predictor. Pure reads, no network.
final restockServiceProvider = Provider<RestockService>((ref) {
  return RestockService(
    ref.watch(appDatabaseProvider),
    prior: ref.watch(householdPriorServiceProvider),
    learning: ref.watch(learningServiceProvider),
  );
});

final scanPipelineProvider = FutureProvider<ScanPipelineService>((ref) async {
  final db = ref.watch(appDatabaseProvider);
  return ScanPipelineService(
    db: db,
    resolver: ref.watch(canonicalResolverServiceProvider),
    ocr: ref.watch(ocrServiceProvider),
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
