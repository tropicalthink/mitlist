import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/recipe_service.dart';
import '../providers/group_provider.dart' show cachedGroupsProvider;
import '../providers/list_provider.dart';
import '../repositories/recipe_repository.dart';
import '../router.dart' show currentGroupIdProvider;
import '../storage/app_database.dart' show AppDatabase;
import '../utils/active_group_context.dart';
import '../utils/household_cooks.dart';
import '../utils/live_events.dart';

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

/// The household cooks are recorded for and read from: the active one, null
/// without a household.
final cookHouseholdProvider = FutureProvider<String?>((ref) async {
  final preferred = ref.watch(currentGroupIdProvider);
  try {
    final groups = await ref.watch(cachedGroupsProvider.future);
    return resolveActiveGroupId(groups, preferred);
  } catch (_) {
    return preferred;
  }
});

/// [groupId]'s cooks of the last year with this device's unsent ones
/// (plans/064). Invalidate it after recording a cook or taking one back.
final householdCooksProvider = FutureProvider.autoDispose
    .family<HouseholdCooks, String>((ref, groupId) async {
  // A housemate cooked something, or took it back.
  final live = ref.watch(sseServiceProvider).events.listen((event) {
    if (event.groupId != groupId) return;
    if (event.changesCooks) ref.invalidateSelf();
  });
  ref.onDispose(live.cancel);
  final repo = await ref.watch(recipeRepositoryProvider.future);
  // A cook made here that never reached the server: its recipe was deleted.
  final dropped = repo.cooksDropped.listen((dropped) {
    if (dropped == groupId) ref.invalidateSelf();
  });
  ref.onDispose(dropped.cancel);
  // Another tab cooked something, or took back what this one shows, before it
  // was sent. While they are being read, they are read once more instead.
  var reading = true, changed = false;
  if (AppDatabase.tabsShareDatabase) {
    final queue = repo.cookQueueChanges
        .listen((_) => reading ? changed = true : ref.invalidateSelf());
    ref.onDispose(queue.cancel);
  }
  // From midnight, so that asking again asks the same thing: what is kept of
  // the last answer serves until this one, and offline.
  final now = DateTime.now();
  final since = DateTime(now.year, now.month, now.day - 365);
  HouseholdCooks cooks;
  var reads = 0;
  do {
    changed = false;
    cooks = await repo.loadCooks(groupId, since: since);
  } while (changed && ++reads < 3);
  reading = false;
  return cooks;
});

/// The active household's cooks; empty without one.
final activeHouseholdCooksProvider = FutureProvider.autoDispose<HouseholdCooks>(
  (ref) async {
    final groupId = await ref.watch(cookHouseholdProvider.future);
    if (groupId == null || groupId.isEmpty) return HouseholdCooks.empty;
    return ref.watch(householdCooksProvider(groupId).future);
  },
);
