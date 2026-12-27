import 'dart:async';
import 'dart:convert';

import 'package:logger/logger.dart';

import '../repositories/account_repository.dart';
import '../repositories/outbox_drainer.dart'
    show forgetLinksTo, forgetUntoldLinks;
import '../repositories/chore_repository.dart';
import '../repositories/finance_repository.dart';
import '../repositories/group_repository.dart';
import '../repositories/list_repository.dart';
import '../repositories/meal_plan_repository.dart';
import '../repositories/pinwall_repository.dart';
import '../repositories/recipe_repository.dart';
import '../repositories/widget_ops_repository.dart';
import '../storage/app_database.dart';
import 'connectivity_service.dart';
import 'retry_backoff.dart';
import 'sync_scheduler.dart';

/// How long the app waits after the last local write before draining a sync
/// session on its own, when nothing else (leaving the screen, pausing the app)
/// has flushed it first.
const kSyncSessionIdleWindow = Duration(seconds: 20);

/// The idle window while someone else is looking ([SyncScheduler.live]): a
/// burst of adds still goes out as one request, a moment after the last.
const kLiveSessionWindow = Duration(seconds: 1);

/// The automatic retry after a drain pass that left changes queued waits up
/// to this long after the first failure, doubling per pass that got nothing
/// through, up to [kOutboxRetryCap]; see [RetryBackoff].
const kOutboxRetryBase = Duration(seconds: 2);
const kOutboxRetryCap = Duration(minutes: 2);

/// Global outbox coordinator that drains pending writes across all domains.
///
/// Each repository owns its own sync logic; this class just orchestrates
/// draining in the right order and respects connectivity.
///
/// Local writes do not drain on their own. They open a *sync session*
/// ([noteLocalWrite]) that is flushed once per screen visit: when the location
/// changes, when the app is paused, or after [sessionIdleWindow] without a new
/// write. Connectivity restores, app resumes and explicit retries still drain
/// straight away.
///
/// While the outbox is *held* ([hold], counted by the [SyncScheduler]; the
/// list detail screen holds it for as long as it is the visible route) none
/// of that happens on its own: the idle timer is not armed, and a route
/// change, connectivity restore, app resume, retry timer or plain [drain]
/// only notes that a flush is owed. Releasing the last hold flushes. Only
/// explicit flushes go through while held: [flushSession] (the app being
/// paused, a screen that needs the server to have its writes) and the manual
/// retries ([retryFailed], [retryOp]).
class OutboxCoordinator {
  final AppDatabase _db;
  final ConnectivityService _connectivity;
  final ListRepository _listRepo;
  final FinanceRepository _financeRepo;
  final RecipeRepository _recipeRepo;
  final ChoreRepository _choreRepo;
  final PinwallRepository _pinwallRepo;

  /// Account-level writes (the UI language). Optional so the domain-focused
  /// tests need not build one.
  final AccountRepository? _accountRepo;

  /// Requests replayed from home screen widgets and other native surfaces
  /// (plans/047). Optional for the same reason.
  final WidgetOpsRepository? _widgetOpsRepo;

  /// Household detail edits (rename, currency). Optional for the same reason.
  final GroupRepository? _groupRepo;

  /// Meals planned, changed or removed offline. Optional for the same reason.
  final MealPlanRepository? _mealPlanRepo;

  /// Whether a session is signed in. Ops left in the outbox at sign-out stay
  /// put until the next sign-in instead of being sent without a session.
  /// Optional; null means always.
  final bool Function()? _isSignedIn;
  final Logger _logger = Logger();

  /// Fallback flush delay for an open sync session; see [noteLocalWrite].
  final Duration sessionIdleWindow;

  /// Counts the holds (see the class doc). Shared with the repositories'
  /// local-write hook in production; a private one otherwise.
  final SyncScheduler _scheduler;

  /// A write, drain or flush was asked for while held: release flushes.
  bool _owedWhileHeld = false;

  Timer? _retryTimer;

