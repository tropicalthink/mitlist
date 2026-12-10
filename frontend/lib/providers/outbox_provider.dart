import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/connectivity_service.dart';
import '../services/outbox_coordinator.dart';
import '../storage/app_database.dart';
import 'account_provider.dart';
import 'auth_provider.dart';
import 'chore_provider.dart';
import 'home_widgets_provider.dart';
import 'finance_provider.dart';
import 'group_provider.dart';
import 'list_provider.dart';
import 'meal_plan_provider.dart';
import 'pinwall_provider.dart';
import 'recipe_provider.dart';

final connectivityServiceProvider = Provider<ConnectivityService>((ref) {
  final svc = ConnectivityService();
  ref.onDispose(svc.dispose);
  return svc;
});

/// Whether a mitlist server answers at a base URL (its `/healthz` says
/// "ok"). The login screen's server picker asks it before switching servers;
/// a provider so a test can point it at a scripted network.
final serverProbeProvider = Provider<Future<bool> Function(String baseUrl)>(
    (ref) => ConnectivityService.probeServer);

final outboxCoordinatorProvider =
    FutureProvider<OutboxCoordinator>((ref) async {
  final db = ref.watch(appDatabaseProvider);
  final connectivity = ref.watch(connectivityServiceProvider);
  final listRepo = await ref.watch(listRepositoryProvider.future);
  final financeRepo = await ref.watch(financeRepositoryProvider.future);
  final recipeRepo = await ref.watch(recipeRepositoryProvider.future);
  final choreRepo = await ref.watch(choreRepositoryProvider.future);
  final pinwallRepo = await ref.watch(pinwallRepositoryProvider.future);
  final accountRepo = await ref.watch(accountRepositoryProvider.future);
  final widgetOpsRepo = await ref.watch(widgetOpsRepositoryProvider.future);
  final groupRepo = await ref.watch(groupRepositoryProvider.future);
  final mealPlanRepo = await ref.watch(mealPlanRepositoryProvider.future);
  final scheduler = ref.watch(syncSchedulerProvider);

  final coordinator = OutboxCoordinator(
    db: db,
    connectivity: connectivity,
    listRepo: listRepo,
    financeRepo: financeRepo,
    recipeRepo: recipeRepo,
    choreRepo: choreRepo,
    pinwallRepo: pinwallRepo,
    accountRepo: accountRepo,
    widgetOpsRepo: widgetOpsRepo,
    groupRepo: groupRepo,
    mealPlanRepo: mealPlanRepo,
    isSignedIn: () => ref.read(authStateProvider),
    // The same scheduler the repositories report writes to, and the list
    // screen takes its hold on.
    scheduler: scheduler,
  );

  coordinator.start();
  // Repositories were built first and hold the scheduler, not the
  // coordinator; point it here so their writes open a sync session.
  scheduler.attach(coordinator.noteLocalWrite);
  ref.onDispose(() {
    scheduler.detach(coordinator.noteLocalWrite);
    coordinator.dispose();
  });
  return coordinator;
});

/// Dead-lettered ops, reactive — drives the failed-changes review sheet and
/// the per-row "failed to save" flag.
final failedOutboxOpsProvider = StreamProvider<List<OutboxOp>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return db.watchFailedOutboxOps();
});

/// Still-queued ops (not yet dead-lettered), oldest first, reactive — drives
/// the "what is syncing" list in the sync-status sheet.
final pendingOutboxOpsProvider = StreamProvider<List<OutboxOp>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return db.watchPendingOutboxOps();
});

/// Name of a cached list item by id, for labelling queued `updateItem` ops
/// whose payload carries only the patch. Best-effort: null when not cached.
final outboxListItemNameProvider =
    FutureProvider.autoDispose.family<String?, String>((ref, itemId) {
  final db = ref.watch(appDatabaseProvider);
  return db.getListItemNameById(itemId);
});

/// Ids of entities with a failed change, for per-row badging in lists.
final failedEntityIdsProvider = Provider<Set<String>>((ref) {
  final ops = ref.watch(failedOutboxOpsProvider).valueOrNull ?? const [];
  return {
    for (final op in ops)
      if (op.entityId != null) op.entityId!,
  };
});

