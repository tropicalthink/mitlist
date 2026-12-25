import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:dio/dio.dart' show DioException;
import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:intl/intl.dart' show DateFormat;
import 'package:uuid/uuid.dart';

import '../models/calendar_models.dart';
import '../models/list_models.dart';
import '../models/meal_plan_models.dart';
import '../models/recipe_models.dart';
import '../services/api_error_mapper.dart';
import '../services/household_staples.dart';
import '../services/learning_service.dart';
import '../services/meal_plan_service.dart';
import '../services/response_cache_interceptor.dart';
import '../storage/app_database.dart';
import '../utils/app_memory.dart';
import '../utils/grocery_merge.dart';
import '../utils/list_item_edit.dart' show formatItemAmount;
import '../utils/recipe_ingredient_sections.dart' show displayIngredientName;
import 'list_repository.dart';
import 'outbox_drainer.dart';
import 'server_answers.dart';

/// A queued meal-plan change, decoded once so every overlay agrees on it.
class PendingMealPlanChange {
  final String type;
  final String planId;
  final String? groupId;

  /// The plan as it will be once this change lands; null for a delete.
  final MealPlan? plan;

  /// The planned recipe's title, for surfaces (calendar, sync sheet) that
  /// show a meal without loading its recipe.
  final String? title;

  /// Whether the server may have this change although it has not said so (the
  /// answer was lost on the way).
  final bool mayHaveLanded;

  const PendingMealPlanChange({
    required this.type,
    required this.planId,
    this.groupId,
    this.plan,
    this.title,
    this.mayHaveLanded = false,
  });

  /// Whether [other], as the server lists it, is this new meal come back
  /// under the server's id before its answer did: one meal, not two.
  bool isTwin(String id, String group, DateTime date, String slot,
          MealEntry? entry) =>
      mayHaveLanded &&
      type == MealPlanRepository.createType &&
      plan != null &&
      entry != null &&
      id != planId &&
      group == plan!.groupId &&
      slot == plan!.slot &&
      MealPlanRepository.day(date) == MealPlanRepository.day(plan!.date) &&
      jsonEncode(entry.toJson()) == jsonEncode(plan!.entry.toJson());

  bool get isDelete => type == MealPlanRepository.deleteType;
}

/// Why [MealPlanRepository.generateShoppingListOfflineFirst] produced nothing.
enum MealPlanShoppingListFailure {
  /// No meals are planned in the window.
  noPlans,

  /// Meals are planned, but their recipes have no ingredients.
  noIngredients,

  /// Some recipes' ingredients were never loaded on this device and the
  /// server cannot be reached to fetch them.
  ingredientsUnavailable,
}

class MealPlanShoppingListException implements Exception {
  final MealPlanShoppingListFailure reason;
  const MealPlanShoppingListException(this.reason);

  @override
  String toString() => 'MealPlanShoppingListException($reason)';
}

/// What [MealPlanRepository.addShoppingList] did.
class MealPlanShoppingListResult {
  final String listId;
  final String listName;

  /// Lines written: new ones and amounts topped up.
  final int added;

  /// Open lines that already covered something.
  final int alreadyThere;

  const MealPlanShoppingListResult({
    required this.listId,
    required this.listName,
    required this.added,
    this.alreadyThere = 0,
  });
}

/// The week's list before it is written: the open shopping list it goes
/// into (null: a new one) and what it would add there.
class MealPlanShoppingDraft {
  final String groupId;
  final ItemList? list;
  final ListPlan plan;

  /// The open lines [plan] was planned against, so [ListPlan.covering] can
  /// name them.
  final List<ListItem> open;

  const MealPlanShoppingDraft({
    required this.groupId,
    required this.list,
    required this.plan,
    this.open = const [],
  });
}

/// The shopping list a household is using: of its open (not archived)
/// shopping lists, the one changed last; null when it has none.
ItemList? openShoppingList(List<ItemList> lists) => lists
    .where((l) => l.type == 'shopping' && !l.isArchived)
    .sorted((a, b) => b.updatedAt.compareTo(a.updatedAt))
    .firstOrNull;

/// The name a recipe line goes on a list under: its name, else its text.
String ingredientListName(RecipeIngredient ing) =>
    (ing.name.trim().isNotEmpty ? ing.name : ing.rawText).trim();

/// Writes [lines] onto [listId] through the list outbox: a top-up adds its
/// amount to the line it names, a new line carries no amount when it has
/// none, and amounts that did not add up go into a new line's [note], after
/// any [note] given.
Future<void> writeListLines(
  ListRepository lists,
  String listId,
  List<ListLine> lines, {
  String note = '',
}) async {
  for (final line in lines) {
    final also = [
      for (final (amount, unit) in line.alsoNeeded)
        '+ ${formatItemAmount(amount)} $unit'.trim(),
    ].join(', ');
    await lists.addItemAmountOfflineFirst(
      listId,
      // As the recipe and the review show it, and as a person types it.
      name: line.into == null ? displayIngredientName(line.name) : line.name,
      // A list line without an amount is one of the thing.
      amount: line.amount ?? 1,
      unit: line.unit,
      canonicalItemId: line.canonicalItemId,
      // What the line is for (plans/072 threads); a line already for a
      // meal stays for it.
      forMealPlanId: line.forMealPlanId,
      // A line the person already had keeps their note.
      note: line.into != null
          ? ''
          : [note, also].where((s) => s.isNotEmpty).join(' · '),
    );
  }
}