  /// Set by [dispose]: a drain still running then must not arm a retry
  /// that would read the torn-down providers.
  bool _disposed = false;

  /// Spaces the automatic retries. A link that keeps failing (one bar, a
  /// proxy whose backend is down) was retried every five seconds forever;
  /// now each pass that gets nothing through waits longer, with jitter, and
  /// the first pass that does, or the connection coming back, starts over.
  final RetryBackoff _retryBackoff;
  Timer? _sessionTimer;
  bool _isDraining = false;

  /// Completes when the running drain ends.
  Completer<void>? _drainDone;
  final _drainingChanges = StreamController<bool>.broadcast();
  StreamSubscription<bool>? _connectivitySub;
  String? _lastLocation;

  OutboxCoordinator({
    required AppDatabase db,
    required ConnectivityService connectivity,
    required ListRepository listRepo,
    required FinanceRepository financeRepo,
    required RecipeRepository recipeRepo,
    required ChoreRepository choreRepo,
    required PinwallRepository pinwallRepo,
    AccountRepository? accountRepo,
    WidgetOpsRepository? widgetOpsRepo,
    GroupRepository? groupRepo,
    MealPlanRepository? mealPlanRepo,
    bool Function()? isSignedIn,
    this.sessionIdleWindow = kSyncSessionIdleWindow,
    SyncScheduler? scheduler,
    RetryBackoff? retryBackoff,
  })  : _db = db,
        _retryBackoff = retryBackoff ??
            RetryBackoff(base: kOutboxRetryBase, cap: kOutboxRetryCap),
        _scheduler = scheduler ?? SyncScheduler(),
        _accountRepo = accountRepo,
        _widgetOpsRepo = widgetOpsRepo,
        _groupRepo = groupRepo,
        _mealPlanRepo = mealPlanRepo,
        _isSignedIn = isSignedIn,
        _connectivity = connectivity,
        _listRepo = listRepo,
        _financeRepo = financeRepo,
        _recipeRepo = recipeRepo,
        _choreRepo = choreRepo,
        _pinwallRepo = pinwallRepo {
    _scheduler.addHoldListener(_onHoldChanged);
  }

  /// True while a [SyncHold] keeps the outbox from draining on its own.
  bool get isHeld => _scheduler.isHeld;

  /// Takes a hold on the outbox; see the class doc. Release it with
  /// [SyncHold.release], which flushes once no hold is left.
  SyncHold hold(String reason) => _scheduler.hold(reason);

  void _onHoldChanged(bool held) {
    if (held) {
      // A session armed before the hold waits for its release instead.
      if (_sessionTimer?.isActive ?? false) _owedWhileHeld = true;
      _sessionTimer?.cancel();
      _sessionTimer = null;
      return;
    }
    // Always flush on release, even when nothing was noted: a drain that
    // was running when the hold began may have left ops behind it, and a
    // flush with an empty queue costs one count query.
    _owedWhileHeld = false;
    unawaited(flushSession(reason: 'hold released'));
  }

  /// Start listening to connectivity changes and drain when back online.
  ///
  /// Idempotent: cancels any existing subscription before re-subscribing.
  void start() {
    // Pinwall endpoints have no edit-conflict semantics — every pinwall 409
    // was the idempotency middleware rejecting a reused key, recorded as a
    // conflict by mistake. Those rows kept the "needs your review" banner up
    // with nothing to resolve; sweep any that older builds left behind.
    unawaited(_db.resolveConflictsByEntityTypes(const [
      'createPinwallPost',
      'deletePinwallPost',
      'updatePinwallPost',
      'updatePinwallPostPosition',
    ]));
    _connectivitySub?.cancel();
    _connectivitySub = _connectivity.onStatusChange.listen((online) {
      if (online) {
        _logger.i('Connectivity restored; draining outbox');
        _retryBackoff.reset();
        drain();
      }
    });
    // Initial drain if already online.
    _connectivity.isOnline().then((online) {
      if (online) drain();
    });
  }

