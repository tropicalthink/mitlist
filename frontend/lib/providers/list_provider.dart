import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/list_models.dart';
import '../repositories/list_repository.dart';
import '../services/list_service.dart';
import '../services/scan/local_item_promotion_service.dart';
import '../services/sse_service.dart';
import '../services/sync_scheduler.dart';
import '../services/canonical_display.dart' show groceryDisplayLang;
import '../services/words/word_assets.dart';
import '../services/words/words.dart';
import '../storage/app_database.dart';
import 'grocery_provider.dart';
import 'oauth_provider.dart';

/// Singleton SSE service. Disposed when the Riverpod container tears down.
/// Makes no connect attempts while the device is known offline; app.dart
/// wakes it when the connectivity verdict flips back.
final sseServiceProvider = Provider<SseService>((ref) {
  final svc = SseService(
    null,
    null,
    () => ref.read(connectivityServiceProvider).isKnownOffline,
    null,
    null,
    (reachable) => ref
        .read(connectivityServiceProvider)
        .reportRequestOutcome(reachable: reachable),
  );
  ref.onDispose(svc.dispose);
  return svc;
});

final listServiceProviderAsync = FutureProvider<ListService>((ref) async {
  return await ListService.create(ref);
});

/// Forwards "an op was queued" from every repository to the outbox
/// coordinator's sync session. Dependency-free on purpose: the repositories
/// are built before the coordinator (which needs them), so they take this
/// holder and `outboxCoordinatorProvider` attaches itself once it exists.
final syncSchedulerProvider = Provider<SyncScheduler>((ref) => SyncScheduler());

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase()..attachReference(wordReference);
  ref.onDispose(() => db.close());
  return db;
});

/// Reads what the app knows about words from its files ([loadWords]): the
/// model and the rarer names. The commoner names are code and there before.
final grocerySeedProvider = FutureProvider<void>((ref) async {
  ref.keepAlive();
  await loadWords(ref.watch(appDatabaseProvider));
});

/// Live per-list (open, total) item counts for the hub cards' "N left" label.
/// Straight from the local DB; lists never synced locally have no entry and
/// cards fall back to the server-provided item_count.
final listItemCountsProvider =
    StreamProvider.family<Map<String, ({int open, int total})>, String>(
        (ref, groupId) {
  final db = ref.watch(appDatabaseProvider);
  return db.watchItemCountsByGroup(groupId);
});

/// How many bought-together links one purchase upload may carry. An older
/// server does not say and takes 250; the app never sends more than 2,000,
/// whatever a server says, so an upload stays far below the 1 MB body cap.
final purchasePeerLinksProvider = FutureProvider<int>((ref) async {
  final data = await ref.watch(serverProvidersAnswerProvider.future);
  final said = data?['purchase_peer_links'];
  if (said is! num) return ListRepository.kDefaultPurchasePeerLinks;
  return said.toInt().clamp(ListRepository.kDefaultPurchasePeerLinks, 2000);
});

final listRepositoryProvider = FutureProvider<ListRepository>((ref) async {
  final db = ref.watch(appDatabaseProvider);
  final service = await ref.read(listServiceProviderAsync.future);
  final groceryRepo = await ref.read(groceryRepositoryProvider.future);
  final repo = ListRepository(
    db: db,
    remote: service,
    groceryRepo: groceryRepo,
    onLocalWrite: ref.watch(syncSchedulerProvider).noteLocalWrite,
    promotionService: LocalItemPromotionService(
      db,
      // A word the list lacks shelves with its kind, where that is sure.
      shelfHint: (name) async {
        final kind = Words.shipped.kindOf(name, lang: groceryDisplayLang);
        return kind.isEmpty ? null : (category: kind, unit: '');
      },
    ),
  );
  repo.syncsLists = true;
  // A server that takes more bought-together links per upload says so;
  // asked on the first drain.
  repo.purchasePeerLinksLookup =
      () => ref.read(purchasePeerLinksProvider.future);
  // What a line is for goes only to a server that takes it (plans/072).
  var askedAgain = false;
  repo.itemLinksLookup = () async {
    bool? links(Map<String, dynamic>? answer) =>
        answer == null ? null : answer['item_links'] == true;
    final known = links(await ref.read(serverProvidersAnswerProvider.future));
    if (known == true || (known == false && askedAgain)) return known;
    // Asked before the server was updated: ask once more this run. Never
    // answered (the app opened offline): ask at each sync until it does.
    if (known == false) askedAgain = true;
    return links(await ref.refresh(serverProvidersAnswerProvider.future));
  };
  // Which receipt ticked a line goes only to a server that keeps it
  // (plans/072 thread 3).
  repo.receiptInkLookup = () async =>
      switch (await ref.read(serverProvidersAnswerProvider.future)) {
        null => null,
        final answer => answer['receipt_ink'] == true,
      };
  ref.onDispose(repo.dispose);
  return repo;
});

// ---------------------------------------------------------------------------
// Offline-first cached streams (DB-first)
// ---------------------------------------------------------------------------

final cachedListsByGroupProvider =
    StreamProvider.family<List<ItemList>, String>((ref, groupId) async* {
  ref.keepAlive();
  final repo = await ref.watch(listRepositoryProvider.future);
  yield* repo.watchListsByGroup(groupId);
});
