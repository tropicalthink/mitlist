import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/group_models.dart';
import '../repositories/group_repository.dart';
import '../services/api_error_mapper.dart' show isUnknownInvite;
import '../services/group_service.dart';
import 'auth_provider.dart' show authStateProvider;
import 'list_provider.dart' show appDatabaseProvider, syncSchedulerProvider;
import 'outbox_provider.dart' show connectivityServiceProvider;
import 'presence_provider.dart' show boardMembersProvider;

/// Provider for the GroupService instance.
final groupServiceProviderAsync = FutureProvider<GroupService>((ref) async {
  return await GroupService.create(ref);
});

/// Offline-first repository for the household list (Drift-cached).
final groupRepositoryProvider = FutureProvider<GroupRepository>((ref) async {
  final db = ref.watch(appDatabaseProvider);
  final service = await ref.read(groupServiceProviderAsync.future);
  final connectivity = ref.watch(connectivityServiceProvider);
  return GroupRepository(
    db: db,
    groups: service,
    onLocalWrite: ref.watch(syncSchedulerProvider).noteLocalWrite,
    isKnownOffline: () => connectivity.isKnownOffline,
  );
});

/// The welcome screen's look at an invite code before the person has an
/// account (plans/048 stage 7). A code the server does not know reads as an
/// expired one: nobody can join with it. Null whenever the lookup fails
/// (offline, an older server, the rate limit): the screen then keeps its
/// generic invite copy, and joining stays the authoritative check.
final publicInvitePreviewProvider = FutureProvider.autoDispose
    .family<PublicInvitePreview?, String>((ref, code) async {
  try {
    final service = await ref.read(groupServiceProviderAsync.future);
    return await service.previewInvitePublic(code);
  } catch (e) {
    if (isUnknownInvite(e)) {
      return const PublicInvitePreview(
        householdName: '',
        memberCount: 0,
        status: InviteStatus.expired,
      );
    }
    return null;
  }
});

/// Cached household list shared across screens.
///
/// Resolves from the Drift cache **without waiting on the network** and
/// refreshes in the background. Every screen's `_resolveGroupId()` awaits this,
/// so a blocking read here stalls the whole app behind one request.
///
/// After creating or joining a household the cache is stale by definition —
/// use [refreshCachedGroups], not a bare `ref.invalidate`, or the new household
/// will be missing from the very read that is supposed to find it.
///
/// Rebuilds when [authStateProvider] flips so a stale 401 from a prior session
/// is not reused after sign-in.
final cachedGroupsProvider = FutureProvider<List<Group>>((ref) async {
  final isAuthenticated = ref.watch(authStateProvider);
  if (!isAuthenticated) return const [];

  final repo = await ref.read(groupRepositoryProvider.future);
  return repo.loadGroups(limit: 50);
});

/// Brings the household cache up to date, then rebuilds [cachedGroupsProvider]
/// so the next read sees it. The correct call after any change to household
/// membership or settings.
///
/// Pass [ensure] with the household a create/join flow just received. It is
/// written to the cache directly, so the new household is present even if the
/// refetch below fails — which is precisely when it matters, since a flaky
/// network would otherwise leave the user staring at an error for a household
/// the server has already accepted. [forget] is the other way round: a
/// household the person just left or deleted, dropped from the cache first.
///
/// The network refresh is best-effort and never throws: the caller's own API
/// call already succeeded or failed on its own terms, and failing a completed
/// action because a cache warm-up failed would be a lie about what happened.
Future<void> refreshCachedGroups(WidgetRef ref,
        {Group? ensure, String? forget}) =>
    ref.read(refreshCachedGroupsProvider)(ensure: ensure, forget: forget);

/// [refreshCachedGroups] for code that holds a provider's `Ref`.
final refreshCachedGroupsProvider =
    Provider<Future<void> Function({Group? ensure, String? forget})>((ref) {
  return ({Group? ensure, String? forget}) async {
    final repo = await ref.read(groupRepositoryProvider.future);
    if (ensure != null) await repo.cacheGroup(ensure);
    if (forget != null) await repo.forgetGroup(forget);
    try {
      await repo.refreshGroups(limit: 50);
    } catch (_) {
      // Offline or server down. The cache still holds [ensure]; the
      // background refresh in loadGroups reconciles later.
    }
    ref.invalidate(cachedGroupsProvider);
  };
});

/// Active members of [groupId], or null while unknown. The household list
/// carries the count since plans/051; an older server leaves it out, and then
/// the roster answers (online only).
final householdMemberCountProvider =
    Provider.family<int?, String>((ref, groupId) {
  final groups = ref.watch(cachedGroupsProvider).valueOrNull;
  final group = groups?.where((g) => g.id == groupId).firstOrNull;
  if (group == null) return null;
  final count = group.memberCount;
  if (count != null) return count;
  final roster = ref.watch(boardMembersProvider(groupId)).valueOrNull;
  return roster?.where((m) => m.isActive).length;
});