/// Meal plans over a date window: a read-through cache plus an offline
/// outbox for adding, changing and removing meals.
///
/// Reads are range-keyed so paging weeks does not evict the previous one and
/// fall back to the cache offline. Writes queue an op and show at once; the
/// cached windows are never edited for a pending change. Instead every read
/// lays the still-queued changes over what it returns ([applyPending]), so a
/// refresh landing before the drain cannot erase a meal the user just planned,
/// and a change drops out of the overlay exactly when it syncs. The calendar
/// does the same with [applyPendingToCalendar].
class MealPlanRepository {
  final AppDatabase _db;
  late final _staples =
      HouseholdStaples(LearningService(_db, onLocalWrite: _onLocalWrite));
  final MealPlanService _remote;
  late final _answers = ServerAnswers(_db);
  final Uuid _uuid;
  final bool _autoSync;

  /// Production hook for the sync session; see [_afterLocalWrite].
  final void Function()? _onLocalWrite;

  /// Whether the server takes leftovers and eating out (`meal_plan_entries`).
  /// Throws when it cannot be asked now, and the meal waits. Without it, the
  /// server is taken to.
  final Future<bool> Function()? _entriesSupported;

  /// What [OutboxOp.lastError] holds for a meal the server cannot save: a
  /// leftovers or eating-out night queued for a server too old to take it.
  /// The failed-changes list says it in the reader's language.
  static const entriesUnsupportedError = 'meal_plan_entries_unsupported';

  bool _isDraining = false;

  /// Households whose notification digest should be released once their
  /// queued edits have reached the server. See [releaseNotifications].
  final Set<String> _flushAfterDrain = {};

  static const createType = 'createMealPlan';
  static const updateType = 'updateMealPlan';
  static const deleteType = 'deleteMealPlan';
  static const opTypes = [createType, updateType, deleteType];

  /// Prefix of a meal planned on this device that has not synced yet.
  static const localIdPrefix = 'local-';

