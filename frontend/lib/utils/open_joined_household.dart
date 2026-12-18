import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/group_models.dart';
import '../providers/group_provider.dart';
import '../providers/list_provider.dart';
import '../router.dart' show currentGroupIdProvider, resetLastShellTab;

/// Where someone who just joined [group] lands (D-79): the household's newest
/// open list, the one they were most likely invited into, not Home. Seeds the
/// household cache, makes it the active one and asks the server for its
/// lists; null when it has none (or they could not be read), and the caller
/// goes Home instead.
Future<String?> landingAfterJoin(WidgetRef ref, Group group) async {
  try {
    await refreshCachedGroups(ref, ensure: group);
  } catch (_) {}
  await ref.read(currentGroupIdProvider.notifier).set(group.id);
  await resetLastShellTab();
  try {
    final lists = await ref.read(listRepositoryProvider.future);
    try {
      await lists.refreshLists(group.id);
    } catch (_) {
      // Offline right after joining: whatever this device already holds.
    }
    final open = (await lists.getListsByGroupOnce(group.id))
        .where((l) => !l.isArchived)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final newest = open.firstOrNull;
    if (newest == null) return null;
    return '/lists/${Uri.encodeComponent(newest.id)}';
  } catch (_) {
    return null;
  }
}