/// Unresolved edit conflicts, reactive — drives the conflict banner + sheet.
final conflictsProvider = StreamProvider<List<Conflict>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return db.watchConflicts();
});

/// Status of the offline outbox queue.
enum OutboxStatus { online, syncing, offline, error, conflict }

class OutboxState {
  final OutboxStatus status;
  final int pendingCount;
  final int failedCount;
  final int conflictCount;

  const OutboxState({
    required this.status,
    this.pendingCount = 0,
    this.failedCount = 0,
    this.conflictCount = 0,
  });

  bool get isOffline => status == OutboxStatus.offline;
  bool get hasErrors => status == OutboxStatus.error || failedCount > 0;
  bool get hasConflicts => status == OutboxStatus.conflict || conflictCount > 0;
}

/// The banner status for these outbox counts, reachability and drain state.
OutboxState outboxStateFor(
  ({int pending, int failed, int conflicts}) counts, {
  required bool online,
  required bool draining,
}) {
  final (:pending, :failed, :conflicts) = counts;
  if (conflicts > 0) {
    return OutboxState(
      status: OutboxStatus.conflict,
      pendingCount: pending,
      failedCount: failed,
      conflictCount: conflicts,
    );
  }
  if (!online) {
    return OutboxState(
      status: OutboxStatus.offline,
      pendingCount: pending + failed,
      failedCount: failed,
    );
  }
  if (failed > 0) {
    return OutboxState(
      status: OutboxStatus.error,
      pendingCount: pending,
      failedCount: failed,
    );
  }
  // Queued ops wait for the sync session to flush (leaving the screen,
  // pausing the app, the idle window), so "pending" alone is normal and
  // silent. Only an actual drain in flight shows "Syncing"; the deferred ops
  // still count in pendingCount for the sync-status sheet.
  if (pending > 0 && draining) {
    return OutboxState(
      status: OutboxStatus.syncing,
      pendingCount: pending,
      failedCount: 0,
    );
  }
  return OutboxState(status: OutboxStatus.online, pendingCount: pending);
}

/// Watches connectivity and the outbox queue to produce a unified sync status.
///
/// Driven by events, never a timer: the counts come from one Drift watch
/// query (it re-runs only when the outbox or the conflicts change),
/// reachability from the connectivity service's verdict changes, and "a
/// drain is running" from the coordinator. An idle app runs no query and
/// sends no request for the banner.
final outboxStateProvider = StreamProvider<OutboxState>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final connectivity = ref.watch(connectivityServiceProvider);
  final controller = StreamController<OutboxState>();

  ({int pending, int failed, int conflicts})? counts;
  bool? online;
  var draining = false;
  StreamSubscription<bool>? drainingSub;
  var watchingDrains = false;

  void emit() {
    final c = counts;
    final o = online;
    if (c == null || o == null || controller.isClosed) return;
    controller.add(outboxStateFor(c, online: o, draining: draining));
  }

  // The drain state only matters with ops queued, and the coordinator exists
  // only once someone is signed in: follow it from the first pending op, so
  // the banner never waits for (or builds) the coordinator before that.
  void watchDrains() {
    if (watchingDrains) return;
    watchingDrains = true;
    ref.read(outboxCoordinatorProvider.future).then((coordinator) {
      if (controller.isClosed) return;
      draining = coordinator.isDraining;
      drainingSub = coordinator.drainingChanges.listen(
        (value) {
          draining = value;
          emit();
        },
        onDone: () {
          // A rebuilt coordinator: follow the new one from the next change.
          drainingSub = null;
          watchingDrains = false;
          draining = false;
        },
      );
      emit();
    }, onError: (Object _) {
      watchingDrains = false;
    });
  }

  final countsSub = db.watchOutboxCounts().listen((value) {
    counts = value;
    if (value.pending > 0) watchDrains();
    emit();
  }, onError: controller.addError);
  final statusSub = connectivity.onStatusChange.listen((value) {
    online = value;
    emit();
  });
  unawaited(connectivity.isOnline().then((value) {
    online ??= value;
    emit();
  }));

  ref.onDispose(() {
    countsSub.cancel();
    statusSub.cancel();
    drainingSub?.cancel();
    controller.close();
  });
  return controller.stream;
});