  /// Whether a sync session is open: a local write was queued and its
  /// fallback flush timer is still armed, or the outbox is held and owes a
  /// flush on release.
  bool get hasPendingSession =>
      (_sessionTimer?.isActive ?? false) || (isHeld && _owedWhileHeld);

  /// Whether a drain pass is running right now.
  bool get isDraining => _isDraining;

  /// Emits [isDraining] each time a drain pass starts or ends.
  Stream<bool> get drainingChanges => _drainingChanges.stream;

  void _setDraining(bool draining) {
    _isDraining = draining;
    if (draining) {
      _drainDone = Completer<void>();
    } else {
      _drainDone?.complete();
      _drainDone = null;
    }
    if (!_drainingChanges.isClosed) _drainingChanges.add(draining);
  }

  /// Records that a repository queued an op. Opens (or extends) the sync
  /// session by re-arming the idle fallback; never drains by itself, so it is
  /// safe to call from anywhere, including inside a Drift transaction.
  void noteLocalWrite() {
    if (isHeld) {
      // Held: the write waits for the release, not for an idle window.
      _owedWhileHeld = true;
      return;
    }
    _sessionTimer?.cancel();
    final window = _scheduler.isLive && kLiveSessionWindow < sessionIdleWindow
        ? kLiveSessionWindow
        : sessionIdleWindow;
    _sessionTimer = Timer(window, () {
      _sessionTimer = null;
      unawaited(flushSession(reason: 'idle window elapsed'));
    });
  }

  /// Ends the current sync session and drains now. Explicit, so it goes
  /// through a hold (which stays in place); see the class doc.
  Future<void> flushSession({String? reason}) async {
    _sessionTimer?.cancel();
    _sessionTimer = null;
    _logger.i('Flushing sync session${reason == null ? '' : ' ($reason)'}');
    // A drain already running may have passed what was queued since: let it
    // end, then send the rest.
    // Two flushes waiting on one drain: the first starts the next pass, the
    // second waits for that one too.
    for (var running = _drainDone; running != null; running = _drainDone) {
      await running.future;
      if (_disposed) return;
    }
    return _drainNow();
  }

  /// Sends everything queued, and what a sent change queues behind it (a
  /// line's link to a dinner follows the dinner, a receipt's tick its
  /// expense), before a moment after which the server would refuse it all:
  /// leaving a household. Ends once nothing waits, a pass sent nothing
  /// (offline, or the server refuses), or after [limit].
  Future<void> sendEverythingQueued(
      {Duration limit = const Duration(seconds: 8)}) async {
    final clock = Stopwatch()..start();
    for (var pass = 0; pass < 4; pass++) {
      final waiting = await _db.outboxPendingIds();
      final left = limit - clock.elapsed;
      if (waiting.isEmpty || left <= Duration.zero) return;
      await flushSession(reason: 'everything, now')
          .timeout(left, onTimeout: () {});
      final still = await _db.outboxPendingIds();
      if (still.containsAll(waiting)) return;
    }
  }

  /// Tells the coordinator the router moved to [location]. Leaving a screen
  /// ends its editing session, so a pending session is flushed; navigation
  /// on a quiet app (nothing queued) does nothing.
  void onLocationChanged(String location) {
    final previous = _lastLocation;
    _lastLocation = location;
    if (previous == location) return;
    // Held: the screen holding the outbox flushes when it lets go.
    if (isHeld) return;
    if (!hasPendingSession) return;
    unawaited(flushSession(reason: 'route change'));
  }

  /// Drain all pending outbox operations once.
  ///
  /// Safe to call multiple times; internally guarded by [_isDraining]. While
  /// the outbox is held, a plain drain (connectivity restore, app resume, the
  /// retry timer, the banner's fallback nudge) is deferred to the release;
  /// [force] (an explicit user retry) still goes through.
  Future<void> drain({bool force = false}) {
    if (isHeld && !force) {
      _owedWhileHeld = true;
      return Future<void>.value();
    }
    return _drainNow(force: force);
  }

