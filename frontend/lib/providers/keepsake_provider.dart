import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../moments/memory/keepsakes.dart';
import 'group_provider.dart' show cachedGroupsProvider;
import 'recipe_provider.dart';

/// Keepsakes taken down from [groupId]'s board on this phone.
String keepsakeRemovedKey(String groupId) => 'keepsake_removed:$groupId';

/// Keepsakes already pinned in once on this phone (their pin-in played).
String keepsakeSeenKey(String groupId) => 'keepsake_seen:$groupId';

/// How far back a recipe's round cook can lie and still be up: a keepsake
/// stays two weeks, and waits at most a few weeks behind others.
const _recentCooks = Duration(days: 60);

/// The most recipes read for their counts (pages of 50).
const _recipePages = 4;

/// The keepsake on [groupId]'s pinwall board now (plan 072, tier 4), or
/// null. Derived from the household's rows on this phone: the household's
/// age, and its cooks with the server's all-time counts. Read only while
/// the board is open.
final boardKeepsakeProvider = FutureProvider.autoDispose
    .family<KeepsakeFact?, String>((ref, groupId) async {
  final now = DateTime.now();
  final facts = <KeepsakeFact>[];
  try {
    final groups = await ref.watch(cachedGroupsProvider.future);
    final group = groups.firstWhereOrNull((g) => g.id == groupId);
    if (group != null) {
      facts.addAll(householdKeepsakes(
        groupId: groupId,
        name: group.name,
        createdAt: group.createdAt,
        now: now,
      ));
    }
  } catch (_) {}
  try {
    final cooks = await ref.watch(householdCooksProvider(groupId).future);
    final since = now.subtract(_recentCooks);
    // A round cook can only be recent when some cook is.
    if (cooks.cooks.any((c) => c.cookedAt.isAfter(since))) {
      final service = await ref.read(recipeServiceProviderAsync.future);
      final recipes = <KeepsakeRecipe>[];
      for (var page = 0; page < _recipePages; page++) {
        final batch =
            await service.listRecipes(groupId: groupId, offset: page * 50);
        recipes.addAll([
          for (final r in batch)
            (
              id: r.id,
              title: r.title,
              groupId: r.groupId,
              cookCount: r.cookCount
            ),
        ]);
        if (batch.length < 50) break;
      }
      facts.addAll(recipeKeepsakes(cooks: cooks, recipes: recipes));
    }
  } catch (_) {
    // Unsure is silent: the recipes' keepsakes wait for a read that works.
  }
  final prefs = await SharedPreferences.getInstance();
  final removed = prefs.getStringList(keepsakeRemovedKey(groupId))?.toSet() ??
      const <String>{};
  return keepsakeOnBoard(facts, now: now, removed: removed);
});

/// Takes [id] down from [groupId]'s board on this phone, for good.
Future<void> takeDownKeepsake(String groupId, String id) async {
  final prefs = await SharedPreferences.getInstance();
  final key = keepsakeRemovedKey(groupId);
  final removed = prefs.getStringList(key) ?? const <String>[];
  if (removed.contains(id)) return;
  await prefs.setStringList(key, [...removed, id]);
}
