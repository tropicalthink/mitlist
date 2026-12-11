import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../router.dart' show currentGroupIdProvider;
import '../services/sse_service.dart';
import '../utils/active_group_context.dart';
import 'external_calendar_provider.dart' show currentUserIdProvider;
import 'group_provider.dart';
import 'list_provider.dart' show sseServiceProvider;

/// The household is no longer this person's: refresh the household list and
/// move the app to another household, or to none. Leaving, deleting and
/// [householdDepartureProvider] all end here.
final moveOffHouseholdProvider = Provider<Future<void> Function()>((ref) {
  return () async {
    await ref.read(refreshCachedGroupsProvider)();
    final groups = await ref.read(cachedGroupsProvider.future);
    await ref
        .read(currentGroupIdProvider.notifier)
        .set(resolveActiveGroupId(groups, ref.read(currentGroupIdProvider)));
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
      if (ended) await ref.read(moveOffHouseholdProvider)();
    } catch (_) {
      // Offline or signed out meanwhile: the app stays where it is until the
      // household list is next read, as before.
    }
  });
  ref.onDispose(sub.cancel);
});