  Future<void> _drainNow({bool force = false}) async {
    if (_isDraining) return;
    if (_isSignedIn?.call() == false) {
      _logger.i('Signed out; skipping outbox drain');
      return;
    }
    // Set the flag BEFORE the first await so concurrent synchronous callers
    // are blocked even while isOnline() is still resolving.
    _setDraining(true);
    try {
      // [force] is used by an explicit user "Retry" — attempt even if the
      // reachability probe is being conservative; the user knows they're online.
      if (!force) {
        // Our server asked to be left alone for a while (Retry-After).
        final asked = _connectivity.serverAskedToWait;
        if (asked != null) {
          _logger
              .i('Server asked to wait ${asked.inSeconds}s; deferring drain');
          _scheduleRetry(asked);
          return;
        }
        final online = await _connectivity.isOnline();
        if (!online) {
          _logger.i('Offline; skipping outbox drain');
          return;
        }
      }
      final queued = await _db.outboxPendingIds();
      // Drain in dependency order: lists first (other entities may reference them)
      await _listRepo.drainOutboxOnce();
      await _recipeRepo.drainOutboxOnce();
      // After recipes: a meal planned with a recipe created offline replays
      // once that recipe's sync has rewritten its id into the op.
      await _mealPlanRepo?.drainOutboxOnce();
      await _financeRepo.drainOutboxOnce();
      await _choreRepo.drainOutboxOnce();
      await _pinwallRepo.drainOutboxOnce();
      await _accountRepo?.drainOutboxOnce();
      await _groupRepo?.drainOutboxOnce();
      await _widgetOpsRepo?.drainOutboxOnce();

      // Schedule a follow-up for what is still queued: ops that failed, and
      // ops queued during the drain. Dead-lettered ops wait for an explicit
      // retry and do not count: with them included, one failed change kept a
      // drain (and a network probe) running for as long as the app was open.
      final remaining = await _db.outboxPendingIds();
      if (remaining.isEmpty) {
        _retryBackoff.reset();
        return;
      }
      // Something queued before the pass left the queue (sent, or settled
      // for good): the server is answering, so the follow-up comes soon.
      if (queued.any((id) => !remaining.contains(id))) _retryBackoff.reset();
      _scheduleRetry(_retryBackoff.next());
    } catch (e) {
      _logger.e('Outbox drain failed: $e');
      _scheduleRetry(_retryBackoff.next());
    } finally {
      _setDraining(false);
    }
  }

  /// Re-arms dead-lettered ops and drains. Plain [drain] deliberately skips ops
  /// at the failure threshold, so the banner's "Retry" must reset them first —
  /// otherwise the button is a no-op for the very failures it offers to retry.
  Future<void> retryFailed() async {
    _retryBackoff.reset();
    await _db.resetFailedOutboxOps();
    await drain(force: true);
  }

  /// Re-arms a single dead-lettered op and drains.
  Future<void> retryOp(String opId) async {
    _retryBackoff.reset();
    await _db.resetFailedOutboxOps(id: opId);
    await drain(force: true);
  }

  /// Discards a single failed op (the "give up on this change" path).
  ///
  /// For a failed *create* the server never accepted the row, so the optimistic
  /// local entity is deleted — otherwise it lingers as ghost data the server
  /// will never have. What waits on that create goes with it, or it would
  /// go out naming an id the server never knows: changes to the thing, and
  /// things naming it (a meal planned with a recipe made offline), each
  /// discarded as if on its own row. A note linked to it is the person's own
  /// words: it stays and goes out without the link. For a failed
  /// update/delete we cannot reconstruct the
  /// server's value locally, so we drop the op and re-fetch the affected
  /// collection from the server (best-effort) to reconcile the local row.
  Future<void> discardFailedOp(String opId) async {
    final discarded = <OutboxOp>[];
    // In one step: closed half way, the app would keep a row whose create is
    // gone, or send a change to what was never made.
    await _db.transaction(() => _discard(opId, discarded));
    for (final op in discarded) {
      if (!_makesSomething(op)) await _reconcileAfterDiscard(op);
    }
  }

