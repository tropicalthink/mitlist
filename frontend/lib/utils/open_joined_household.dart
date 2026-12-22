import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/group_models.dart';
import '../providers/group_provider.dart';
import '../providers/list_provider.dart';
import '../repositories/list_repository.dart';
import '../router.dart' show currentGroupIdProvider, resetLastShellTab;
import 'silent_failure.dart';

/// Where someone who just joined [group] lands (D-79): the household's newest
/// open list, the one they were most likely invited into, not Home. Seeds the
/// household cache, makes it the active one and asks the server for its
/// lists; null when it has none (or they could not be read), and the caller
/// goes Home instead.
Future<String?> landingAfterJoin(WidgetRef ref, Group group) =>
    landingAfterJoinIn(
        ProviderScope.containerOf(ref.context, listen: false), group);

/// [landingAfterJoin] for a caller that may be gone by the time the join
/// answers (a sheet swiped away mid-join): the household still becomes the
/// active one.
Future<String?> landingAfterJoinIn(
    ProviderContainer container, Group group) async {
  try {
    await container.read(refreshCachedGroupsProvider)(ensure: group);
  } catch (e, st) {
    reportSilentFailure(e, st);
  }
  await container.read(currentGroupIdProvider.notifier).set(group.id);
  await resetLastShellTab();
  try {
    final lists = await container.read(listRepositoryProvider.future);
    try {
      await lists.refreshLists(group.id);
    } catch (_) {
      // Offline right after joining: whatever this device already holds.
    }
    // The server names the list (`open_list_id` on the join's answer).
    final named = group.openListId;
    if (named != null) return await _filled(lists, named);
    final open = (await lists.getListsByGroupOnce(group.id))
        .where((l) => !l.isArchived)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final newest = open.firstOrNull;
    if (newest == null) return null;
    return await _filled(lists, newest.id);
  } catch (_) {
    return null;
  }
}

/// The path of [listId] once what is on it is here too, so it opens as it is
/// rather than empty. Not for long: on a slow line the list says it loads.
Future<String> _filled(ListRepository lists, String listId) async {
  try {
    await lists.refreshItems(listId).timeout(const Duration(seconds: 2));
  } catch (_) {
    // The list asks again when it opens.
  }
  return '/lists/${Uri.encodeComponent(listId)}';
}
