import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/ripples.dart';
import 'activity_provider.dart';
import 'external_calendar_provider.dart' show currentUserIdProvider;
import 'list_provider.dart' show sseServiceProvider;

/// The household's changes that ripple (plans/072 law 9), newest first, as
/// they concern the signed-in person: not their own doing, not about them.
/// Read from the feed's household news; read again when a housemate joins,
/// leaves or changes the household, and on an SSE resync. Empty when the
/// feed cannot be read: a ripple not known is a ripple not told.
final householdRipplesProvider =
    FutureProvider.family<List<Ripple>, String>((ref, groupId) async {
  final sub = ref.read(sseServiceProvider).events.listen((event) {
    if (event.groupId != groupId) return;
    if (event.isResync || _rippleEvents.contains(event.type)) {
      ref.invalidateSelf();
    }
  });
  ref.onDispose(sub.cancel);
  final me = await ref.watch(currentUserIdProvider.future);
  // Nobody signed in: nobody to tell.
  if (me == null) return const [];
  try {
    final service = await ref.watch(activityServiceProviderAsync.future);
    final events =
        await service.listHouseholdNews(groupId, include: rippleFeedInclude);
    return ripplesFromFeed(events, me: me);
  } catch (_) {
    return const [];
  }
});

const _rippleEvents = {
  'member:joined',
  'member:left',
  'member:removed',
  'member:stay_changed',
  'group:updated',
};

/// The ledger of ripples told in household [groupId] (pref
/// `ripple_seen:<userId>:<groupId>`), one per person and household. Its
/// first read starts it: changes from before are never told.
class RippleLedgerNotifier extends FamilyAsyncNotifier<RippleLedger, String> {
  String? _key;

  @override
  Future<RippleLedger> build(String groupId) async {
    final me = await ref.watch(currentUserIdProvider.future);
    if (me == null) return RippleLedger(since: DateTime.now());
    final key = RippleLedger.prefKey(me, groupId);
    _key = key;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    final ledger = RippleLedger.decode(raw, now: DateTime.now());
    if (raw == null) await prefs.setString(key, ledger.encode());
    return ledger;
  }

  /// Records [ripples] as told in [feature]: each is told there once.
  Future<void> markSeen(RippleFeature feature, Iterable<Ripple> ripples) async {
    final loaded = await future;
    // Two features' screens (or two consumers on one) may mark at once: build
    // on whatever the other has already recorded.
    final ledger = state.valueOrNull ?? loaded;
    final current = ref.read(householdRipplesProvider(arg)).valueOrNull;
    final next =
        ledger.markSeen(feature, ripples.map((r) => r.id), current: current);
    state = AsyncData(next);
    final key = _key;
    if (key == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, next.encode());
  }
}

final rippleLedgerProvider =
    AsyncNotifierProvider.family<RippleLedgerNotifier, RippleLedger, String>(
        RippleLedgerNotifier.new);

/// The ripples still to be told in one feature of one household, oldest
/// first. A feature screen reads this when it opens, tells what it can in
/// its own words, and marks what it told with
/// `ref.read(rippleLedgerProvider(groupId).notifier).markSeen`.
final unseenRipplesProvider = Provider.family<AsyncValue<List<Ripple>>,
    ({String groupId, RippleFeature feature})>((ref, key) {
  final ripples = ref.watch(householdRipplesProvider(key.groupId));
  final ledger = ref.watch(rippleLedgerProvider(key.groupId));
  return switch ((ripples, ledger)) {
    (AsyncData(value: final all), AsyncData(value: final told)) =>
      AsyncData(told.unseen(all, key.feature, now: DateTime.now())),
    (AsyncError(:final error, :final stackTrace), _) ||
    (_, AsyncError(:final error, :final stackTrace)) =>
      AsyncError(error, stackTrace),
    _ => const AsyncLoading(),
  };
});
