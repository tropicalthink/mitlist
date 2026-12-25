import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../router.dart';
import '../services/response_cache_interceptor.dart';
import '../utils/active_group_context.dart';
import 'billing_provider.dart';
import 'chore_provider.dart';
import 'finance_provider.dart';
import 'group_provider.dart';
import 'list_provider.dart';
import 'outbox_provider.dart';
import 'pinwall_provider.dart';

/// Progress of the cold-start refresh. [failed] means at least one pull did
/// not land — the cache on screen may be stale, and the banner offers a retry.
enum InitialSyncStatus { idle, syncing, done, failed }

/// Forces a server pull of the active household once per sign-in, so a cold
/// start never quietly serves yesterday's cache.
///
/// Screens keep their cache-first rendering — this runs behind them and the
/// drift streams push fresh rows into whatever is visible. What it adds over
/// the per-screen refreshes is scope (everything, not just the screen the user
/// happens to open) and honesty: those refreshes swallow failures when a cache
/// exists, while this one reports [InitialSyncStatus.failed] to the banner and
/// retries by itself when connectivity returns.
class InitialSyncNotifier extends StateNotifier<InitialSyncStatus> {
  InitialSyncNotifier(this._ref) : super(InitialSyncStatus.idle) {
    _connectivitySub =
        _ref.read(connectivityServiceProvider).onStatusChange.listen((online) {
      if (online && state == InitialSyncStatus.failed) unawaited(retry());
    });
  }

  final Ref _ref;
  StreamSubscription<bool>? _connectivitySub;

  /// Runs the refresh if it has not run yet this sign-in. Safe to call from
  /// every bootstrap path; only the first call does work.
  Future<void> start() async {
    if (state != InitialSyncStatus.idle) return;
    await _run();
  }

  /// Explicit re-run: the banner tap, or connectivity coming back.
  Future<void> retry() async {
    if (state == InitialSyncStatus.syncing) return;
    await _run();
  }

  /// Forgets the completed run so the next sign-in syncs again.
  void reset() => state = InitialSyncStatus.idle;

  Future<void> _run() async {
    state = InitialSyncStatus.syncing;
    // Known offline (a cold start in airplane mode): there is nothing to
    // pull, and trying only waits out timeouts. Report it as not done, which
    // the banner hides behind its offline state, so the connectivity listener
    // above runs it once the network is back.
    if (!await _ref.read(connectivityServiceProvider).isOnline()) {
      if (mounted) state = InitialSyncStatus.failed;
      return;
    }
    // Live answers only: every refresh below writes into Drift, and a stale
    // HTTP-cache body would roll the cache back (see ResponseCacheInterceptor).
    await ResponseCacheInterceptor.liveOnly(_pull);
  }

  Future<void> _pull() async {
    var failures = 0;
    try {
      // Membership first — it validates the persisted active-group choice.
      final groupNotifier = _ref.read(currentGroupIdProvider.notifier);
      await groupNotifier.ensureLoaded();
      if (!await _guard(() async =>
          (await _ref.read(groupRepositoryProvider.future))
              .refreshGroups(joinRunning: true))) {
        failures++;
      }

      // A phone or browser someone just signed in on has no saved choice, and
      // Home may not have made it yet: pull the household it will open.
      final groupId = _ref.read(currentGroupIdProvider) ??
          resolveActiveGroupId(
              await (await _ref.read(groupRepositoryProvider.future))
                  .getGroupsOnce(),
              null);
      // Billing has no local cache table; dropping the provider refetches.
      _ref.invalidate(billingStatusProvider);
      if (groupId != null) {
        final results = await Future.wait<bool>([
          _guard(() async {
            final repo = await _ref.read(listRepositoryProvider.future);
            await repo.refreshLists(groupId);
            // Home counts what is open: the lists that just arrived bring
            // only their preview lines.
            return repo.fetchUnsyncedItems(groupId);
          }),
          _guard(() async => (await _ref.read(choreRepositoryProvider.future))
              .refreshCurrentChores(groupId)),
          _guard(() async => (await _ref.read(financeRepositoryProvider.future))
              .refreshGroup(groupId)),
          _guard(() async {
            final repo = await _ref.read(pinwallRepositoryProvider.future);
            // Home's wall refreshes its notes as it opens, usually just
            // before this; a second pull moments later adds nothing.
            await repo.refreshUnderWay(groupId);
            if (await repo.getFreshPosts(groupId) != null) return;
            return repo.refreshPosts(groupId);
          }),
        ]);
        failures += results.where((ok) => !ok).length;
      }

      if (!mounted) return;
      state = failures == 0 ? InitialSyncStatus.done : InitialSyncStatus.failed;
    } catch (_) {
      if (mounted) state = InitialSyncStatus.failed;
    }
  }

  Future<bool> _guard(Future<Object?> Function() task) async {
    try {
      await task();
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    _connectivitySub?.cancel();
    super.dispose();
  }
}

final initialSyncProvider =
    StateNotifierProvider<InitialSyncNotifier, InitialSyncStatus>(
  (ref) => InitialSyncNotifier(ref),
);
