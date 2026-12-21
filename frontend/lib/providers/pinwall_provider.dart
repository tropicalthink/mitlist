import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/group_models.dart';
import '../models/pinwall_media_models.dart';
import '../models/pinwall_models.dart';
import '../providers/chore_provider.dart';
import '../providers/finance_provider.dart';
import '../providers/list_provider.dart';
import '../providers/presence_provider.dart' show boardMembersProvider;
import '../repositories/pinwall_repository.dart';
import '../services/pinwall_service.dart';
import '../services/response_cache_interceptor.dart';

final pinwallServiceProviderAsync = FutureProvider<PinwallService>((ref) async {
  return PinwallService.create(ref);
});

final pinwallRepositoryProvider =
    FutureProvider<PinwallRepository>((ref) async {
  final db = ref.watch(appDatabaseProvider);
  final service = await ref.read(pinwallServiceProviderAsync.future);
  return PinwallRepository(
    db: db,
    remote: service,
    onLocalWrite: ref.watch(syncSchedulerProvider).noteLocalWrite,
    // Read only when a linked note syncs: the board needs none of them.
    resolveLinkedId: (type, id) async => switch (type) {
      'list' =>
        (await ref.read(listRepositoryProvider.future)).resolveListId(id),
      'chore' => (await ref.read(choreRepositoryProvider.future)).resolveId(id),
      'expense' =>
        (await ref.read(financeRepositoryProvider.future)).resolveId(id),
      _ => id,
    },
  );
});

final pinwallMediaByPostProvider = FutureProvider.family<List<PinwallMediaItem>,
    ({String groupId, String postId})>(
  (ref, args) async {
    // A note pinned offline has no server row yet, so no photos either; asking
    // the server about its temp id would only earn an error per card.
    if (args.postId.startsWith('local-')) return const [];
    final svc = await ref.read(pinwallServiceProviderAsync.future);
    Future<List<PinwallMediaItem>> fetch() =>
        svc.listPostAttachments(groupId: args.groupId, postId: args.postId);
    // Most notes have no photos. When the last answer said so, show that at
    // once instead of a loading thumbnail on every note, and let the live
    // answer replace it. A cached list with photos is not reused: its image
    // links may have expired.
    List<PinwallMediaItem>? cached;
    try {
      cached = await ResponseCacheInterceptor.savedOnly(fetch);
    } catch (_) {
      // A failed cache read falls through to the live fetch, which reports its own errors.
    }
    if (cached == null || cached.isNotEmpty) return fetch();
    var disposed = false;
    ref.onDispose(() => disposed = true);
    unawaited(fetch().then((fresh) {
      if (!disposed && fresh.isNotEmpty) ref.state = AsyncData(fresh);
    }).catchError((Object _) {}));
    return const [];
  },
);

final pinwallPostsByGroupProvider =
    StreamProvider.family<List<PinwallPost>, String>((ref, groupId) async* {
  ref.keepAlive();
  final repo = await ref.watch(pinwallRepositoryProvider.future);
  final fresh = await repo.getFreshPosts(groupId);
  if (fresh != null) {
    yield fresh;
    yield* repo.watchPosts(groupId);
    return;
  }
  final cached = await repo.getPostsOnce(groupId);
  if (cached.isNotEmpty) {
    yield cached;
    // Best-effort background refresh.
    unawaited(
      // The cached notes are on screen; this refresh is best-effort.
      repo.refreshPosts(groupId).catchError((_) {}),
    );
    // Keep yielding cache updates.
    yield* repo.watchPosts(groupId);
    return;
  }

  // No cache yet (fresh group / fresh install): fetch once so we don't render
  // an empty wall forever.
  try {
    await repo.refreshPosts(groupId);
  } catch (_) {
    // If refresh fails, still fall back to watching cache (may remain empty).
  }
  yield* repo.watchPosts(groupId);
});

/// Note authors by user id, as the household calls them: first names, with a
/// last initial where two members share one. Read from the household roster
/// (former members included), which the response cache serves offline. A
/// member the roster cannot name is left out, so the note says "Member"
/// rather than an id.
final pinwallAuthorNamesProvider =
    Provider.family<Map<String, String>, String>((ref, groupId) {
  final members = ref.watch(boardMembersProvider(groupId)).valueOrNull;
  return householdFirstNames(members ?? const []);
});

/// First names for [members], keyed by user id. Two members with the same
/// first name get their last initial ("Sam B.", "Sam O.").
Map<String, String> householdFirstNames(List<GroupMemberProfile> members) {
  final words = <String, List<String>>{};
  for (final m in members) {
    final name = m.displayName.trim();
    // GroupMemberProfile.fromJson falls back to the id when the row has no
    // name; that is not a name to show.
    if (name.isEmpty || name == m.userId) continue;
    words[m.userId] = name.split(RegExp(r'\s+'));
  }
  final firstCounts = <String, int>{};
  for (final w in words.values) {
    firstCounts[w.first] = (firstCounts[w.first] ?? 0) + 1;
  }
  return {
    for (final e in words.entries)
      e.key: firstCounts[e.value.first]! > 1 && e.value.length > 1
          ? '${e.value.first} ${e.value.last[0]}.'
          : e.value.first,
  };
}

/// How many pinwall boards are open (plan 072): a note pinned with one open
/// lands on the board, not on Home's wall under it.
class PinwallBoardsOpen {
  int count = 0;
  bool get any => count > 0;
}

final pinwallBoardsOpenProvider =
    Provider<PinwallBoardsOpen>((ref) => PinwallBoardsOpen());