  /// Local id → server id for meals whose create synced this session. The
  /// planner keeps showing a meal under its local id until it reloads; an
  /// edit or removal made in between must name the server id, which the
  /// outbox rewrite can no longer supply once the create op is gone. The
  /// app's, not this repository's, which is rebuilt with its provider.
  static Map<String, String> get _syncedIds =>
      AppMemory.of(#syncedMealPlanIds, () => <String, String>{});

  static String resolveId(String planId) => _syncedIds[planId] ?? planId;

  /// A new start of the app, in a test that has several.
  @visibleForTesting
  static void startAnew() => _syncedIds.clear();

  /// [resolveId], for a meal another tab of the app sent too.
  String _resolved(String planId) => resolveId(_db.syncedIds[planId] ?? planId);

  /// Fires after a meal is planned, changed or removed on this device, so
  /// long-lived summaries (Home's Tonight) read again. Static because the
  /// repository is rebuilt with its provider.
  static StreamController<void> get _localChanges => AppMemory.of(
      #mealPlanLocalChanges,
      () => StreamController<void>.broadcast(sync: true));
  static Stream<void> get localChanges => _localChanges.stream;

  MealPlanRepository({
    required AppDatabase db,
    required MealPlanService remote,
    Uuid? uuid,
    bool autoSync = true,
    void Function()? onLocalWrite,
    Future<bool> Function()? entriesSupported,
  })  : _db = db,
        _remote = remote,
        _uuid = uuid ?? const Uuid(),
        _autoSync = autoSync,
        _onLocalWrite = onLocalWrite,
        _entriesSupported = entriesSupported;

  /// The meal-plan API takes `from`/`to` as pre-formatted day strings, so they
  /// are already a stable key.
  static String rangeKey(String from, String to) => '${from}_$to';

  /// One saved window, by which its answers are ordered; Home's aggregate
  /// fills today's too.
  static String answerKey(String groupId, String rangeKey) =>
      'meals:$groupId:$rangeKey';

  static String day(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  static bool _inRange(String day, String from, String to) =>
      day.compareTo(from) >= 0 && day.compareTo(to) <= 0;

  // ---------------------------------------------------------------------------
  // Reads
  // ---------------------------------------------------------------------------

  Future<List<MealPlan>> load(
    String groupId, {
    required String from,
    required String to,
  }) async {
    try {
      return await _ask(groupId, from: from, to: to);
    } catch (_) {
      final cached = await getCached(groupId, from: from, to: to);
      if (cached != null) return cached;
      _unread[(groupId, from, to)] = _answers.ask();
      // A week never fetched still shows what was planned here offline.
      final local = applyPending(const [], await pendingChanges(_db),
          groupId: groupId, from: from, to: to);
      if (local.isNotEmpty) return local;
      rethrow;
    }
  }

  /// The weeks opened here that could not be read and are not saved. What is
  /// planned in one shows from its queued changes: once those are sent, only
  /// the server has it, so the week is read then ([_readWhatWasSent]).
  final Map<(String, String, String), Asked> _unread = {};

  Future<void> _readWhatWasSent() async {
    if (_unread.isEmpty) return;
    await _db.hearOtherTabs();
    for (final MapEntry(key: week, value: asked) in {..._unread}.entries) {
      if (_answers.answeredWhile(asked, opTypes).isEmpty) continue;
      _unread.remove(week);
      final (groupId, from, to) = week;
      unawaited(_answers.readAgain(() => _ask(groupId, from: from, to: to)));
    }
  }

  Future<List<MealPlan>> _ask(
    String groupId, {
    required String from,
    required String to,
  }) async {
    final key = rangeKey(from, to);
    // Live only: the answer is written into the range cache, and a stale
    // HTTP body served offline would overwrite a newer window.
    List<MealPlan>? shown;
    await _answers.save(
        opTypes,
        () => ResponseCacheInterceptor.liveOnly(
            () => _remote.listMealPlansRaw(groupId, from: from, to: to)),
        (raw, asked) async {
      // Read before it is written: an answer that is no list of meals must
      // not replace the saved week.
      final plans = MealPlanService.parseMealPlans(raw);
      if (!_answers.takes(answerKey(groupId, key), asked, answer: raw)) {
        return;
      }
      await _db.upsertMealPlanRange(
        groupId: groupId,
        rangeKey: key,
        plansJson: jsonEncode(raw),
      );
      // Overlaid in the same step: a change that syncs between the two
      // would be in neither.
      shown = applyPending(plans, await pendingChanges(_db),
          groupId: groupId, from: from, to: to);
    });
    _unread.remove((groupId, from, to));
    return shown ??
        await getCached(groupId, from: from, to: to) ??
        applyPending(const [], await pendingChanges(_db),
            groupId: groupId, from: from, to: to);
  }

  /// The cached window with queued changes applied, or null when it was never
  /// fetched — see `CalendarRepository.getCached` on why that differs from
  /// empty.
  Future<List<MealPlan>?> getCached(
    String groupId, {
    required String from,
    required String to,
  }) =>
      _db.transaction(() async {
        final row = await _db.getMealPlanRange(groupId, rangeKey(from, to));
        if (row == null) return null;
        final plans = _decodePlans(row.plansJson);
        if (plans == null) return null;
        return applyPending(plans, await pendingChanges(_db),
            groupId: groupId, from: from, to: to);
      });

  /// Every meal of [groupId] this device knows, from every saved window with
  /// the queued changes applied: what a list line's meal link can name
  /// (plan 072 threads) without asking the server.
  Future<List<MealPlan>> knownPlans(String groupId) =>
      _db.transaction(() async {
        final byId = <String, MealPlan>{};
        for (final row in await _db.getMealPlanRanges(groupId)) {
          for (final plan
              in _decodePlans(row.plansJson) ?? const <MealPlan>[]) {
            byId[plan.id] = plan;
          }
        }
        return applyPending(byId.values.toList(), await pendingChanges(_db),
            groupId: groupId, from: '0000-01-01', to: '9999-12-31');
      });

  /// A cached range that is recent enough to reuse without another request.
  /// The Home aggregate writes this range immediately before its widgets are
  /// built, avoiding a duplicate meal-plan GET on the same screen load.
  Future<List<MealPlan>?> getFreshCached(
    String groupId, {
    required String from,
    required String to,
    Duration maxAge = const Duration(seconds: 30),
  }) async {
    final row = await _db.getMealPlanRange(groupId, rangeKey(from, to));
    // Either way: a copy saved while the clock ran ahead is not a fresh one.
    if (row == null ||
        DateTime.now().difference(row.updatedAt).abs() > maxAge) {
      return null;
    }
    return getCached(groupId, from: from, to: to);
  }

  static List<MealPlan>? _decodePlans(String json) {
    try {
      final decoded = jsonDecode(json);
      if (decoded is! List) return null;
      return MealPlanService.parseMealPlans(decoded);
    } catch (_) {
      return null;
    }
  }

  /// Whether [groupId] has meal-plan changes the server has not seen.
  Future<bool> hasPendingChanges(String groupId) async {
    final changes = await pendingChanges(_db);
    return changes.any((c) => c.groupId == null || c.groupId == groupId);
  }

  // ---------------------------------------------------------------------------
  // Overlays
  // ---------------------------------------------------------------------------

  /// Every queued meal-plan change, oldest first.
  ///
  /// Ops queued within one second share a `createdAt` (Drift stores whole
  /// seconds), so the payload's `seq` orders them.
  static Future<List<PendingMealPlanChange>> pendingChanges(
      AppDatabase db) async {
    final ops = <({OutboxOp op, Map<String, dynamic> payload})>[];
    for (final type in opTypes) {
      for (final op in await db.getOutboxOpsByType(type)) {
        try {
          final decoded = jsonDecode(op.payloadJson);
          if (decoded is Map) {
            ops.add((op: op, payload: decoded.cast<String, dynamic>()));
          }
        } catch (_) {
          // Malformed ops are the drainer's problem, not the overlay's.
        }
      }
    }
    ops.sort((a, b) {
      final byTime = a.op.createdAt.compareTo(b.op.createdAt);
      if (byTime != 0) return byTime;
      return ((a.payload['seq'] as int?) ?? 0)
          .compareTo((b.payload['seq'] as int?) ?? 0);
    });

    final changes = <PendingMealPlanChange>[];
    for (final (:op, :payload) in ops) {
      try {
        switch (op.type) {
          case createType:
            final localId = payload['localId'] as String;
            final request = (payload['request'] as Map).cast<String, dynamic>();
            final queuedAt =
                DateTime.tryParse(payload['createdAt'] as String? ?? '') ??
                    op.createdAt;
            changes.add(PendingMealPlanChange(
              type: op.type,
              planId: localId,
              groupId: request['group_id'] as String?,
              title: payload['title'] as String?,
              mayHaveLanded: outboxOpMayHaveLanded(op),
              plan: MealPlan(
                id: localId,
                groupId: request['group_id'] as String,
                date: DateTime.parse(request['date'] as String),
                slot: request['slot'] as String? ?? 'dinner',
                entry: MealEntry.fromJson(request),
                servings: request['servings'] as int? ?? 1,
                cookUserId: request['cook_user_id'] as String?,
                createdAt: queuedAt,
                updatedAt: queuedAt,
              ),
            ));
          case updateType:
            // Refused, it waits in the sync sheet; the meal shows as the
            // server holds it.
            if (!outboxChangeShows(op,
                madeHere:
                    (payload['planId'] as String).startsWith(localIdPrefix))) {
              continue;
            }
            final plan = MealPlan.fromJson(
                (payload['plan'] as Map).cast<String, dynamic>());
            changes.add(PendingMealPlanChange(
              type: op.type,
              planId: payload['planId'] as String,
              groupId: payload['groupId'] as String? ?? plan.groupId,
              title: payload['title'] as String?,
              plan: plan,
            ));
          case deleteType:
            // Refused, it waits in the sync sheet; the meal stays as the
            // server holds it.
            if (outboxOpFailedForGood(op)) continue;
            changes.add(PendingMealPlanChange(
              type: op.type,
              planId: payload['planId'] as String,
              groupId: payload['groupId'] as String?,
            ));
        }
      } catch (_) {
        // Same as above: skip what cannot be decoded.
      }
    }
    return changes;
  }

  /// [plans] for [groupId]'s [from]..[to] window with [changes] applied in
  /// order. A change that moves a meal to another day takes it out of (or
  /// into) the window.
  static List<MealPlan> applyPending(
    List<MealPlan> plans,
    List<PendingMealPlanChange> changes, {
    required String groupId,
    required String from,
    required String to,
  }) {
    if (changes.isEmpty) return plans;
    final out = [...plans];
    for (final change in changes) {
      if (change.groupId != null && change.groupId != groupId) continue;
      out.removeWhere((p) => p.id == change.planId);
      final twin = out.indexWhere(
          (p) => change.isTwin(p.id, p.groupId, p.date, p.slot, p.entry));
      if (twin >= 0) out.removeAt(twin);
      final plan = change.plan;
      if (change.isDelete || plan == null) continue;
      if (plan.groupId != groupId || !_inRange(day(plan.date), from, to)) {
        continue;
      }
      out.add(plan);
    }
    return out;
  }

  /// Calendar counterpart of [applyPending]: meal-plan events for changes
  /// still queued on this device.
  static List<CalendarEvent> applyPendingToCalendar(
    List<CalendarEvent> events,
    List<PendingMealPlanChange> changes, {
    required String groupId,
    required DateTime from,
    required DateTime to,
  }) {
    if (changes.isEmpty) return events;
    final fromDay = day(from);
    final toDay = day(to);
    final out = [...events];
    for (final change in changes) {
      if (change.groupId != null && change.groupId != groupId) continue;
      String? previousTitle;
      out.removeWhere((e) {
        final matches = e.type == CalendarEventType.mealPlan &&
            (e.mealPlan?.mealPlanId == change.planId || e.id == change.planId);
        if (matches) previousTitle = e.title;
        return matches;
      });
      final twin = out.indexWhere((e) {
        final meal = e.mealPlan;
        return e.type == CalendarEventType.mealPlan &&
            meal != null &&
            change.isTwin(
                meal.mealPlanId, e.groupId, e.date, meal.slot, meal.entry);
      });
      if (twin >= 0) out.removeAt(twin);
      final plan = change.plan;
      if (change.isDelete || plan == null) continue;
      if (plan.groupId != groupId ||
          !_inRange(day(plan.date), fromDay, toDay)) {
        continue;
      }
      out.add(CalendarEvent(
        id: plan.id,
        type: CalendarEventType.mealPlan,
        title: change.title ?? previousTitle ?? '',
        // Local midnight, so the calendar's toLocal() bucketing keeps the day.
        date: DateTime(plan.date.year, plan.date.month, plan.date.day),
        groupId: plan.groupId,
        mealPlan: CalendarMealPlan(
          mealPlanId: plan.id,
          slot: plan.slot,
          entry: plan.entry,
          servings: plan.servings,
          cookUserId: plan.cookUserId,
        ),
      ));
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // Writes
  // ---------------------------------------------------------------------------

  /// Plans a meal. Shows at once in every read; the create replays from the
  /// outbox. [recipeTitle] labels the meal on the calendar and in the sync
  /// sheet until the server has it.
  Future<MealPlan> createOfflineFirst(
    CreateMealPlanRequest req, {
    String? recipeTitle,
  }) async {
    final localId = '$localIdPrefix${_uuid.v4()}';
    final now = DateTime.now();
    // The recipe by the id it has now, in one step with the op: the page it
    // was planned from may still know it by the one from before it synced.
    final entry = await _db.transaction(() async {
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: createType,
        payload: {
          'localId': localId,
          'groupId': req.groupId,
          'request': _recipeAsSynced(req.toJson()),
          if (recipeTitle != null) 'title': recipeTitle,
          'createdAt': now.toIso8601String(),
          'seq': now.microsecondsSinceEpoch,
        },
        idempotencyKey: '$createType:$localId',
        entityType: 'mealPlan',
        entityId: localId,
      );
      return MealEntry.fromJson(_recipeAsSynced(req.entry.toJson()));
    });
    _afterLocalWrite();
    return MealPlan(
      id: localId,
      groupId: req.groupId,
      date: DateTime.parse(req.date),
      slot: req.slot,
      entry: entry,
      servings: req.servings,
      cookUserId: req.cookUserId,
      createdAt: now,
      updatedAt: now,
    );
  }

  /// [json], a meal or a request about one, naming its recipe by the server's
  /// id when that recipe was made here and has synced since.
  Map<String, dynamic> _recipeAsSynced(Map<String, dynamic> json) {
    final synced = _db.syncedIds[json['recipe_id']];
    return synced == null ? json : {...json, 'recipe_id': synced};
  }

  /// A recipe was deleted on this device, known here by any of [recipeIds].
  /// The server takes the dinners of it away with it (a leftovers night
  /// stays, of nothing), so the ones planned here and not sent yet go now:
  /// sent later they would name a recipe nobody has (one made here and never
  /// sent, by an id only this device knows) and end as a failed change.
  /// Runs in the delete's transaction; answers the meals dropped, by the id
  /// they had here. [planChangedHere] follows once it has committed.
  static Future<List<String>> forgetPlansOf(
      AppDatabase db, Set<String> recipeIds) async {
    bool names(Object? id) =>
        id is String &&
        (recipeIds.contains(id) || recipeIds.contains(db.syncedIds[id]));
    Future<void> rewrite(OutboxOp op, Map<String, dynamic> payload) =>
        (db.update(db.outboxOps)..where((t) => t.id.equals(op.id)))
            .write(OutboxOpsCompanion(payloadJson: Value(jsonEncode(payload))));
    final dropped = <String>[];
    for (final op in await db.getOutboxOpsByType(createType)) {
      // One that went out may be on the server, which takes it away itself.
      if (op.sent) continue;
      final payload =
          (jsonDecode(op.payloadJson) as Map).cast<String, dynamic>();
      final request = payload['request'];
      final localId = payload['localId'];
      if (request is! Map || localId is! String) continue;
      if (!names(request['recipe_id'])) continue;
      if (_isRecipeMeal(request)) {
        await db.deleteOutboxOp(op.id);
        await db.deleteOutboxOpsForEntity(localId);
        dropped.add(localId);
      } else {
        await rewrite(op, {
          ...payload,
          'request': {...request}..remove('recipe_id'),
        });
      }
    }
    // A meal changed to it: that change has nothing to say any more.
    for (final op in await db.getOutboxOpsByType(updateType)) {
      if (op.sent) continue;
      final patch = (jsonDecode(op.payloadJson) as Map)['patch'];
      if (patch is Map && names(patch['recipe_id'])) {
        await db.deleteOutboxOp(op.id);
      }
    }
    return dropped;
  }

  /// A dinner to cook, not leftovers or eating out.
  static bool _isRecipeMeal(Map<dynamic, dynamic> request) =>
      request['kind'] == null || request['kind'] == 'recipe';

  /// What is planned changed on this device outside this repository.
  static void planChangedHere() => _localChanges.add(null);

  /// Changes a planned meal. [current] is the plan as the user sees it; the op
  /// carries the patched result so the overlay can show it on any day (a date
  /// change moves it between weeks).
  ///
  /// Works on a meal that has not synced yet too: the op names the local id,
  /// which the create's sync rewrites to the server id before this replays.
  Future<MealPlan> updateOfflineFirst(
    MealPlan current,
    UpdateMealPlanRequest patch, {
    String? recipeTitle,
  }) async {
    final now = DateTime.now();
    MealPlan patched(String planId) => MealPlan(
          id: planId,
          groupId: current.groupId,
          date: patch.date != null ? DateTime.parse(patch.date!) : current.date,
          slot: patch.slot ?? current.slot,
          entry: MealEntry.fromJson(_recipeAsSynced((patch.entry ??
                  switch (patch.recipeId) {
                    final id? => RecipeMeal(id),
                    null => current.entry,
                  })
              .toJson())),
          servings: patch.servings ?? current.servings,
          cookUserId: patch.cookUserId ?? current.cookUserId,
          createdAt: current.createdAt,
          updatedAt: now,
        );
    // Named by the id it has as the op is written: its create may sync
    // meanwhile, and rewrites only the ops already queued.
    final updated = await _db.transaction(() async {
      final updated = patched(_resolved(current.id));
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: updateType,
        payload: {
          'planId': updated.id,
          'groupId': current.groupId,
          'patch': _recipeAsSynced(patch.toJson()),
          'plan': updated.toJson(),
          if (recipeTitle != null) 'title': recipeTitle,
          'seq': now.microsecondsSinceEpoch,
        },
        idempotencyKey: '$updateType:${updated.id}:${_uuid.v4()}',
        entityType: 'mealPlan',
        entityId: updated.id,
      );
      return updated;
    });
    _afterLocalWrite();
    return updated;
  }

  /// Removes a planned meal.
  Future<void> deleteOfflineFirst(MealPlan plan) async {
    final now = DateTime.now();
    await _db.transaction(() async {
      final planId = _resolved(plan.id);
      await _db.enqueueOutbox(
        id: _uuid.v4(),
        type: deleteType,
        payload: {
          'planId': planId,
          'groupId': plan.groupId,
          'seq': now.microsecondsSinceEpoch,
        },
        idempotencyKey: '$deleteType:$planId',
        entityType: 'mealPlan',
        entityId: planId,
      );
    });
    _afterLocalWrite();
  }

  /// Releases the household's batched "meal plan changed" notification once
  /// the planner closes. With edits still queued, releasing now would send the
  /// digest before the edits it summarises, so it waits for the drain instead.
  Future<void> releaseNotifications(String groupId) async {
    if (await hasPendingChanges(groupId)) {
      _flushAfterDrain.add(groupId);
      return;
    }
    await _remote.flushMealPlanNotifications(groupId);
  }

  // ---------------------------------------------------------------------------
  // Shopping list from the plan
  // ---------------------------------------------------------------------------

  /// What adding [groupId]'s [from]..[to] plans to its shopping list would
  /// do, from [now]'s day on, read on this device: the saved week with
  /// queued changes on top (the server's only when the week was never
  /// fetched here), so meals planned this visit count too.
  ///
  /// The list is the household's open shopping list ([openShoppingList]),
  /// or a new one when it has none. Ingredients are scaled by planned over
  /// recipe servings, linked to the household's grocery items ([linkName])
  /// and merged with that list's open lines by [planList], with purchases
  /// of the last days from this device's history and the staples the
  /// household buys after all ([HouseholdStaples]). Nothing is written.
  Future<MealPlanShoppingDraft> planShoppingList({
    required String groupId,
    required String from,
    required String to,
    required DateTime now,
    required ListRepository lists,
    required Future<Recipe?> Function(String recipeId) recipeOf,
    required Future<List<RecipeIngredient>?> Function(String recipeId)
        ingredientsOf,
    Future<String?> Function(String name)? linkName,
    bool Function(MealPlan plan)? isCooked,
  }) async {
    final today = DateTime(now.year, now.month, now.day);
    // Only recipe meals are cooked: leftovers and eating out add nothing.
    final plans = [
      for (final p in await getCached(groupId, from: from, to: to) ??
          await load(groupId, from: from, to: to))
        if (p.cookedRecipeId != null &&
            !DateTime(p.date.year, p.date.month, p.date.day).isBefore(today) &&
            // Tonight's dinner, already on the table.
            !(isCooked?.call(p) ?? false))
          p,
    ];
    if (plans.isEmpty) {
      throw const MealPlanShoppingListException(
          MealPlanShoppingListFailure.noPlans);
    }

    final ids = plans.map((p) => p.cookedRecipeId!).toSet().toList();
    final (recipeList, ingredientList) = await (
      Future.wait([for (final id in ids) _orNull(() => recipeOf(id))]),
      Future.wait([for (final id in ids) _orNull(() => ingredientsOf(id))]),
    ).wait;
    final recipes = Map.fromIterables(ids, recipeList);
    final ingredients = Map.fromIterables(ids, ingredientList);

    final links = <String, Future<String?>>{};
    Future<String?> link(String name) =>
        links[groceryNameKey(name)] ??= linkName?.call(name) ?? _none;
    final meals = <PlannedMeal>[];
    for (final plan in plans) {
      final recipe = recipes[plan.cookedRecipeId];
      final recipeServings = recipe?.servings ?? 0;
      final recipeLines = ingredients[plan.cookedRecipeId];
      meals.add(PlannedMeal(
        id: _resolved(plan.id),
        date: plan.date,
        title: recipe?.title ?? '',
        scale: recipeServings > 0 && plan.servings > 0
            ? plan.servings / recipeServings
            : 1.0,
        ingredients: recipeLines == null
            ? null
            : [
                for (final ing in recipeLines)
                  if (ingredientListName(ing) case final name
                      when name.isNotEmpty)
                    MealIngredient(
                      name: name,
                      quantity: ing.listQuantity,
                      unit: ing.unit,
                      canonicalItemId: await link(name),
                    ),
              ],
      ));
    }

    final list = openShoppingList(await lists.getListsByGroupOnce(groupId));
    final open = [
      if (list != null)
        for (final item in await lists.getItemsToMergeWith(list.id))
          if (!item.checked) item,
    ];
    final plan = planList(
      meals: meals,
      open: [for (final item in open) GroceryLine.of(item)],
      now: now,
      purchases: [
        for (final p in await _db.getGroupPurchasesSince(
            groupId: groupId, since: now.subtract(kProbablyHaveWindow)))
          if (p.canonicalItemId case final id?)
            (canonicalItemId: id, at: p.purchasedAt),
      ],
      buysStaples: await _staples.read(groupId),
    );
    if (plan.isEmpty) {
      throw MealPlanShoppingListException(plan.skippedRecipes.isNotEmpty
          ? MealPlanShoppingListFailure.ingredientsUnavailable
          : MealPlanShoppingListFailure.noIngredients);
    }
    return MealPlanShoppingDraft(
        groupId: groupId, list: list, plan: plan, open: open);
  }

  static final _none = Future<String?>.value();

  /// Writes [draft] through the list outbox, so it shows at once and syncs
  /// later: its lines, plus the "Probably have" lines at [addAnyway] (by
  /// default the ones it starts ticked), into its list, or a new shopping
  /// list named [newListName]. A staple added anyway is learned for the
  /// household, and a learned one left off is unlearned.
  Future<MealPlanShoppingListResult> addShoppingList(
    MealPlanShoppingDraft draft, {
    required ListRepository lists,
    required String newListName,
    Set<int>? addAnyway,
  }) async {
    final added = addAnyway ?? draft.plan.learned;
    final list = draft.list ??
        await lists.createListOfflineFirst(CreateListRequest(
          groupId: draft.groupId,
          name: newListName,
          type: 'shopping',
        ));
    final lines = [
      ...draft.plan.toAdd,
      for (final (i, p) in draft.plan.probablyHave.indexed)
        if (added.contains(i)) p.line,
    ];
    await writeListLines(lists, list.id, lines);
    // A line already on the list that covers a meal is for it too, when it
    // is for nothing yet (plans/072 threads).
    for (final MapEntry(key: i, value: mealId) in draft.plan.covering.entries) {
      final item = draft.open.elementAtOrNull(i);
      if (item == null || item.forMealPlanId != null) continue;
      try {
        await lists.updateItemOfflineFirst(
            list.id, item.id, UpdateListItemRequest(forMealPlanId: mealId));
      } on StateError {
        // Gone from the list meanwhile.
      }
    }
    StapleLine staple(ListLine l) =>
        (name: l.name, canonicalItemId: l.canonicalItemId);
    await _staples.update(
      draft.groupId,
      bought: [
        for (final (i, p) in draft.plan.probablyHave.indexed)
          if (p.reason is PantryStaple && added.contains(i)) staple(p.line),
      ],
      leftOff: [
        for (final (i, p) in draft.plan.probablyHave.indexed)
          if (p.learned && !added.contains(i)) staple(p.line),
      ],
    );
    return MealPlanShoppingListResult(
      listId: list.id,
      listName: list.name,
      added: lines.length,
      alreadyThere: draft.plan.alreadyOnList.length,
    );
  }

  static Future<T?> _orNull<T>(Future<T?> Function() call) async {
    try {
      return await call();
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Sync
  // ---------------------------------------------------------------------------

  /// Called after a write has queued an op. Production passes
  /// [_onLocalWrite], which only opens the sync session; without it (tests,
  /// direct constructions) the op drains right away.
  void _afterLocalWrite() {
    _localChanges.add(null);
    if (!_autoSync) return;
    final onLocalWrite = _onLocalWrite;
    if (onLocalWrite != null) {
      onLocalWrite();
    } else {
      unawaited(drainOutboxOnce());
    }
  }

  Future<void> drainOutboxOnce() async {
    if (_isDraining) return;
    _isDraining = true;
    try {
      // One pass for all three types, in queue order: the drainer re-reads
      // each op before sending it, so an edit or removal queued against a
      // meal's local id sees the server id its create's sync rewrote in.
      await OutboxDrainer(_db).drain(
        types: opTypes,
        handlers: {
          createType: (op, payload) async {
            final localId = payload['localId'] as String?;
            final body = payload['request'];
            if (localId == null || body is! Map) {
              await _db.deleteOutboxOp(op.id);
              return;
            }
            final request = _recipeAsSynced(body.cast<String, dynamic>());
            // A recipe made offline: the server knows it only once its own
            // create lands, which rewrites its id in here. Sent before, the
            // meal is refused (404) and its key keeps that answer.
            final recipeId = request['recipe_id'];
            if (recipeId is String &&
                await waitsForQueuedCreate(_db, op,
                    createType: 'createRecipe', entityId: recipeId)) {
              return;
            }
            await _requireEntriesFor(request);
            final MealPlan created;
            try {
              created = await _remote.createMealPlanRaw(
                request,
                idempotencyKey: op.idempotencyKey,
              );
            } catch (e) {
              if (!_isNotFound(e) || recipeId is! String) rethrow;
              // The recipe was deleted while this waited, and the server
              // takes a recipe's dinners away with it: this one is gone as
              // if it had been sent in time, not a change that failed. A
              // leftovers night stays, of nothing.
              await _db.transaction(() async {
                if (await _db.getOutboxOpById(op.id) == null) return;
                if (_isRecipeMeal(request)) {
                  await _db.deleteOutboxOp(op.id);
                  await _db.deleteOutboxOpsForEntity(localId);
                  return;
                }
                await (_db.update(_db.outboxOps)
                      ..where((t) => t.id.equals(op.id)))
                    .write(OutboxOpsCompanion(
                        payloadJson: Value(jsonEncode({
                  ...payload,
                  'request': {...request}..remove('recipe_id'),
                }))));
              });
              _localChanges.add(null);
              return;
            }
            await _db.transaction(() async {
              _db.noteSyncedId(localId, created.id, also: _syncedIds);
              // Gone while the request was out (a sign-out, or another tab
              // that sent it too): nothing here is left to change.
              if (await _db.getOutboxOpById(op.id) == null) return;
              await _db.rewriteOutboxPayloadIds(
                  oldId: localId, newId: created.id);
              await _db.rewriteOutboxEntityIds(
                  oldId: localId, newId: created.id);
              // Lines bought for this meal now name it (plans/072 threads).
              await ListRepository.adoptLinkTarget(_db,
                  oldId: localId, newId: created.id);
              await _db.deleteOutboxOp(op.id);
              await _patchCaches(created.groupId,
                  put: created, title: payload['title'] as String?);
            });
          },
          updateType: (op, payload) async {
            final planId = payload['planId'] as String?;
            final change = payload['patch'];
            if (planId == null || change is! Map) {
              await _db.deleteOutboxOp(op.id);
              return;
            }
            final patch = _recipeAsSynced(change.cast<String, dynamic>());
            if (await _waitsForCreate(op, planId)) return;
            // Sent before the recipe's create, the server answers 404, read
            // below as the meal being gone.
            final recipeId = patch['recipe_id'];
            if (recipeId is String &&
                await waitsForQueuedCreate(_db, op,
                    createType: 'createRecipe', entityId: recipeId)) {
              return;
            }
            await _requireEntriesFor(patch);
            final MealPlan updated;
            try {
              updated = await _remote.updateMealPlanRaw(
                planId,
                patch,
                idempotencyKey: op.idempotencyKey,
              );
            } catch (e) {
              if (!_isNotFound(e)) rethrow;
              // A housemate removed the meal: nothing is left to change.
              await _finish(op, payload['groupId'], removeId: planId);
              return;
            }
            await _finish(op, updated.groupId,
                put: updated, title: payload['title'] as String?);
          },
          deleteType: (op, payload) async {
            final planId = payload['planId'] as String?;
            if (planId != null && await _waitsForCreate(op, planId)) return;
            if (planId != null) {
              try {
                await _remote.deleteMealPlanRaw(planId,
                    idempotencyKey: op.idempotencyKey);
              } catch (e) {
                // Already gone is the outcome we wanted.
                if (!_isNotFound(e)) rethrow;
              }
            }
            await _finish(op, payload['groupId'], removeId: planId);
          },
        },
        onSecondAnswer: _readAgain,
      );
    } finally {
      _isDraining = false;
    }
    await _readWhatWasSent();
    await _releaseDeferredNotifications();
  }

  /// Reads every saved week again that [op], answered on a second try, is in.
  Future<void> _readAgain(OutboxOp op) async {
    final id = op.entityId;
    if (id == null) return;
    for (final row in await _db.select(_db.mealPlanCaches).get()) {
      final bounds = row.rangeKey.split('_');
      if (bounds.length != 2 || !row.plansJson.contains(resolveId(id))) {
        continue;
      }
      unawaited(_answers
          .readAgain(() => _ask(row.groupId, from: bounds[0], to: bounds[1])));
    }
  }

  /// Takes [op] off the queue and its outcome into the saved windows, in one
  /// step: between the two the meal would show as it was before.
  Future<void> _finish(
    OutboxOp op,
    Object? groupId, {
    MealPlan? put,
    String? removeId,
    String? title,
  }) =>
      _db.transaction(() async {
        if (await _db.getOutboxOpById(op.id) == null) return;
        await _db.deleteOutboxOp(op.id);
        if (groupId is! String || (put == null && removeId == null)) return;
        await _patchCaches(groupId, put: put, removeId: removeId, title: title);
      });

  Future<void> _releaseDeferredNotifications() async {
    if (_flushAfterDrain.isEmpty) return;
    for (final groupId in _flushAfterDrain.toList()) {
      if (await hasPendingChanges(groupId)) continue;
      _flushAfterDrain.remove(groupId);
      await _remote.flushMealPlanNotifications(groupId);
    }
  }

  /// Throws when [body] is a leftovers or eating-out meal (or a note) and
  /// the server said it cannot take one: sent anyway, an older server
  /// refuses it, and sent without its kind it would be a recipe to cook. The
  /// op then stays queued as a failed change (shown on this device) until a
  /// retry finds the server updated. An unknown answer sends it: the server
  /// decides.
  Future<void> _requireEntriesFor(Map<String, dynamic> body) async {
    if (!mealRequestNeedsEntries(body)) return;
    final supported = await _entriesSupported?.call();
    if (supported == false) {
      throw const ApiException(entriesUnsupportedError,
          code: entriesUnsupportedError);
    }
  }

  /// Whether an edit or removal names a meal whose create has not synced:
  /// the server refuses a local id (400). It stays queued until the create
  /// lands and rewrites the id; with no create left (it was discarded), it
  /// can never be sent and is dropped.
  Future<bool> _waitsForCreate(OutboxOp op, String planId) async {
    if (!planId.startsWith(localIdPrefix)) return false;
    if (!await waitsForQueuedCreate(_db, op,
        createType: createType, entityId: planId)) {
      await _db.deleteOutboxOp(op.id);
    }
    return true;
  }

  static bool _isNotFound(Object e) {
    final cause = e is ApiException ? e.cause : (e is DioException ? e : null);
    return cause?.response?.statusCode == 404;
  }

  /// Applies a synced change to the cached meal-plan and calendar windows.
  ///
  /// The overlay stops covering a change the moment its op is deleted, and
  /// the windows were written before it existed; without this, a meal synced
  /// just before the connection dropped again would vanish from the offline
  /// view until the next successful fetch.
  Future<void> _patchCaches(
    String groupId, {
    MealPlan? put,
    String? removeId,
    String? title,
  }) async {
    final drop = put?.id ?? removeId;
    try {
      final rows = await (_db.select(_db.mealPlanCaches)
            ..where((t) => t.groupId.equals(groupId)))
          .get();
      for (final row in rows) {
        final decoded = jsonDecode(row.plansJson);
        if (decoded is! List) continue;
        final kept = decoded
            .where(
                (e) => !(e is Map && (e['id'] == drop || e['id'] == removeId)))
            .toList();
        final bounds = row.rangeKey.split('_');
        if (put != null &&
            bounds.length == 2 &&
            _inRange(day(put.date), bounds[0], bounds[1])) {
          kept.add(put.toJson());
        }
        if (kept.length == decoded.length && put == null) continue;
        await (_db.update(_db.mealPlanCaches)
              ..where((t) =>
                  t.groupId.equals(groupId) & t.rangeKey.equals(row.rangeKey)))
            .write(MealPlanCachesCompanion(plansJson: Value(jsonEncode(kept))));
      }

      final calendarRows = await (_db.select(_db.calendarCaches)
            ..where((t) => t.groupId.equals(groupId)))
          .get();
      for (final row in calendarRows) {
        final decoded = jsonDecode(row.eventsJson);
        if (decoded is! List) continue;
        String? previousTitle;
        final kept = decoded.where((e) {
          if (e is! Map || e['type'] != 'meal_plan') return true;
          final id = (e['meal_plan'] is Map)
              ? e['meal_plan']['meal_plan_id']
              : e['id'];
          final matches = id == drop || id == removeId;
          if (matches) previousTitle = e['title'] as String?;
          return !matches;
        }).toList();
        final bounds = row.rangeKey.split('_');
        if (put != null &&
            bounds.length == 2 &&
            _inRange(day(put.date), bounds[0], bounds[1])) {
          kept.add({
            'id': put.id,
            'type': 'meal_plan',
            'title': title ?? previousTitle ?? '',
            'date': day(put.date),
            'group_id': put.groupId,
            'meal_plan': {
              'meal_plan_id': put.id,
              'slot': put.slot,
              ...put.entry.toJson(),
              'servings': put.servings,
              if (put.cookUserId != null) 'cook_user_id': put.cookUserId,
            },
          });
        }
        if (kept.length == decoded.length && put == null) continue;
        await (_db.update(_db.calendarCaches)
              ..where((t) =>
                  t.groupId.equals(groupId) & t.rangeKey.equals(row.rangeKey)))
            .write(
                CalendarCachesCompanion(eventsJson: Value(jsonEncode(kept))));
      }
    } catch (_) {
      // Best effort: the next successful fetch rewrites these windows anyway.
    }
  }
}
