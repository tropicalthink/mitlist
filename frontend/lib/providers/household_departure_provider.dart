import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/group_models.dart';
import '../router.dart' show currentGroupIdProvider;
import '../services/sse_service.dart';
import '../utils/active_group_context.dart';
import 'external_calendar_provider.dart' show currentUserIdProvider;
import 'group_provider.dart';
import 'list_provider.dart' show sseServiceProvider;
import 'outbox_provider.dart' show outboxCoordinatorProvider;

/// The household is no longer this person's: refresh the household list and
/// move the app to another household, or to none. Leaving, deleting and
/// [householdDepartureProvider] all end here. [forget] drops that household
/// from this device's cache at once, so it is gone even while offline.
final moveOffHouseholdProvider =
    Provider<Future<void> Function({String? forget})>((ref) {
  return ({String? forget}) async {
    await ref.read(refreshCachedGroupsProvider)(forget: forget);
    final groups = await ref.read(cachedGroupsProvider.future);
    await ref
        .read(currentGroupIdProvider.notifier)
        .set(resolveActiveGroupId(groups, ref.read(currentGroupIdProvider)));
  };
});

/// The household the app was just moved off because it is no longer this
/// person's (its name), for the app to say so; null otherwise.
final householdGoneNoticeProvider = StateProvider<String?>((ref) => null);

/// Switches the app to [groupId] when it is one of this person's
/// households, and does nothing otherwise: a push or an inbox row can name a
/// household they have since left.
final switchToOwnHouseholdProvider =
    Provider<Future<void> Function(String groupId)>((ref) {
  return (groupId) async {
    List<Group> groups;
    try {
      groups = await ref.read(cachedGroupsProvider.future);
    } catch (_) {
      return;
    }
    if (!groups.any((g) => g.id == groupId)) return;
    await ref.read(currentGroupIdProvider.notifier).set(groupId);
  };
});

/// Households being left or deleted on this device right now: the settings
/// sheet moves the app off them and says so itself.
final householdsEndingHereProvider = Provider<Set<String>>((ref) => <String>{});

/// Leaves [groupId] as [userId], the person on this device, and moves the
/// app off it. Throws what the server said when they could not leave.
final leaveHouseholdProvider =
    Provider<Future<void> Function(String groupId, String userId)>((ref) {
  return (groupId, userId) async {
    final endingHere = ref.read(householdsEndingHereProvider)..add(groupId);
    try {
      // What they did here is the household's: once they have left, the
      // server refuses whatever this device had not sent yet.
      try {
        await ref
            .read(outboxCoordinatorProvider)
            .valueOrNull
            ?.sendEverythingQueued();
      } catch (_) {
        // Leaving does not wait on a change that cannot go.
      }
      final service = await ref.read(groupServiceProviderAsync.future);
      await service.removeMember(groupId, userId);
      await ref.read(moveOffHouseholdProvider)(forget: groupId);
    } finally {
      endingHere.remove(groupId);
    }
  };
});

/// Moves the app off its household when the live stream says it is no longer
/// this person's: the household was deleted, this person was removed or left
/// it on another device, or the stream was refused because they are no
/// longer a member (it happened while the app was not listening). Read once
/// after sign-in; it listens for the app's lifetime.
final householdDepartureProvider = Provider<void>((ref) {
  final sub = ref.watch(sseServiceProvider).events.listen((event) async {
    if (event.groupId != ref.read(currentGroupIdProvider)) return;
    try {
      final ended = switch (event.type) {
        'group:deleted' || SseEvent.notAMemberType => true,
        'member:removed' || 'member:left' => event.payload['user_id'] ==
            await ref.read(currentUserIdProvider.future),
        _ => false,
      };
      if (!ended ||
          ref.read(householdsEndingHereProvider).contains(event.groupId)) {
        return;
      }
      final groups = ref.read(cachedGroupsProvider).valueOrNull ?? const [];
      final name = groups
          .where((g) => g.id == event.groupId)
          .map((g) => g.name)
          .firstOrNull;
      await ref.read(moveOffHouseholdProvider)(forget: event.groupId);
      if (name != null) {
        ref.read(householdGoneNoticeProvider.notifier).state = name;
      }
    } catch (_) {
      // Offline or signed out meanwhile: the app stays where it is until the
      // household list is next read, as before.
    }
  });
  ref.onDispose(sub.cancel);
});
