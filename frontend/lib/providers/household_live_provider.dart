import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/group_id_validator.dart';
import '../services/sync_scheduler.dart';
import '../utils/coalesced_refresh.dart';
import '../utils/live_events.dart';
import 'chore_provider.dart';
import 'external_calendar_provider.dart' show currentUserIdProvider;
import 'finance_provider.dart';
import 'notification_provider.dart' show unreadNotificationCountProvider;
import 'list_provider.dart' show sseServiceProvider, syncSchedulerProvider;
import 'presence_provider.dart' show onlineMemberIdsProvider;

/// Keeps the chores and the money of household [groupId] in step with the
/// housemates, whichever tab is open: the tab bar's badges and Home read
/// them from the device, and a tab that was never opened has nothing
/// listening for it. The tab bar watches this for the open household.
///
/// While a housemate has the household open, what is changed here goes out
/// a moment after the change rather than with the session
/// ([SyncScheduler.live]), so they see it happen.
///
/// An open Money screen fetches what it shows itself
/// ([liveMoneyScreensProvider]), so nothing is asked for twice.
final householdLiveProvider =
    Provider.autoDispose.family<void, String>((ref, groupId) {
  if (!isValidGroupId(groupId)) return;
  final sse = ref.watch(sseServiceProvider);
  var gone = false;
  unawaited(sse.connect(groupId));

  unawaited(() async {
    try {
      final chores = await ref.read(choreRepositoryProvider.future);
      if (!gone) chores.attachSse(sse, groupId);
    } catch (_) {
      // No repository (signed out meanwhile): nothing to keep in step.
    }
  }());

  final money = CoalescedRefresh<String>((id) async {
    if (gone || ref.read(liveMoneyScreensProvider).contains(id)) return;
    final repo = await ref.read(financeRepositoryProvider.future);
    // The balances first: a payment confirmed meanwhile would otherwise
    // leave the debt it paid to be suggested again for a moment.
    await repo.refreshGroup(id);
    await repo.loadSettlements(id);
  });
  final inbox = CoalescedRefresh<String>((_) async {
    if (!gone) ref.invalidate(unreadNotificationCountProvider);
  });
  final sub = sse.events.listen((event) {
    if (event.groupId != groupId) return;
    if (event.changesMoney) money.schedule(groupId);
    // A browser has no push to say that news came; answering a payment
    // elsewhere takes its request off the inbox.
    if (event.type == 'notification:created' ||
        event.type.startsWith('settlement:') ||
        event.changesMembers) {
      inbox.schedule(groupId);
    }
  });

  final scheduler = ref.watch(syncSchedulerProvider);
  SyncHold? together;
  void followHousemates() {
    final me = ref.read(currentUserIdProvider).valueOrNull;
    final online = ref.read(onlineMemberIdsProvider(groupId)).valueOrNull;
    if (me != null && (online?.any((id) => id != me) ?? false)) {
      together ??= scheduler.live('household $groupId');
    } else {
      together?.release();
      together = null;
    }
  }

  ref.listen(currentUserIdProvider, (_, __) => followHousemates());
  ref.listen(onlineMemberIdsProvider(groupId), (_, __) => followHousemates(),
      fireImmediately: true);

  ref.onDispose(() {
    gone = true;
    together?.release();
    sub.cancel();
    money.cancel();
    inbox.cancel();
  });
});
