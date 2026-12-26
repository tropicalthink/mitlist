import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/recipe_service.dart';
import '../providers/group_provider.dart' show cachedGroupsProvider;
import '../providers/list_provider.dart';
import '../repositories/recipe_repository.dart';
import '../router.dart' show currentGroupIdProvider;
import '../utils/active_group_context.dart';
import '../utils/household_cooks.dart';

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
    if (event.type == 'recipe:cooked' || event.isResync) ref.invalidateSelf();
  });
  ref.onDispose(live.cancel);
  final repo = await ref.watch(recipeRepositoryProvider.future);
  // From midnight, so that asking again asks the same thing: what is kept of
  // the last answer serves until this one, and offline.
  final now = DateTime.now();
  return repo.loadCooks(groupId,
      since: DateTime(now.year, now.month, now.day - 365));
});

/// The active household's cooks; empty without one.
final activeHouseholdCooksProvider = FutureProvider.autoDispose<HouseholdCooks>(
  (ref) async {
    final groupId = await ref.watch(cookHouseholdProvider.future);
    if (groupId == null || groupId.isEmpty) return HouseholdCooks.empty;
    return ref.watch(householdCooksProvider(groupId).future);
  },
);