  static bool _makesSomething(OutboxOp op) =>
      op.type.startsWith('create') || _isWidgetAdd(op) || _isItemAdd(op);

  Future<void> _discard(String opId, List<OutboxOp> discarded) async {
    final op = await _db.getOutboxOpById(opId);
    if (op == null) return;
    discarded.add(op);

    final entityType = op.entityType;
    final entityId = op.entityId;
    final isCreate = _makesSomething(op);

    if (isCreate && entityId != null) {
      await _pinwallRepo.dropLinksTo(entityId);
      await _recipeRepo.dropMealLinksTo(entityId);
      // A line for it, or ticked by its receipt, is the person's own line
      // and tick: it stays, and no longer says what it was for.
      await forgetLinksTo(_db, entityId);
    }
    if (isCreate && entityType != null && entityId != null) {
      await _db.deleteLocalEntity(entityType, entityId);
    }
    if (op.type == 'updateItem') await forgetUntoldLinks(_db, op);
    await _db.deleteOutboxOp(opId);
    if (isCreate && entityId != null) {
      // Changes to what was never made can never be sent.
      await _db.deleteOutboxOpsForEntity(entityId);
      for (final waiting in await _db.getOutboxOpsNaming(entityId)) {
        await _discard(waiting.id, discarded);
      }
    }
  }

  /// "2 milk" for a word the list does not have yet: it adds the item.
  static bool _isItemAdd(OutboxOp op) {
    if (op.type != 'addItemAmount' || op.entityId == null) return false;
    try {
      final payload = jsonDecode(op.payloadJson);
      return payload is Map && payload['tempId'] == op.entityId;
    } catch (_) {
      return false;
    }
  }

  /// A replayed widget "add item": its optimistic row is a create too.
  static bool _isWidgetAdd(OutboxOp op) {
    if (op.type != WidgetOpsRepository.outboxType) return false;
    try {
      final payload = jsonDecode(op.payloadJson);
      return payload is Map && payload['type'] == 'list_item.add';
    } catch (_) {
      return false;
    }
  }

  /// Best-effort server re-fetch so a discarded update/delete stops showing the
  /// user's abandoned local edit. Swallows errors (offline is fine — a later
  /// refresh/SSE reconciles).
  Future<void> _reconcileAfterDiscard(OutboxOp op) async {
    try {
      final payload =
          (jsonDecode(op.payloadJson) as Map).cast<String, dynamic>();
      final groupId = payload['groupId'] as String?;
      switch (op.entityType) {
        case 'listItem':
          final listId = payload['listId'] as String?;
          if (listId != null) await _listRepo.refreshItems(listId);
        case 'chore' || 'choreSubtask' || 'choreTurn' || 'cleaningPlan':
          if (groupId != null) await _choreRepo.refreshCurrentChores(groupId);
        case 'expense':
          if (groupId != null) await _financeRepo.refreshGroup(groupId);
        case 'pinwallPost':
          if (groupId != null) await _pinwallRepo.refreshPosts(groupId);
      }
    } catch (_) {
      // Reconciliation is best-effort; the op is already gone.
    }
  }

  /// Arms the automatic retry, no sooner than our server asked for.
  void _scheduleRetry(Duration delay) {
    if (_disposed) return;
    final asked = _connectivity.serverAskedToWait;
    _retryTimer?.cancel();
    _retryTimer = Timer(asked != null && asked > delay ? asked : delay, drain);
  }

  void dispose() {
    _disposed = true;
    _scheduler.removeHoldListener(_onHoldChanged);
    _connectivitySub?.cancel();
    _connectivitySub = null;
    _retryTimer?.cancel();
    _sessionTimer?.cancel();
    _sessionTimer = null;
    _drainingChanges.close();
  }
}
