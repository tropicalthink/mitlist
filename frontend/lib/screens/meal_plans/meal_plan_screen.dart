import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../models/calendar_models.dart';
import '../../models/group_models.dart';
import '../../models/meal_plan_models.dart';
import '../../models/recipe_models.dart';
import '../../moments/line_ink.dart';
import '../../moments/moment.dart';
import '../../moments/moment_director.dart';
import '../../moments/pieces/closing_line.dart';
import '../../moments/pieces/ink_check.dart';
import '../../providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import '../../providers/calendar_provider.dart';
import '../../providers/group_provider.dart';
import '../../providers/grocery_provider.dart'
    show canonicalLinkServiceProvider;
import '../../providers/list_provider.dart'
    show grocerySeedProvider, listRepositoryProvider, sseServiceProvider;
import '../../providers/meal_plan_provider.dart';
import '../../providers/oauth_provider.dart' show serverFeaturesProvider;
import '../../providers/presence_provider.dart' show boardMembersProvider;
import '../../providers/thread_provider.dart';
import '../../theme/animations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'meal_thread_marks.dart';
import '../../providers/recipe_provider.dart';
import '../../repositories/list_repository.dart';
import '../../repositories/meal_plan_repository.dart';
import '../../router.dart' show currentGroupIdProvider;
import '../../services/response_cache_interceptor.dart';
import '../../services/sse_service.dart';
import '../../sheets/list_plan_review_sheet.dart';
import '../../theme/spacing.dart';
import '../../theme/theme.dart';
import '../../l10n/app_localizations.dart';
import '../../utils/active_group_context.dart';
import '../../utils/calendar_days.dart';
import '../../utils/coalesced_refresh.dart';
import '../../utils/friendly_error.dart';
import '../../utils/thread_ledger.dart';
import '../../utils/household_cooks.dart';
import '../../utils/latest_request_guard.dart';
import '../../utils/meal_entry_label.dart';
import '../../utils/meal_home_line.dart';
import '../../utils/meal_servings.dart';
import '../../utils/meal_suggestions.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/app_button.dart';
import '../../widgets/chip.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_input.dart';
import '../../widgets/app_tap.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/list_entrance.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/skeleton.dart';
import '../../exceptions.dart';
import '../../utils/connection_trouble.dart';
import '../../moments/re_ink_host.dart';
import '../../utils/on_screen.dart';
import '../../utils/ripples.dart';
import '../../widgets/spinner.dart';
import '../../widgets/app_refresh.dart';
import '../../widgets/recipe_row.dart';
import '../../utils/recipe_minutes.dart';

class MealPlanScreen extends ConsumerStatefulWidget {
  final String groupId;

  /// A day to open on: the plan shows the seven days from today that hold
  /// it, so paging back and forth keeps the same weeks.
  final DateTime? initialDate;

  /// Opens the recipes for [initialDate] once the week has loaded.
  final bool addOnOpen;

  const MealPlanScreen({
    super.key,
    this.groupId = '',
    this.initialDate,
    this.addOnOpen = false,
  });

  @override
  ConsumerState<MealPlanScreen> createState() => _MealPlanScreenState();
}

class _MealPlanScreenState extends ConsumerState<MealPlanScreen> with OnScreen {
  late DateTime _weekStart;
  bool _isLoading = true;
  String? _error;
  final List<MealPlan> _plans = [];
  final Map<String, Recipe> _recipeCache = {};
  // Recipes being looked up, so the saved week and the fresh one share one
  // request per recipe.
  final Set<String> _recipesLoading = {};
  final Set<String> _activeOperations = {};
  final LatestRequestGuard _loadGuard = LatestRequestGuard();
  String? _resolvedGroupId;
  // Set once an edit is made so leaving the screen can release the
  // household's batched notification. The repository is remembered because
  // providers must not be read once the widget is disposed; it holds the
  // release back until queued edits have synced.
  MealPlanRepository? _editedWith;

  /// The shown week's shared calendars and the household, for who is home;
  /// refreshed every build, empty while unknown.
  List<CalendarEvent> _calendar = const [];
  List<GroupMemberProfile> _members = const [];

  MealHome? _homeFor(DateTime day, String slot) =>
      mealHome(day, slot, _calendar, [
        for (final m in _members)
          if (m.isActive) m.userId,
      ]);

  /// The household's meals over the last twelve weeks, for suggestions.
  Future<List<MealPlan>>? _history;

  /// Meals marked or unmarked cooked this visit (null: taken back), shown
  /// until the household's cooks are read again.
  final Map<String, RecipeCook?> _cookedNow = {};

  /// Meals marked cooked on this screen in this visit: only their mark
  /// draws in; a cook that arrives with a reload is simply there.
  final Set<String> _cookedHere = {};

  /// The week's Closed line (plan 072): every dinner to the week's end
  /// planned, seen happening in this visit. [undo] is Fill empty dinners'
  /// own Undo, carried on the line instead of a toast.
  ({String words, String? maker, bool play, VoidCallback? undo})? _weekClosing;

  /// Days Fill empty dinners just planned, and which fill it was, so those
  /// days enter once.
  Set<String> _filledDays = const {};
  int _fills = 0;

  /// A housemate's meal plan change arrives as an SSE event carrying only
  /// ids; a burst of them refetches the shown week once.
  StreamSubscription<SseEvent>? _liveSub;
  String? _liveGroupId;
  late final CoalescedRefresh<String> _live =
      CoalescedRefresh((_) => _load(quiet: true));

  @override
  void initState() {
    super.initState();
    // The seven days from today: tonight's meal is the first thing on screen.
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final start = widget.initialDate;
    final weeks = start == null
        ? 0
        : (DateTime.utc(start.year, start.month, start.day)
                    .difference(DateTime.utc(now.year, now.month, now.day))
                    .inDays /
                7)
            .floor();
    _weekStart = addDays(today, 7 * weeks);
    _resolveAndLoad();
  }

  @override
  void didUpdateWidget(covariant MealPlanScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.groupId == widget.groupId) return;
    _loadGuard.invalidate();
    _resolvedGroupId = null;
    _history = null;
    _plans.clear();
    _recipeCache.clear();
    _error = null;
    _isLoading = true;
    _resolveAndLoad();
  }

  @override
  void dispose() {
    final editedWith = _editedWith;
    final groupId = _resolvedGroupId;
    if (editedWith != null && groupId != null) {
      // Leaving the planner ends the editing session: release the
      // notification digest now. Best-effort; the server's idle window
      // still delivers if this never arrives.
      unawaited(editedWith.releaseNotifications(groupId).catchError((_) {}));
    }
    unawaited(_liveSub?.cancel());
    _live.cancel();
    _loadGuard.dispose();
    super.dispose();
  }

  void _listenLive(String groupId) {
    if (_liveGroupId == groupId) return;
    _liveGroupId = groupId;
    unawaited(_liveSub?.cancel());
    _live.cancel();
    final sse = ref.read(sseServiceProvider);
    unawaited(sse.connect(groupId));
    _liveSub = sse.events.listen((event) {
      if (event.groupId != groupId ||
          (!event.type.startsWith('meal_plan:') && !event.isResync)) {
        return;
      }
      _live.schedule(groupId);
    });
  }

  /// What came in while something else was open is noticed now.
  @override
  void cameOnScreen() => setState(() {});

  Future<void> _resolveAndLoad() async {
    if (widget.groupId.isNotEmpty) {
      _resolvedGroupId = widget.groupId;
      _listenLive(widget.groupId);
      await _load();
      _afterFirstLoad();
      return;
    }
    try {
      final groups = await ref.read(cachedGroupsProvider.future);
      final groupId = resolveActiveGroupId(
        groups,
        ref.read(currentGroupIdProvider),
      );
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      if (groupId == null || groupId.isEmpty) {
        setState(() {
          _error = l10n.shareTargetValidationHousehold;
          _isLoading = false;
        });
        return;
      }
      _resolvedGroupId = groupId;
      _listenLive(groupId);
      await _load();
      _afterFirstLoad();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyErrorMessage(e, AppLocalizations.of(context)!);
        _isLoading = false;
      });
    }
  }

  /// Fetches the shown week. [quiet] is a refresh nobody asked for (a
  /// housemate's change): its failure leaves the week as shown, unannounced.
  Future<void> _load({bool quiet = false}) async {
    if (!mounted) return;
    final request = _loadGuard.begin();
    final hadContent = _plans.isNotEmpty;
    final groupId = _resolvedGroupId;
    final weekStart = _weekStart;
    if (groupId == null || groupId.isEmpty) return;
    if (!quiet) {
      setState(() {
        _isLoading = !hadContent;
        _error = null;
      });
    }
    try {
      // The repository falls back to the cached week when the network is
      // gone; reading the service directly here is what turned an offline
      // launch into a full-page error.
      final repo = await ref.read(mealPlanRepositoryProvider.future);
      final from = _formatDate(weekStart);
      final to = _formatDate(addDays(weekStart, 6));
      if (!hadContent) {
        unawaited(_paintSaved(repo, groupId, from, to, request));
      }
      final plans = await repo.load(groupId, from: from, to: to);
      if (!mounted || !_loadGuard.isCurrent(request)) return;
      setState(() {
        _plans.clear();
        _plans.addAll(plans);
        _isLoading = false;
        _error = null;
      });
      await _preloadRecipes(plans, request);
    } catch (e) {
      if (!mounted || !_loadGuard.isCurrent(request)) return;
      if (quiet) {
        // It may have overtaken a load of a newly chosen week.
        if (_isLoading) setState(() => _isLoading = false);
        return;
      }
      final message = friendlyErrorMessage(e, AppLocalizations.of(context)!);
      // A week never opened online has no cache. Offline, still show its
      // empty days, with the connection note, so meals can be planned for it
      // now and synced later, rather than a dead-end error page.
      final offline = isConnectionTrouble(e);
      if (hadContent || offline) {
        setState(() {
          if (offline && !hadContent) _plans.clear();
          _isLoading = false;
        });
        // Offline is a state the week still works in, not a failure.
        offline
            ? AppToast.info(context, message)
            : AppToast.error(context, message);
      } else {
        setState(() {
          _error = message;
          _isLoading = false;
        });
      }
    }
  }

  /// Paints the week as saved on this device while the network answers,
  /// unless the network got there first.
  Future<void> _paintSaved(
    MealPlanRepository repo,
    String groupId,
    String from,
    String to,
    int request,
  ) async {
    final saved = await repo.getCached(groupId, from: from, to: to);
    if (saved == null || !_isLoading) return;
    if (!mounted || !_loadGuard.isCurrent(request)) return;
    setState(() {
      _plans
        ..clear()
        ..addAll(saved);
      _isLoading = false;
    });
    await _preloadRecipes(saved, request);
  }

  /// Titles for the planned meals: every saved recipe in one database read
  /// (it also holds recipes created offline, which the server cannot), then
  /// the rest from the server at once. One recipe that cannot be loaded
  /// leaves only its own slot on the generic label.
  Future<void> _preloadRecipes(List<MealPlan> plans, int request) async {
    final recipeIds = plans
        .map((p) => p.entry.recipeId)
        .whereType<String>()
        .where((id) =>
            !_recipeCache.containsKey(id) && !_recipesLoading.contains(id))
        .toSet();
    if (recipeIds.isEmpty) return;
    _recipesLoading.addAll(recipeIds);
    try {
      await _loadRecipes(recipeIds, request);
    } finally {
      _recipesLoading.removeAll(recipeIds);
    }
  }

  Future<void> _loadRecipes(Set<String> recipeIds, int request) async {
    final repo = await ref.read(recipeRepositoryProvider.future);
    final loaded = await repo.loadRecipesLocal(recipeIds);
    final missing = recipeIds.where((id) => !loaded.containsKey(id));
    final fetched = await Future.wait(missing.map((id) async {
      try {
        return MapEntry(id, await repo.loadRecipe(id));
      } catch (_) {
        return null; // best effort
      }
    }));
    loaded.addEntries(fetched.whereType<MapEntry<String, Recipe>>());
    // Warm the ingredients too, so "Generate shopping list" can work from
    // this device later even without a connection.
    for (final id in loaded.keys) {
      unawaited(repo.loadIngredients(id).then((_) {}, onError: (_) {}));
    }
    if (loaded.isNotEmpty && mounted && _loadGuard.isCurrent(request)) {
      setState(() => _recipeCache.addAll(loaded));
    }
  }

  bool _beginOperation(String key) {
    if (_activeOperations.contains(key)) return false;
    setState(() => _activeOperations.add(key));
    return true;
  }

  void _finishOperation(String key) {
    if (!mounted) return;
    setState(() => _activeOperations.remove(key));
  }

  String _formatDate(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  void _prevWeek() {
    setState(() {
      _weekStart = addDays(_weekStart, -7);
      _weekClosing = null;
    });
    _load();
  }

  void _nextWeek() {
    setState(() {
      _weekStart = addDays(_weekStart, 7);
      _weekClosing = null;
    });
    _load();
  }

  /// Starts reading the history once the week is on screen, and opens the
  /// recipes when the screen was asked to add a meal.
  void _afterFirstLoad() {
    final groupId = _resolvedGroupId;
    if (!mounted || groupId == null || groupId.isEmpty) return;
    unawaited(_historyFor(groupId));
    final date = widget.initialDate;
    if (!widget.addOnOpen || date == null || _error != null) return;
    final day = DateTime(date.year, date.month, date.day);
    final free = _DayCard.slots
        .where((s) => !_plansFor(day).any((p) => p.slot == s))
        .toList();
    if (free.isNotEmpty) unawaited(_addMeal(day, free));
  }

  List<MealPlan> _historyPlans = const [];

  /// Twelve weeks back to the end of this week, read once per visit. The
  /// window moves weekly, so offline the copy saved this week still answers.
  Future<List<MealPlan>> _historyFor(String groupId) => _history ??= () async {
        final now = DateTime.now();
        final monday =
            addDays(DateTime(now.year, now.month, now.day), 1 - now.weekday);
        try {
          final repo = await ref.read(mealPlanRepositoryProvider.future);
          final plans = await repo.load(groupId,
              from: _formatDate(addDays(monday, -84)),
              to: _formatDate(addDays(monday, 6)));
          _historyPlans = plans;
          return plans;
        } catch (_) {
          return const <MealPlan>[];
        }
      }();

  /// A meal as the suggestions read it; null for leftovers and eating out,
  /// which cook nothing (the history of what was had is recipe meals).
  static PlannedMeal? _planned(MealPlan p) => switch (p.cookedRecipeId) {
        final id? => (date: p.date, slot: p.slot, recipeId: id),
        null => null,
      };

  List<PlannedMeal> get _weekMeals => [
        for (final p in _plans)
          if (_planned(p) case final meal?) meal,
      ];

  /// The history with the shown week as it is on screen, and what the
  /// household cooked (plans/064).
  Future<MealHistory> _knownMeals() async {
    final groupId = _resolvedGroupId;
    final hasGroup = groupId != null && groupId.isNotEmpty;
    final history = hasGroup ? await _historyFor(groupId) : const <MealPlan>[];
    final cooks = hasGroup ? await _cooksFor(groupId) : HouseholdCooks.empty;
    final from = _formatDate(_weekStart);
    final to = _formatDate(addDays(_weekStart, 6));
    bool shown(MealPlan p) {
      final day = _formatDate(p.date);
      return day.compareTo(from) >= 0 && day.compareTo(to) <= 0;
    }

    final slotOf = {
      for (final p in [...history, ..._plans]) p.id: p.slot,
    };
    return (
      plans: [
        for (final p in history)
          if (!shown(p))
            if (_planned(p) case final meal?) meal,
        ..._weekMeals,
      ],
      cooks: [
        for (final c in cooks.cooks)
          cookedMeal(c, slotOfMeal: (id) => slotOf[id]),
      ],
    );
  }

  /// The household's cooks; empty when they cannot be read.
  Future<HouseholdCooks> _cooksFor(String groupId) async {
    try {
      return await ref.read(householdCooksProvider(groupId).future);
    } catch (_) {
      return HouseholdCooks.empty;
    }
  }

  /// The days from today to the end of the shown week with no dinner.
  List<DateTime> get _emptyDinnerDays {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return [
      for (var i = 0; i < 7; i++)
        if (!addDays(_weekStart, i).isBefore(today) &&
            !_plansFor(addDays(_weekStart, i)).any((p) => p.slot == 'dinner'))
          addDays(_weekStart, i),
    ];
  }

  /// One tap for the week: every empty dinner from today gets the best
  /// suggestion not yet in the week, queued like a meal added by hand. A
  /// planned meal is never replaced; the toast's Undo removes exactly these.
  Future<void> _fillDinners() async {
    const operation = 'fill';
    if (!_beginOperation(operation)) return;
    final l10n = AppLocalizations.of(context)!;
    final added = <MealPlan>[];
    final picked = <Recipe>[];
    try {
      final recipeRepo = await ref.read(recipeRepositoryProvider.future);
      final recipes = await recipeRepo.getRecipesOnce();
      final known = await _knownMeals();
      if (!mounted) return;
      if (recipes.isEmpty) {
        AppToast.info(context, l10n.mealPlanAddRecipesDesc);
        return;
      }
      final week = _weekMeals;
      final picks = <(DateTime, Recipe)>[];
      for (final day in _emptyDinnerDays) {
        final best = rankMealSuggestions(
          recipes: recipes,
          history: known.plans,
          cooks: known.cooks,
          week: week,
          date: day,
          slot: 'dinner',
        ).where((s) => !s.recent).firstOrNull;
        if (best == null) break;
        picks.add((day, best.recipe));
        week.add((date: day, slot: 'dinner', recipeId: best.recipe.id));
      }
      if (picks.isEmpty) {
        AppToast.info(context, l10n.mealPlanNothingToFill);
        return;
      }
      final repo = await ref.read(mealPlanRepositoryProvider.future);
      final servings = _usualServings;
      for (final (day, recipe) in picks) {
        added.add(
          await repo.createOfflineFirst(
            CreateMealPlanRequest(
              groupId: _resolvedGroupId!,
              date: _formatDate(day),
              slot: 'dinner',
              entry: RecipeMeal(recipe.id),
              servings:
                  newMealServings(_homeFor(day, 'dinner'), usual: servings) ??
                      recipe.servings,
            ),
            recipeTitle: recipe.title,
          ),
        );
        picked.add(recipe);
      }
      _editedWith = repo;
      if (!mounted) return;
      final emptyBefore = _emptyDinnerDays.length;
      _showFilled(added, picked);
      // One answer: the week's line with its Undo when the fill planned the
      // whole week and may say so, else the Undo toast.
      if (_noticeDinnersPlanned(emptyBefore,
          undo: () => _unfill(repo, added))) {
        return;
      }
      AppToast.undo(
        context,
        message: l10n.mealPlanFilledDinners(added.length),
        onUndo: () => _unfill(repo, added),
      );
    } catch (_) {
      if (!mounted) return;
      // What was queued before the failure is planned: show it.
      if (added.isNotEmpty) _showFilled(added, picked);
      AppToast.error(context, l10n.mealPlanCouldNotAdd);
    } finally {
      _finishOperation(operation);
    }
  }

  /// The week's Closed line (plan 072): the person just planned the last
  /// free dinner from today to the week's end ([emptyBefore] were free
  /// before). Plays once a week per household; answers whether it spoke.
  bool _noticeDinnersPlanned(int emptyBefore, {VoidCallback? undo}) {
    final groupId = _resolvedGroupId;
    if (!mounted || groupId == null || emptyBefore == 0) return false;
    if (_emptyDinnerDays.isNotEmpty) return false;
    final play = MomentDirector.of(context).play(
      DinnersPlanned(groupId, _formatDate(_weekStart)),
      reduceMotion: !MitlistAnimations.enabled(context),
    );
    // Words are the moment here: without them the full week says enough.
    if (!play.words) return false;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final day = DateFormat.EEEE(locale).format(addDays(_weekStart, 6));
    setState(() {
      _weekClosing = (
        words: AppLocalizations.of(context)!.momentDinnersPlanned(day),
        maker: ref.read(currentUserIdProvider).valueOrNull,
        play: play.motion,
        undo: undo,
      );
    });
    return true;
  }

  void _showFilled(List<MealPlan> added, List<Recipe> recipes) {
    setState(() {
      for (final r in recipes) {
        _recipeCache[r.id] = r;
      }
      _plans.addAll(added);
      _filledDays = {for (final p in added) _formatDate(p.date)};
      _fills++;
    });
  }

  Future<void> _unfill(MealPlanRepository repo, List<MealPlan> added) async {
    // A meal whose create has synced is known by its server id now.
    final ids = {
      for (final p in added) ...[p.id, MealPlanRepository.resolveId(p.id)],
    };
    try {
      for (final p in _plans.where((p) => ids.contains(p.id)).toList()) {
        await repo.deleteOfflineFirst(p);
        if (!mounted) return;
        setState(() => _plans.removeWhere((x) => x.id == p.id));
      }
      if (mounted) {
        setState(() {
          _filledDays = const {};
          _weekClosing = null;
        });
      }
    } catch (_) {
      if (mounted) {
        AppToast.error(
            context, AppLocalizations.of(context)!.mealPlanCouldNotRemove);
      }
    }
  }

  /// The servings this household plans for most often, so a new meal does
  /// not ask: in the shown week, else in its history; null until something
  /// is planned.
  int? get _usualServings {
    final plans = _plans.isNotEmpty ? _plans : _historyPlans;
    if (plans.isEmpty) return null;
    final counts = <int, int>{};
    for (final p in plans) {
      counts[p.servings] = (counts[p.servings] ?? 0) + 1;
    }
    return counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }

  /// Two taps: the day's Add meal opens the recipes with the meal already
  /// chosen, and picking a recipe (or Leftovers, or Eating out) plans it for
  /// the people home that meal, else at the household's usual servings
  /// (plans/052 journey 4). Servings and a note change afterwards from the
  /// meal's menu.
  Future<void> _addMeal(DateTime date, List<String> freeSlots) async {
    final operation = 'add:${_formatDate(date)}';
    if (!_beginOperation(operation)) return;
    final l10n = AppLocalizations.of(context)!;
    try {
      final picked = await _RecipePickerSheet.show(context,
          date: date, slots: freeSlots, known: _knownMeals(), week: _weekMeals);
      if (picked == null || !mounted) return;
      final recipe = picked.recipe;
      final slot = picked.slot ?? _defaultSlot(freeSlots);
      final servings =
          newMealServings(_homeFor(date, slot), usual: _usualServings) ??
              recipe?.servings ??
              1;

      // Queued and shown at once; the outbox sends it when it can.
      final repo = await ref.read(mealPlanRepositoryProvider.future);
      final plan = await repo.createOfflineFirst(
        CreateMealPlanRequest(
          groupId: _resolvedGroupId!,
          date: _formatDate(date),
          slot: slot,
          entry: picked.entry,
          servings: servings,
        ),
        // What the calendar and the sync sheet call it until it syncs.
        recipeTitle: mealTitle(picked.entry, recipe?.title, l10n),
      );
      _editedWith = repo;
      if (!mounted) return;
      final emptyBefore = _emptyDinnerDays.length;
      setState(() {
        if (recipe != null) _recipeCache[recipe.id] = recipe;
        _plans.add(plan);
      });
      _noticeDinnersPlanned(emptyBefore);
    } catch (e) {
      if (mounted) {
        AppToast.error(
            context, AppLocalizations.of(context)!.mealPlanCouldNotAdd);
      }
    } finally {
      _finishOperation(operation);
    }
  }

  static String _defaultSlot(List<String> free) =>
      free.contains('dinner') ? 'dinner' : free.last;

  /// Removing a meal is quick, so the toast can put it back: the same recipe,
  /// day, meal and servings, queued like any new plan.
  Future<void> _removePlan(String planId) async {
    final operation = 'plan:$planId';
    if (!_beginOperation(operation)) return;
    try {
      final plan = _plans.firstWhere(
        (p) => p.id == planId,
        orElse: () => throw const NotFoundException('Meal plan not found'),
      );
      final repo = await ref.read(mealPlanRepositoryProvider.future);
      await repo.deleteOfflineFirst(plan);
      _editedWith = repo;
      if (!mounted) return;
      setState(() => _plans.removeWhere((p) => p.id == planId));
      final l10n = AppLocalizations.of(context)!;
      final recipe = _recipeCache[plan.entry.recipeId];
      AppToast.undo(
        context,
        message: l10n.mealPlanRemovedSnackbar(
            mealTitle(plan.entry, recipe?.title, l10n) ??
                l10n.mealPlanRecipeFallback),
        onUndo: () => _restorePlan(repo, plan, recipe),
      );
    } catch (e) {
      if (mounted) {
        AppToast.error(
            context, AppLocalizations.of(context)!.mealPlanCouldNotRemove);
      }
    } finally {
      _finishOperation(operation);
    }
  }

  Future<void> _restorePlan(
    MealPlanRepository repo,
    MealPlan removed,
    Recipe? recipe,
  ) async {
    try {
      final plan = await repo.createOfflineFirst(
        CreateMealPlanRequest(
          groupId: removed.groupId,
          date: _formatDate(removed.date),
          slot: removed.slot,
          entry: removed.entry,
          servings: removed.servings,
        ),
        recipeTitle: mealTitle(
            removed.entry, recipe?.title, AppLocalizations.of(context)!),
      );
      if (!mounted) return;
      setState(() => _plans.add(plan));
    } catch (_) {
      if (mounted) {
        AppToast.error(
            context, AppLocalizations.of(context)!.mealPlanCouldNotAdd);
      }
    }
  }

  Future<void> _editPlan(String planId) async {
    final operation = 'plan:$planId';
    if (!_beginOperation(operation)) return;
    final l10n = AppLocalizations.of(context)!;
    try {
      final plan = _plans.firstWhere(
        (p) => p.id == planId,
        orElse: () => throw const NotFoundException('Meal plan not found'),
      );
      final picked = await _RecipePickerSheet.show(context,
          date: plan.date,
          selected: plan.entry,
          slot: plan.slot,
          known: _knownMeals(),
          week: _weekMeals);
      if (picked == null || !mounted) return;
      final recipe = picked.recipe;

      final repo = await ref.read(mealPlanRepositoryProvider.future);
      final updated = await repo.updateOfflineFirst(
        plan,
        UpdateMealPlanRequest.entry(
            plan.entry,
            // A meal that is still not a recipe keeps its note.
            picked.entry is RecipeMeal || plan.entry is RecipeMeal
                ? picked.entry
                : picked.entry.withNote(plan.entry.note),
            servings: plan.servings),
        recipeTitle: mealTitle(picked.entry,
            recipe?.title ?? _recipeCache[picked.entry.recipeId]?.title, l10n),
      );
      _editedWith = repo;
      if (!mounted) return;
      setState(() {
        if (recipe != null) _recipeCache[recipe.id] = recipe;
        final i = _plans.indexWhere((p) => p.id == planId);
        if (i >= 0) _plans[i] = updated;
      });
    } catch (e) {
      if (mounted) {
        AppToast.error(
            context, AppLocalizations.of(context)!.mealPlanCouldNotUpdate);
      }
    } finally {
      _finishOperation(operation);
    }
  }

  /// Marks a past planned meal cooked, or takes that back (plans/064): one
  /// tap, shown at once, synced like any edit. Only a cooked meal counts in
  /// the household's history.
  Future<void> _toggleCooked(MealPlan plan, RecipeCook? cooked) async {
    final groupId = _resolvedGroupId;
    // Leftovers and eating out cook nothing.
    final recipeId = plan.cookedRecipeId;
    if (groupId == null || groupId.isEmpty || recipeId == null) return;
    final director = MomentDirector.of(context);
    if (cooked != null) {
      // Taken back: the pen runs backwards; the press is the answer.
      director.touch();
    } else {
      // The mark is stamped in the person's ink; its haptic plays as the
      // pen lifts.
      director.play(MealCooked(plan.id),
          reduceMotion: !MitlistAnimations.enabled(context));
    }
    _cookedHere.add(plan.id);
    final repo = await ref.read(recipeRepositoryProvider.future);
    if (cooked != null) {
      setState(() => _cookedNow[plan.id] = null);
      await repo.undoCookOfflineFirst(cooked);
    } else {
      final cook = await repo.recordCookOfflineFirst(
        groupId: groupId,
        recipeId: recipeId,
        cookedAt: _cookedAt(plan),
        servings: plan.servings,
        mealPlanId: plan.id,
      );
      if (mounted) setState(() => _cookedNow[plan.id] = cook);
    }
    if (mounted) ref.invalidate(householdCooksProvider(groupId));
  }

  /// When a planned meal was eaten: its day at the meal's usual hour, never
  /// later than now.
  static DateTime _cookedAt(MealPlan plan) {
    final hour = switch (plan.slot) {
      'breakfast' => 8,
      'lunch' => 12,
      _ => 19,
    };
    final at = DateTime(plan.date.year, plan.date.month, plan.date.day, hour);
    final now = DateTime.now();
    return at.isAfter(now) ? now : at;
  }

  /// Asks for the servings, or sets [to] straight away (the day's "Make it
  /// 3" for the people home).
  Future<void> _changeServings(String planId, [int? to]) async {
    final operation = 'plan:$planId';
    if (!_beginOperation(operation)) return;
    try {
      final plan = _plans.firstWhere(
        (p) => p.id == planId,
        orElse: () => throw const NotFoundException('Meal plan not found'),
      );
      if (to != null) MomentDirector.of(context).touch();
      final servings = to ??
          await _ServingsPickerSheet.show(context,
              defaultServings: plan.servings);
      if (servings == null || servings == plan.servings || !mounted) return;
      final repo = await ref.read(mealPlanRepositoryProvider.future);
      final updated = await repo.updateOfflineFirst(
        plan,
        UpdateMealPlanRequest(servings: servings),
        recipeTitle: _recipeCache[plan.entry.recipeId]?.title,
      );
      _editedWith = repo;
      if (!mounted) return;
      setState(() {
        final i = _plans.indexWhere((p) => p.id == planId);
        if (i >= 0) _plans[i] = updated;
      });
    } catch (e) {
      if (mounted) {
        AppToast.error(
            context, AppLocalizations.of(context)!.mealPlanCouldNotUpdate);
      }
    } finally {
      _finishOperation(operation);
    }
  }

  /// A planned meal's note, asked in a small sheet; an emptied note is
  /// removed.
  Future<void> _editNote(String planId) async {
    final operation = 'plan:$planId';
    if (!_beginOperation(operation)) return;
    final l10n = AppLocalizations.of(context)!;
    try {
      final plan = _plans.firstWhere(
        (p) => p.id == planId,
        orElse: () => throw const NotFoundException('Meal plan not found'),
      );
      final note = await _NoteSheet.show(context, note: plan.entry.note);
      if (note == null || !mounted) return;
      final next = plan.entry.withNote(note.isEmpty ? null : note);
      if (next == plan.entry) return;
      final repo = await ref.read(mealPlanRepositoryProvider.future);
      final updated = await repo.updateOfflineFirst(
        plan,
        UpdateMealPlanRequest.entry(plan.entry, next),
        recipeTitle: mealTitle(next, _recipeCache[next.recipeId]?.title, l10n),
      );
      _editedWith = repo;
      if (!mounted) return;
      setState(() {
        final i = _plans.indexWhere((p) => p.id == planId);
        if (i >= 0) _plans[i] = updated;
      });
    } catch (e) {
      if (mounted) {
        AppToast.error(
            context, AppLocalizations.of(context)!.mealPlanCouldNotUpdate);
      }
    } finally {
      _finishOperation(operation);
    }
  }

  /// Whether the week on screen has a recipe meal from today on: what "Shop
  /// for this week" shops for (leftovers and eating out need nothing).
  bool get _hasMealsAhead {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return _plans.any((p) =>
        p.cookedRecipeId != null &&
        !DateTime(p.date.year, p.date.month, p.date.day).isBefore(today));
  }

  /// Works out what the week from today adds to the household's shopping
  /// list, shows it for a quick review, then adds it: one toast says how
  /// many went on and opens the list.
  Future<void> _shopForWeek() async {
    const operation = 'generate';
    if (!_beginOperation(operation)) return;
    try {
      final now = DateTime.now();
      final mealRepo = await ref.read(mealPlanRepositoryProvider.future);
      final listRepo = await ref.read(listRepositoryProvider.future);
      final draft = await _planWeekList(mealRepo, listRepo, now);
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      final listName = draft.list?.name ?? l10n.mealPlanNewListName;
      final plan = draft.plan;
      if (plan.toAdd.isEmpty &&
          plan.probablyHave.isEmpty &&
          plan.skippedRecipes.isEmpty) {
        AppToast.info(context, l10n.listPlanAllThere(listName));
        return;
      }
      final addAnyway = await ListPlanReviewSheet.show(context,
          plan: plan, listName: listName, now: now);
      if (addAnyway == null || !mounted) return;
      final result = await mealRepo.addShoppingList(draft,
          lists: listRepo,
          newListName: l10n.mealPlanNewListName,
          addAnyway: addAnyway);
      if (!mounted) return;
      final router = GoRouter.of(context);
      AppToast.success(
        context,
        result.alreadyThere > 0
            ? l10n.listPlanAddedAlready(
                result.added, result.listName, result.alreadyThere)
            : l10n.listPlanAdded(result.added, result.listName),
        actionLabel: l10n.commonOpen,
        onAction: () => router
            .pushNamed('listDetail', pathParameters: {'listId': result.listId}),
      );
    } on MealPlanShoppingListException catch (e) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      // Nothing to buy is advice, not a failure; a missing connection is.
      switch (e.reason) {
        case MealPlanShoppingListFailure.noPlans:
          AppToast.info(context, l10n.mealPlanAddRecipesDesc);
        case MealPlanShoppingListFailure.noIngredients:
          AppToast.info(context, l10n.recipeAddToListNoIngredients);
        case MealPlanShoppingListFailure.ingredientsUnavailable:
          AppToast.error(context, l10n.commonCheckConnection);
      }
    } catch (e) {
      if (mounted) {
        AppToast.error(
            context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
      }
    } finally {
      _finishOperation(operation);
    }
  }

  /// Plans the week on screen on this device, from the recipes it already
  /// has, so it works offline. Only a recipe or its ingredients this device
  /// has never seen is fetched. Ingredients are linked to the household's
  /// grocery items first, so "Zwiebeln" in one recipe and "Zwiebel" in
  /// another make one line.
  Future<MealPlanShoppingDraft> _planWeekList(
    MealPlanRepository mealRepo,
    ListRepository listRepo,
    DateTime now,
  ) async {
    final groupId = _resolvedGroupId!;
    final cooks = ref.read(householdCooksProvider(groupId)).valueOrNull ??
        HouseholdCooks.empty;
    final recipeRepo = await ref.read(recipeRepositoryProvider.future);
    Future<T> savedFirst<T>(Future<T> Function() load) =>
        ResponseCacheInterceptor.savedOnly(load)
            .catchError((Object _) => load());
    // Linking waits for nothing: with the grocery catalog not open yet, or
    // past a short budget, the rest merge by name only.
    Future<String?> Function(String)? linkName;
    if (ref.read(grocerySeedProvider).hasValue) {
      final link =
          await ref.read(canonicalLinkServiceProvider).batchLinker(groupId);
      final deadline = DateTime.now().add(const Duration(milliseconds: 500));
      linkName = (name) => DateTime.now().isBefore(deadline)
          ? link(name)
          : Future<String?>.value();
    }
    return mealRepo.planShoppingList(
      groupId: groupId,
      from: _formatDate(_weekStart),
      to: _formatDate(addDays(_weekStart, 6)),
      now: now,
      lists: listRepo,
      linkName: linkName,
      isCooked: (plan) =>
          (_cookedNow.containsKey(plan.id)
              ? _cookedNow[plan.id]
              : cooks.forMeal(plan.id)) !=
          null,
      recipeOf: (id) async =>
          _recipeCache[id] ??
          await recipeRepo.loadRecipeLocal(id) ??
          await savedFirst(() => recipeRepo.loadRecipe(id)),
      ingredientsOf: (id) => savedFirst(() => recipeRepo.loadIngredients(id)),
    );
  }

  List<MealPlan> _plansFor(DateTime date) {
    final ds = _formatDate(date);
    return _plans.where((p) => _formatDate(p.date) == ds).toList();
  }

  // ---- Threads (plan 072, thread 1) -----------------------------------------

  /// Meals whose list lines were all ticked, already looked at this visit.
  final Set<String> _allInSeen = {};

  /// Meals whose ink check is drawn now, the first time the plan shows it.
  Set<String> _allInDrawing = const {};

  /// The one meal whose thread speaks this visit, its words, and whether
  /// they show yet (once its check has lifted).
  ({String id, String text})? _allInWords;
  bool _allInWordsShown = false;

  /// Yesterday's cook offered for today's lunch, once.
  ({String recipeId, String text, int servings})? _leftovers;
  bool _leftoversLooked = false;

  /// The shown week's meals in the order a shop's lines go to them (a line
  /// two meals share is for the first): by day, then meal.
  List<String> _weekOrder() {
    final end = addDays(_weekStart, 7);
    final week = [
      for (final p in _plans)
        if (!p.date.isBefore(_weekStart) && p.date.isBefore(end)) p,
    ]..sort((a, b) {
        final byDay = _formatDate(a.date).compareTo(_formatDate(b.date));
        if (byDay != 0) return byDay;
        return _DayCard.slots
            .indexOf(a.slot)
            .compareTo(_DayCard.slots.indexOf(b.slot));
      });
    return [for (final p in week) p.id];
  }

  /// The meals of the shown week whose list lines are all ticked. Redraws
  /// only when that set changes, not on every tick in the household.
  Set<String> _watchAllIn(String groupId) {
    final order = _weekOrder();
    if (order.isEmpty) return const {};
    final key = ref.watch(threadTalliesProvider(groupId).select((value) {
      final tallies = value.valueOrNull;
      if (tallies == null) return '';
      return [
        for (var i = 0; i < order.length; i++)
          if (tallies.mealAllIn(order[i], earlier: order.take(i))) order[i],
      ].join('\n');
    }));
    return key.isEmpty ? const {} : key.split('\n').toSet();
  }

  /// A meal's lines all ticked since the plan last showed it: its check is
  /// drawn, and the first of them says so, once (law 8).
  void _noticeAllIn(Set<String> allIn) {
    final fresh = allIn.difference(_allInSeen);
    if (fresh.isEmpty) return;
    _allInSeen.addAll(fresh);
    WidgetsBinding.instance
        .addPostFrameCallback((_) => unawaited(_tellAllIn(fresh)));
  }

  Future<void> _tellAllIn(Set<String> fresh) async {
    final me = await ref.read(currentUserIdProvider.future);
    if (me == null) return;
    final prefs = await SharedPreferences.getInstance();
    String key(String id) => 'meal_in:${MealPlanRepository.resolveId(id)}';
    final told = ThreadLedger.toldOf(prefs, me, fresh.map(key));
    final untold = [
      for (final id in _weekOrder())
        if (fresh.contains(id) && !told.contains(key(id))) id,
    ];
    if (untold.isEmpty) return;
    await ThreadLedger.markTold(prefs, me, untold.map(key));
    if (!mounted) return;
    final motion = MitlistAnimations.enabled(context);
    final first = untold.first;
    final text = _allInWordsFor(first);
    final play = text == null
        ? null
        : MomentDirector.of(context)
            .play(MealAllIn(first), reduceMotion: !motion);
    setState(() {
      if (motion) _allInDrawing = {..._allInDrawing, ...untold};
      if (text != null && play!.words) {
        _allInWords = (id: first, text: text);
        _allInWordsShown = !motion;
      }
    });
  }

  /// "Everything for Thursday's curry is in.", or null when the recipe's
  /// title is not known here.
  String? _allInWordsFor(String id) {
    MealPlan? plan;
    for (final p in _plans) {
      if (p.id == id) plan = p;
    }
    final recipeId = plan?.cookedRecipeId;
    final title =
        recipeId == null ? null : _recipeCache[recipeId]?.title.trim();
    if (plan == null || title == null || title.isEmpty) return null;
    final l10n = AppLocalizations.of(context)!;
    if (DateUtils.isSameDay(plan.date, DateTime.now())) {
      return l10n.momentMealAllInToday(title);
    }
    final locale = Localizations.localeOf(context).toLanguageTag();
    return l10n.momentMealAllIn(
        DateFormat.EEEE(locale).format(plan.date), title);
  }

  /// The morning after a recipe was cooked for more servings than the
  /// household has people, today's card offers the leftovers for lunch:
  /// once, while lunch is free, and only where the server keeps leftovers.
  void _lookForLeftovers(HouseholdCooks cooks, {required bool keepsLeftovers}) {
    if (_leftoversLooked || _isLoading || cooks.groupId == null) return;
    if (!keepsLeftovers) return;
    final people = [
      for (final m in _members)
        if (m.isActive) m.userId,
    ].length;
    if (people == 0) return;
    final now = clock.now();
    final today = DateUtils.dateOnly(now);
    if (now.hour >= 15 || !DateUtils.isSameDay(_weekStart, today)) return;
    _leftoversLooked = true;
    if (_plansFor(today).any((p) => p.slot == 'lunch')) return;
    final yesterday = addDays(today, -1);
    for (final cook in cooks.cooks) {
      final servings = cook.servings ?? 0;
      if (!DateUtils.isSameDay(cook.cookedAt.toLocal(), yesterday) ||
          servings <= people) {
        continue;
      }
      unawaited(_offerLeftovers(cook, servings - people));
      return;
    }
  }

  Future<void> _offerLeftovers(RecipeCook cook, int left) async {
    final me = await ref.read(currentUserIdProvider.future);
    if (me == null) return;
    final prefs = await SharedPreferences.getInstance();
    final key = 'leftovers:${cook.id}';
    if (ThreadLedger.toldOf(prefs, me, [key]).isNotEmpty) return;
    var recipe = _recipeCache[cook.recipeId];
    if (recipe == null) {
      final repo = await ref.read(recipeRepositoryProvider.future);
      recipe = await repo.getRecipeOnce(cook.recipeId);
    }
    final title = recipe?.title.trim() ?? '';
    if (title.isEmpty || !mounted) return;
    final play = MomentDirector.of(context).play(LeftoversOffered(cook.id),
        reduceMotion: !MitlistAnimations.enabled(context));
    // No room for words this run: it waits for a visit that has some.
    if (!play.words) {
      _leftoversLooked = false;
      return;
    }
    await ThreadLedger.markTold(prefs, me, [key]);
    if (!mounted) return;
    final l10n = AppLocalizations.of(context)!;
    setState(() => _leftovers = (
          recipeId: cook.recipeId,
          text: l10n.momentLeftoversOffer(title),
          servings: left,
        ));
  }

  Future<void> _planLeftovers() async {
    final offer = _leftovers;
    final groupId = _resolvedGroupId;
    if (offer == null || groupId == null) return;
    MomentDirector.of(context).touch();
    setState(() => _leftovers = null);
    final l10n = AppLocalizations.of(context)!;
    try {
      final entry = Leftovers(recipeId: offer.recipeId);
      final repo = await ref.read(mealPlanRepositoryProvider.future);
      final plan = await repo.createOfflineFirst(
        CreateMealPlanRequest(
          groupId: groupId,
          date: _formatDate(DateUtils.dateOnly(DateTime.now())),
          slot: 'lunch',
          entry: entry,
          servings: offer.servings,
        ),
        recipeTitle:
            mealTitle(entry, _recipeCache[offer.recipeId]?.title, l10n),
      );
      _editedWith = repo;
      if (!mounted) return;
      setState(() => _plans.add(plan));
    } catch (_) {
      if (mounted) AppToast.error(context, l10n.mealPlanCouldNotAdd);
    }
  }

  /// "Dec 10 – Dec 16", with the year only when no day of the week is in
  /// this one.
  static String _weekLabel(DateTime start, DateTime end, String locale) {
    final thisYear = DateTime.now().year;
    final format = start.year == thisYear || end.year == thisYear
        ? DateFormat.MMMd(locale)
        : DateFormat.yMMMd(locale);
    return '${format.format(start)} \u2013 ${format.format(end)}';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final weekEnd = addDays(_weekStart, 6);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final groupId = _resolvedGroupId;
    final cooks = groupId == null || groupId.isEmpty
        ? HouseholdCooks.empty
        : ref.watch(householdCooksProvider(groupId)).valueOrNull ??
            HouseholdCooks.empty;
    RecipeCook? cookOf(String planId) => _cookedNow.containsKey(planId)
        ? _cookedNow[planId]
        : cooks.forMeal(planId);
    if (groupId != null && groupId.isNotEmpty) {
      // Saved copies first (the calendar's offline cache), so who is home
      // shows offline too.
      _calendar = ref
              .watch(calendarEventsProvider(
                  (groupId: groupId, from: _weekStart, to: weekEnd)))
              .valueOrNull ??
          const [];
      _members =
          ref.watch(boardMembersProvider(groupId)).valueOrNull ?? const [];
    }
    final firstNames = {
      for (final m in _members) m.userId: memberFirstName(m.displayName, l10n),
    };
    final me = ref.watch(currentUserIdProvider).valueOrNull;
    final roster = [for (final m in _members) m.userId];
    final former = {
      for (final m in _members)
        if (!m.isActive) m.userId,
    };
    LineInk inkOf(String? userId) => LineInk.of(
          makerId: userId == null || userId.isEmpty ? null : userId,
          meId: me,
          roster: roster,
          theme: Theme.of(context),
          former: former,
        );
    // Plan 072, thread 1: meals whose list lines are all ticked, told the
    // first time the plan shows them; yesterday's leftovers, offered once.
    final allIn = groupId == null || groupId.isEmpty || _isLoading
        ? const <String>{}
        : _watchAllIn(groupId);
    if (onScreen) {
      _noticeAllIn(allIn);
      _lookForLeftovers(cooks,
          keepsLeftovers:
              ref.watch(serverFeaturesProvider).valueOrNull?.mealPlanEntries ==
                  true);
    }
    final leftovers = _leftovers;
    final allInWords = _allInWords;

    return Scaffold(
      appBar: MitlistAppBar(
        title: Text(l10n.mealPlanAppBarTitle),
        showStandardActions: false,
      ),
      body: ReInkHost(
        groupId: groupId,
        feature: RippleFeature.kitchen,
        ready: !_isLoading,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: MitlistSpacing.xs, vertical: MitlistSpacing.xs),
              child: Row(
                children: [
                  IconButton(
                    icon: const AppIcon(name: 'chevronLeft'),
                    tooltip: l10n.mealPlanPreviousWeek,
                    onPressed: _prevWeek,
                  ),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        _weekLabel(_weekStart, weekEnd, locale),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleMedium,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const AppIcon(name: 'chevronRight'),
                    tooltip: l10n.mealPlanNextWeek,
                    onPressed: _nextWeek,
                  ),
                ],
              ),
            ),
            // The week's two actions side by side, each on its own line when
            // they do not fit (German): shopping is reachable without
            // scrolling past the week.
            if (!_isLoading &&
                _error == null &&
                (_emptyDinnerDays.isNotEmpty || _hasMealsAhead))
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    MitlistSpacing.md, 0, MitlistSpacing.md, MitlistSpacing.sm),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Wrap(
                    spacing: MitlistSpacing.sm,
                    runSpacing: MitlistSpacing.sm,
                    children: [
                      if (_emptyDinnerDays.isNotEmpty)
                        AppButton(
                          variant: AppButtonVariant.outline,
                          size: AppButtonSize.sm,
                          text: l10n.mealPlanFillDinners,
                          isLoading: _activeOperations.contains('fill'),
                          onPressed: _fillDinners,
                        ),
                      if (_hasMealsAhead)
                        AppButton(
                          variant: AppButtonVariant.outline,
                          size: AppButtonSize.sm,
                          text: l10n.mealPlanShopForWeek,
                          isLoading: _activeOperations.contains('generate'),
                          onPressed: _activeOperations.contains('generate')
                              ? null
                              : _shopForWeek,
                        ),
                    ],
                  ),
                ),
              ),
            // Every dinner to the week's end planned (plan 072, Closed): one
            // ink line under the week in the planner's hand, one line.
            if (_weekClosing case final closing?
                when !_isLoading && _error == null && _emptyDinnerDays.isEmpty)
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
                child: Builder(builder: (context) {
                  final ink = inkOf(closing.maker);
                  final undo = closing.undo;
                  return ClosingLine(
                    key: const ValueKey('meal-plan-week-closing'),
                    hand: ink.hand,
                    ink: ink.ink,
                    text: closing.words,
                    play: closing.play,
                    pictures: false,
                    actionLabel: undo == null ? null : l10n.commonUndo,
                    onAction: undo == null
                        ? null
                        : () {
                            MomentDirector.of(context).touch();
                            setState(() => _weekClosing = null);
                            undo();
                          },
                  );
                }),
              ),
            if (_isLoading)
              const Expanded(
                child: _MealPlanLoadingBody(),
              )
            else if (_error != null)
              Expanded(
                child: Center(
                  child: AppEmptyState(
                    title: l10n.commonSomethingWentWrong,
                    description: _error,
                    action: AppButton(
                      variant: AppButtonVariant.outline,
                      text: l10n.commonRetry,
                      onPressed: _load,
                    ),
                  ),
                ),
              )
            else
              Expanded(
                child: AppRefresh(
                  onRefresh: _load,
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(
                        horizontal: MitlistSpacing.md),
                    itemCount: 7,
                    itemBuilder: (context, index) {
                      final date = addDays(_weekStart, index);
                      final card = _DayCard(
                        date: date,
                        plans: _plansFor(date),
                        recipeCache: _recipeCache,
                        onAdd: (free) => _addMeal(date, free),
                        onRemove: _removePlan,
                        onEdit: _editPlan,
                        onNote: _editNote,
                        onServings: _changeServings,
                        cookOf: cookOf,
                        onCooked: (plan) =>
                            _toggleCooked(plan, cookOf(plan.id)),
                        cookInkOf: (planId) => inkOf(cookOf(planId)?.userId ??
                            // A cook made on this phone carries no maker until
                            // the server's copy comes back: it is the reader's.
                            (_cookedNow.containsKey(planId) ? me : null)),
                        cookedHere: _cookedHere,
                        home: {
                          for (final slot in _DayCard.slots)
                            if (_homeFor(date, slot) case final home?)
                              slot: home,
                        },
                        nameOf: (id) =>
                            firstNames[id] ?? l10n.calendarExternalSomeone,
                        allIn: allIn,
                        allInDrawing: _allInDrawing,
                        allInWords: allInWords,
                        allInWordsShown: _allInWordsShown,
                        onAllInLifted: (id) {
                          if (allInWords?.id == id && !_allInWordsShown) {
                            setState(() => _allInWordsShown = true);
                          }
                        },
                        offer: index != 0 || leftovers == null
                            ? null
                            : LeftoversOfferLine(
                                text: leftovers.text,
                                actionLabel: l10n.momentLeftoversPlan,
                                onPlan: _planLeftovers,
                                onDismiss: () =>
                                    setState(() => _leftovers = null),
                              ),
                      );
                      final day = _formatDate(date);
                      if (!_filledDays.contains(day)) return card;
                      // The days Fill empty dinners planned enter once.
                      return ListEntrance(
                        key: ValueKey('fill-$_fills-$day'),
                        index: index,
                        child: card,
                      );
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MealPlanLoadingBody extends StatelessWidget {
  const _MealPlanLoadingBody();

  /// Shaped like the week it stands in for (a day line, then meal rows), so
  /// nothing jumps when the plan arrives.
  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
      itemCount: 4,
      itemBuilder: (_, i) => Padding(
        padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const AppSkeleton(width: 96, height: 16),
                const SizedBox(width: MitlistSpacing.sm),
                AppSkeleton(width: MitlistSpacing.space12, height: 16),
              ],
            ),
            for (var j = 0; j < (i.isEven ? 2 : 1); j++) ...[
              const SizedBox(height: MitlistSpacing.md),
              const AppSkeleton(width: 180, height: 18),
              const SizedBox(height: MitlistSpacing.xs),
              const AppSkeleton(width: 120, height: 14),
            ],
            const SizedBox(height: MitlistSpacing.sm),
          ],
        ),
      ),
    );
  }
}

/// One day of the plan. A day with nothing planned is a single line; a day
/// with meals shows only those, plus one "Add meal" (plans/051).
class _DayCard extends StatelessWidget {
  final DateTime date;
  final List<MealPlan> plans;
  final Map<String, Recipe> recipeCache;

  /// Called with the meals of the day that are still free.
  final ValueChanged<List<String>> onAdd;
  final ValueChanged<String> onRemove;
  final ValueChanged<String> onEdit;
  final ValueChanged<String> onNote;
  final void Function(String planId, [int? to]) onServings;

  /// The cook of a planned meal, if it was cooked; a meal from today back
  /// can be marked cooked with [onCooked].
  final RecipeCook? Function(String planId) cookOf;
  final ValueChanged<MealPlan> onCooked;

  /// The ink a planned meal's cooked mark is drawn in: whoever cooked it.
  final LineInk Function(String planId) cookInkOf;

  /// Meals marked cooked here this visit: only their marks draw in.
  final Set<String> cookedHere;

  /// Who is home for each meal, where the household's calendars tell.
  final Map<String, MealHome> home;
  final String Function(String userId) nameOf;

  /// Plan 072, thread 1: meals whose list lines are all ticked, the ones
  /// whose check draws now, and the one meal's words told this visit.
  final Set<String> allIn;
  final Set<String> allInDrawing;
  final ({String id, String text})? allInWords;
  final bool allInWordsShown;
  final ValueChanged<String>? onAllInLifted;

  /// One next step offered on the day (yesterday's leftovers, today).
  final Widget? offer;

  const _DayCard({
    required this.date,
    required this.plans,
    required this.recipeCache,
    required this.onAdd,
    required this.onRemove,
    required this.onEdit,
    required this.onNote,
    required this.onServings,
    required this.cookOf,
    required this.onCooked,
    required this.cookInkOf,
    this.cookedHere = const {},
    this.home = const {},
    required this.nameOf,
    this.allIn = const {},
    this.allInDrawing = const {},
    this.allInWords,
    this.allInWordsShown = false,
    this.onAllInLifted,
    this.offer,
  });

  static const slots = ['breakfast', 'lunch', 'dinner'];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final now = DateTime.now();
    final isToday =
        now.year == date.year && now.month == date.month && now.day == date.day;
    // From today back a meal can be marked cooked.
    final past = !date.isAfter(now);
    final free = slots.where((s) => !plans.any((p) => p.slot == s)).toList();
    final dinner = home['dinner'];
    final homeLine = dinner == null || dinner.away.isEmpty
        ? null
        : mealHomeLine(dinner, nameOf, l10n);

    final weekday = DateFormat.EEEE(locale).format(date);
    final dayOfMonth = DateFormat.MMMd(locale).format(date);

    // The day, then its date after it in quieter type; who is home under
    // that. Every day starts the same way, planned or not.
    final dayLine = Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Flexible(
          child: Semantics(
            header: true,
            child: Text(
              weekday,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
                color: isToday ? MitlistTones.of(context).primaryText : null,
              ),
            ),
          ),
        ),
        const SizedBox(width: MitlistSpacing.sm),
        Text(
          dayOfMonth,
          maxLines: 1,
          style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );

    final addKey =
        ValueKey('meal-plan-add-${date.year}-${date.month}-${date.day}');
    final head = Row(
      children: [
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              dayLine,
              if (homeLine != null)
                Text(
                  homeLine,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
            ],
          ),
        ),
        if (plans.isNotEmpty && free.isNotEmpty)
          IconButton(
            key: addKey,
            icon: AppIcon(
                name: 'plus',
                size: MitlistSpacing.space5,
                color: scheme.onSurfaceVariant),
            tooltip: l10n.mealPlanAddMeal,
            onPressed: () => onAdd(free),
          )
        else if (plans.isEmpty)
          SizedBox.square(
            dimension: MitlistSpacing.space12,
            child: Center(
              child: AppIcon(
                  name: 'plus',
                  size: MitlistSpacing.space5,
                  color: scheme.onSurfaceVariant),
            ),
          ),
      ],
    );

    // A day with nothing planned is one line, pressed anywhere to plan it; a
    // day with meals has them under it.
    return Container(
      constraints: const BoxConstraints(minHeight: MitlistSpacing.space12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (plans.isEmpty)
            AppTap(
              key: addKey,
              ink: true,
              label: '${l10n.mealPlanAddMeal}, $weekday, $dayOfMonth',
              hint: homeLine,
              onTap: () => onAdd(free),
              child: head,
            )
          else
            head,
          if (offer case final offer?) offer,
          for (final slot in slots)
            for (final plan in plans.where((p) => p.slot == slot))
              _MealRow(
                // Most meals planned are dinners: only another one, or a
                // dinner beside others, says which it is.
                slot: slot == 'dinner' && plans.length == 1 ? null : slot,
                plan: plan,
                recipe: recipeCache[plan.entry.recipeId],
                onRemove: () => onRemove(plan.id),
                onEdit: () => onEdit(plan.id),
                onNote: () => onNote(plan.id),
                onServings: () => onServings(plan.id),
                // Only on a day someone is away, and only for a meal planned
                // for more than are home: cooking for fewer is the
                // household's own choice.
                homeCount: switch (home[slot]) {
                  final h? when h.away.isNotEmpty => h.count,
                  _ => null,
                },
                onMatchHome: (count) => onServings(plan.id, count),
                cooked: past && plan.cookedRecipeId != null
                    ? cookOf(plan.id) != null
                    : null,
                cookInk: cookInkOf(plan.id),
                cookedHere: cookedHere.contains(plan.id),
                onCooked: () => onCooked(plan),
                allIn: allIn.contains(plan.id),
                allInDrawing: allInDrawing.contains(plan.id),
                allInWords: allInWords?.id == plan.id ? allInWords?.text : null,
                allInWordsShown: allInWordsShown,
                onAllInLifted: () => onAllInLifted?.call(plan.id),
                // The planned servings go along, so cooking and adding to a
                // list start from the amount the household planned for.
                // Leftovers open the recipe they reuse as it is; a meal with
                // no recipe opens its note.
                onOpen: switch (plan.entry) {
                  RecipeMeal(:final recipeId) => () =>
                      context.pushNamed('recipeDetail',
                          pathParameters: {'recipeId': recipeId},
                          queryParameters: {
                            'servings': '${plan.servings}',
                            'meal': plan.id,
                          },
                          extra: recipeCache[recipeId]),
                  MealEntry(recipeId: final recipeId?) => () =>
                      context.pushNamed('recipeDetail',
                          pathParameters: {'recipeId': recipeId},
                          extra: recipeCache[recipeId]),
                  _ => () => onNote(plan.id),
                },
              ),
        ],
      ),
    );
  }
}

/// A quiet action under a day or a meal, its words lined up with the titles
/// above it: no box, a 44 dp target.
class _TextAction extends StatelessWidget {
  final String label;
  final String? tooltip;
  final Color color;
  final VoidCallback onTap;

  const _TextAction({
    required this.label,
    this.tooltip,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return AppTap(
      ink: true,
      tooltip: tooltip,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: MitlistSpacing.space11),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context)
                    .textTheme
                    .labelLarge
                    ?.copyWith(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _slotLabel(String slot, AppLocalizations l10n) {
  switch (slot) {
    case 'breakfast':
      return l10n.mealPlanBreakfast;
    case 'lunch':
      return l10n.mealPlanLunch;
    case 'dinner':
      return l10n.mealPlanDinner;
    default:
      return slot;
  }
}

enum _MealAction { changeRecipe, servings, note, remove }

/// A planned meal: the recipe, then which meal and for how many. Tapping it
/// opens the recipe; changing or removing it is in its menu, so the row
/// carries one control instead of three.
class _MealRow extends StatelessWidget {
  final String? slot;
  final MealPlan plan;
  final Recipe? recipe;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onNote;
  final VoidCallback onServings;
  final VoidCallback onRemove;

  /// The people home for this meal, when known.
  final int? homeCount;
  final ValueChanged<int> onMatchHome;

  /// Whether it was cooked, for a meal from today back; null hides the
  /// "Cooked" toggle (a meal still ahead).
  final bool? cooked;
  final VoidCallback onCooked;

  /// The cook's ink and hand: the mark is theirs.
  final LineInk cookInk;

  /// Marked cooked on this screen now: the mark draws in.
  final bool cookedHere;

  /// Every list line for it is ticked (plan 072, thread 1): an ink check
  /// after its details, drawn now when [allInDrawing], and once the
  /// thread's words under them.
  final bool allIn;
  final bool allInDrawing;
  final String? allInWords;
  final bool allInWordsShown;
  final VoidCallback? onAllInLifted;

  const _MealRow({
    required this.slot,
    required this.plan,
    required this.recipe,
    required this.onOpen,
    required this.onEdit,
    required this.onNote,
    required this.onServings,
    required this.onRemove,
    required this.homeCount,
    required this.onMatchHome,
    required this.cooked,
    required this.onCooked,
    required this.cookInk,
    this.cookedHere = false,
    this.allIn = false,
    this.allInDrawing = false,
    this.allInWords,
    this.allInWordsShown = false,
    this.onAllInLifted,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final muted = textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final slot = this.slot;
    final entry = plan.entry;
    final isRecipe = entry is RecipeMeal;
    final home = homeCount;
    final offerHome =
        isRecipe && home != null && home > 0 && home < plan.servings;
    final title =
        mealTitle(entry, recipe?.title, l10n) ?? l10n.mealPlanRecipeFallback;
    final note = entry.note;

    final row = Row(
      children: [
        Expanded(
          child: AppTap(
            onTap: onOpen,
            ink: true,
            child: ConstrainedBox(
              constraints:
                  const BoxConstraints(minHeight: MitlistSpacing.space12),
              child: Padding(
                padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // A recipe is the day's content; leftovers and eating
                    // out are a quiet label, nothing to cook.
                    Text(
                      title,
                      style: isRecipe
                          ? textTheme.bodyLarge
                              ?.copyWith(fontWeight: FontWeight.w500)
                          : textTheme.bodyLarge
                              ?.copyWith(color: scheme.onSurfaceVariant),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Wrap(
                      children: [
                        for (final (i, part) in [
                          if (slot != null) _slotLabel(slot, l10n),
                          if (isRecipe) l10n.mealPlanServings(plan.servings),
                          if (note != null) note,
                          if (cooked == true) l10n.mealPlanCooked,
                        ].indexed) ...[
                          if (i > 0) Text(' · ', style: muted),
                          Text(part,
                              style: muted,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis),
                        ],
                        if (allIn)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(
                                start: MitlistSpacing.sm),
                            child: MealAllInMark(
                              key: ValueKey('meal-all-in-${plan.id}'),
                              label: l10n.momentMealAllInLabel,
                              animate: allInDrawing,
                              onLifted: onAllInLifted,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        // The cooked mark (plan 072, Done): a tick drawn in the cook's hand
        // and ink; marking it here draws it, a cook already known is there.
        if (cooked case final cooked?)
          InkCheck(
            key: ValueKey('meal-cooked-${plan.id}'),
            value: cooked,
            hand: cookInk.hand,
            ink: cookInk.ink,
            own: cookInk.own,
            animate: cookedHere,
            onChanged: (_) => onCooked(),
            semanticLabelOn: l10n.mealPlanUnmarkCooked,
            semanticLabelOff: l10n.mealPlanMarkCooked,
          ),
        PopupMenuButton<_MealAction>(
          icon: const AppIcon(name: 'ellipsisVertical', size: 20),
          tooltip: l10n.commonOptions,
          onSelected: (action) {
            switch (action) {
              case _MealAction.changeRecipe:
                onEdit();
              case _MealAction.servings:
                onServings();
              case _MealAction.note:
                onNote();
              case _MealAction.remove:
                onRemove();
            }
          },
          itemBuilder: (context) => [
            PopupMenuItem(
              value: _MealAction.changeRecipe,
              child: Text(isRecipe
                  ? l10n.mealPlanChangeRecipe
                  : l10n.mealPlanChangeMeal),
            ),
            if (isRecipe)
              PopupMenuItem(
                value: _MealAction.servings,
                child: Text(l10n.mealPlanServingsSheet),
              )
            else
              PopupMenuItem(
                value: _MealAction.note,
                child: Text(note == null
                    ? l10n.mealPlanAddNote
                    : l10n.mealPlanEditNote),
              ),
            const PopupMenuDivider(),
            PopupMenuItem(
              value: _MealAction.remove,
              child: Text(
                l10n.commonRemove,
                style: TextStyle(color: scheme.error),
              ),
            ),
          ],
        ),
      ],
    );
    final words = allInWords;
    if (words != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          row,
          MealThreadWords(text: words, shown: allInWordsShown),
          if (offerHome)
            _TextAction(
              label: l10n.mealPlanMakeServings(home),
              tooltip: l10n.mealPlanMakeServingsHint(home),
              color: MitlistTones.of(context).primaryText,
              onTap: () => onMatchHome(home),
            ),
        ],
      );
    }
    if (!offerHome) return row;
    // Its own line under the meal, so every menu stays at the row's end and
    // "Abendessen · 4 Portionen" keeps its one line.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        row,
        _TextAction(
          label: l10n.mealPlanMakeServings(home),
          tooltip: l10n.mealPlanMakeServingsHint(home),
          color: MitlistTones.of(context).primaryText,
          onTap: () => onMatchHome(home),
        ),
      ],
    );
  }
}

/// What the picker chose: a recipe meal (with its recipe), leftovers (with
/// the recipe they reuse, if one) or eating out, and the meal of the day.
typedef _PickedMeal = ({MealEntry entry, Recipe? recipe, String? slot});

/// How far back leftovers look for the recipe they reuse.
const _leftoversWindowDays = 3;

/// The recipes to plan from, under the plain choices that are not a recipe
/// (leftovers, eating out). Adding, it is titled with the day and, when more
/// than one meal of that day is free, offers them as chips with dinner (or
/// the latest free meal) chosen, so picking is the last tap.
class _RecipePickerSheet extends ConsumerStatefulWidget {
  /// The meal as it is, when changing one.
  final MealEntry? selected;

  /// The free meals of the day when adding; null when changing a recipe.
  final List<String>? slots;

  /// The meal being changed, when changing a recipe.
  final String? slot;

  final DateTime date;

  /// What the household planned before, for the suggestions; they show
  /// once it has been read.
  final Future<MealHistory> known;

  /// The meals already in the shown week.
  final List<PlannedMeal> week;

  const _RecipePickerSheet({
    required this.date,
    required this.known,
    required this.week,
    this.selected,
    this.slots,
    this.slot,
  });

  static Future<_PickedMeal?> show(
    BuildContext context, {
    required DateTime date,
    required Future<MealHistory> known,
    required List<PlannedMeal> week,
    MealEntry? selected,
    List<String>? slots,
    String? slot,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context).toLanguageTag();
    return showAppBottomSheet<_PickedMeal?>(
      context: context,
      title: slots == null
          ? l10n.mealPlanPickRecipe
          : DateFormat.MMMMEEEEd(locale).format(date),
      body: _RecipePickerSheet(
        date: date,
        known: known,
        week: week,
        selected: selected,
        slots: slots,
        slot: slot,
      ),
    );
  }

  @override
  ConsumerState<_RecipePickerSheet> createState() => _RecipePickerSheetState();
}

class _RecipePickerSheetState extends ConsumerState<_RecipePickerSheet> {
  final List<Recipe> _recipes = [];
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  bool _isLoading = true;
  String? _error;
  String? _slot;
  MealHistory? _known;

  @override
  void initState() {
    super.initState();
    final slots = widget.slots;
    if (slots != null && slots.isNotEmpty) {
      _slot = _MealPlanScreenState._defaultSlot(slots);
    }
    widget.known.then((known) {
      if (mounted) setState(() => _known = known);
    }, onError: (Object _) {});
    _load();
    _searchController.addListener(() {
      setState(() => _searchQuery = _searchController.text.toLowerCase());
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    // Cache first: the picker only needs something to choose from, and the
    // recipe cache already holds everything the kitchen has shown (including
    // recipes created offline that the server has not seen yet).
    final repo = await ref.read(recipeRepositoryProvider.future);
    final cached = await repo.getRecipesOnce();
    if (!mounted) return;
    if (cached.isNotEmpty) {
      setState(() {
        _recipes
          ..clear()
          ..addAll(cached);
        _isLoading = false;
      });
    }
    try {
      await repo.refreshRecipes(limit: 100);
      final fresh = await repo.getRecipesOnce();
      if (!mounted) return;
      setState(() {
        _recipes
          ..clear()
          ..addAll(fresh);
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted || cached.isNotEmpty) return;
      setState(() {
        _error = friendlyErrorMessage(e, AppLocalizations.of(context)!);
        _isLoading = false;
      });
    }
  }

  /// Recipe creation opens above this sheet; coming back, the new recipe is
  /// in the cache and ready to pick for the slot.
  Future<void> _createRecipe({required bool manual}) async {
    MomentDirector.of(context).touch();
    final created = await context.pushNamed<bool>(
      'recipeCreate',
      extra: <String, String?>{'entryMode': manual ? 'manual' : 'url'},
    );
    if (created == true && mounted) await _load();
  }

  /// Up to [suggestionCount] recipes for this meal that have something to
  /// say for them; none while searching.
  List<MealSuggestion> get _suggestions {
    final known = _known;
    if (known == null || _searchQuery.isNotEmpty) return const [];
    return rankMealSuggestions(
      recipes: _recipes,
      history: known.plans,
      cooks: known.cooks,
      week: widget.week,
      date: widget.date,
      slot: _slot ?? widget.slot ?? 'dinner',
    )
        .where((s) => s.reason != null && !s.recent)
        .take(suggestionCount)
        .toList();
  }

  /// The recipe planned in the [_leftoversWindowDays] days before this one,
  /// latest first, with its day: what leftovers most likely are.
  (Recipe, DateTime)? get _recentlyCooked {
    final known = _known;
    if (known == null) return null;
    final day = DateTime(widget.date.year, widget.date.month, widget.date.day);
    PlannedMeal? latest;
    for (final m in [...known.plans, ...known.cooks]) {
      final d = DateTime(m.date.year, m.date.month, m.date.day);
      final ago = daysBetween(d, day);
      if (ago < 1 || ago > _leftoversWindowDays) continue;
      if (latest == null ||
          d.isAfter(latest.date) ||
          (d ==
                  DateTime(
                      latest.date.year, latest.date.month, latest.date.day) &&
              _slotOrder(m.slot) > _slotOrder(latest.slot))) {
        latest = m;
      }
    }
    if (latest == null) return null;
    final recipe = _recipes.where((r) => r.id == latest!.recipeId).firstOrNull;
    return recipe == null ? null : (recipe, latest.date);
  }

  static int _slotOrder(String slot) => _DayCard.slots.indexOf(slot);

  /// The choices that are not a recipe, unless this server cannot save them.
  List<_EntryChoice> _entryChoices(AppLocalizations l10n) {
    final supported =
        ref.watch(serverFeaturesProvider).valueOrNull?.mealPlanEntries;
    if (supported == false || _searchQuery.isNotEmpty) return const [];
    final locale = Localizations.localeOf(context).toLanguageTag();
    return [
      if (_recentlyCooked case (final recipe, final day))
        _EntryChoice(
          entry: Leftovers(recipeId: recipe.id),
          recipe: recipe,
          label: l10n.mealEntryLeftoversOf(recipe.title),
          detail: l10n.mealEntryCookedOn(DateFormat.EEEE(locale).format(day)),
        ),
      _EntryChoice(entry: const Leftovers(), label: l10n.mealEntryLeftovers),
      _EntryChoice(entry: const EatingOut(), label: l10n.mealEntryEatingOut),
    ];
  }

  bool _isSelected(MealEntry entry) {
    final selected = widget.selected;
    return selected != null &&
        selected.kind == entry.kind &&
        selected.recipeId == entry.recipeId;
  }

  void _pick(MealEntry entry, Recipe? recipe) => Navigator.of(context)
      .pop<_PickedMeal>((entry: entry, recipe: recipe, slot: _slot));

  List<Recipe> get _filteredRecipes {
    if (_searchQuery.isEmpty) return _recipes;
    return _recipes.where((r) {
      final title = r.title.toLowerCase();
      final desc = r.descriptionShort.toLowerCase();
      final tags = r.tags.map((t) => t.toLowerCase()).join(' ');
      return title.contains(_searchQuery) ||
          desc.contains(_searchQuery) ||
          tags.contains(_searchQuery);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final choices = _entryChoices(l10n);
    // Leftovers and eating out need no recipe: they stay offered while the
    // recipes load, fail to, or do not exist yet.
    Widget withChoices(Widget state) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final c in choices) _choiceTile(context, c),
            state,
          ],
        );
    if (_isLoading) {
      return withChoices(const SizedBox(
        height: 200,
        child: Center(child: AppSpinner.page()),
      ));
    }
    if (_error != null) {
      return withChoices(AppEmptyState(
        title: l10n.mealPlanCouldNotLoadRecipes,
        description: _error,
        action: AppButton(
          variant: AppButtonVariant.outline,
          text: l10n.commonRetry,
          onPressed: _load,
        ),
      ));
    }
    if (_recipes.isEmpty) {
      return withChoices(AppEmptyState(
        title: l10n.mealPlanNoRecipes,
        description: l10n.mealPlanAddRecipesDesc,
        action: AppButton(
          text: l10n.mealPlanAddRecipe,
          icon: const AppIcon(name: 'plus'),
          onPressed: () => _createRecipe(manual: true),
        ),
        secondaryAction: AppButton(
          text: l10n.mealPlanImportRecipe,
          variant: AppButtonVariant.ghost,
          onPressed: () => _createRecipe(manual: false),
        ),
      ));
    }
    final slots = widget.slots;
    final suggestions = _suggestions;
    // Headings are strings; the plain choices, suggestions and recipes
    // their own rows.
    final entries = <Object>[
      ...choices,
      if (suggestions.isNotEmpty) ...[
        l10n.mealPlanSuggested,
        ...suggestions,
        l10n.mealPlanAllRecipes,
      ] else if (choices.isNotEmpty)
        l10n.mealPlanAllRecipes,
      ..._filteredRecipes,
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (slots != null && slots.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: MitlistSpacing.md),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Wrap(
                spacing: MitlistSpacing.sm,
                runSpacing: MitlistSpacing.sm,
                children: [
                  for (final slot in slots)
                    Semantics(
                      button: true,
                      selected: slot == _slot,
                      child: AppChip(
                        label: _slotLabel(slot, l10n),
                        selected: slot == _slot,
                        onSelected: (_) => setState(() => _slot = slot),
                      ),
                    ),
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
          child: FieldName(
              hint: l10n.mealPlanSearchRecipes,
              controller: _searchController,
              child: TextField(
                controller: _searchController,
                decoration: InputDecoration(
                  hintText: l10n.mealPlanSearchRecipes,
                  prefixIcon: const AppIcon(name: 'magnifyingGlass', size: 20),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: AppIcon(name: 'clear', size: 20),
                          tooltip: l10n.commonClearSearch,
                          onPressed: () => _searchController.clear(),
                        )
                      : null,
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(MitlistTheme.radiusSm),
                    borderSide: BorderSide(
                        color: Theme.of(context).colorScheme.outlineVariant),
                  ),
                ),
              )),
        ),
        SizedBox(
          // Taller than the old 320 on a tall phone, so the suggestions leave
          // room for the recipes below them.
          height: (MediaQuery.sizeOf(context).height * 0.5).clamp(320, 480),
          child: entries.isEmpty
              ? Center(
                  child: Text(
                    l10n.mealPlanNoMatch(_searchQuery),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                )
              : ListView.builder(
                  itemCount: entries.length,
                  itemBuilder: (context, index) => switch (entries[index]) {
                    final _EntryChoice c => _choiceTile(context, c),
                    final String heading => _heading(context, heading),
                    final MealSuggestion s => _tile(context, s.recipe,
                        reason: _reasonText(s.reason!, l10n)),
                    final Recipe r => _tile(context, r),
                    _ => const SizedBox.shrink(),
                  },
                ),
        ),
      ],
    );
  }

  Widget _heading(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.only(
            top: MitlistSpacing.sm, bottom: MitlistSpacing.xs),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context)
              .textTheme
              .labelLarge
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      );

  /// Leftovers or eating out: a plain row, its words only.
  Widget _choiceTile(BuildContext context, _EntryChoice c) {
    final detail = c.detail;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(c.label, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: detail == null
          ? null
          : Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: _isSelected(c.entry)
          ? AppIcon(name: 'check', color: MitlistTones.of(context).primaryText)
          : null,
      onTap: () => _pick(c.entry, c.recipe),
    );
  }

  /// A recipe to pick; a suggestion says why in a muted line.
  Widget _tile(BuildContext context, Recipe r, {String? reason}) {
    final l10n = AppLocalizations.of(context)!;
    return RecipeRow(
      title: r.title,
      imageUrl: r.imageUrl,
      showsPicture: _recipes.any((r) => r.imageUrl?.isNotEmpty ?? false),
      about: reason ??
          [
            if (r.totalMinutes > 0) recipeMinutes(r.totalMinutes, l10n),
            if (r.servings > 0) l10n.recipeServesLabel(r.servings),
          ].join(' · '),
      trailing: _isSelected(RecipeMeal(r.id))
          ? AppIcon(name: 'check', color: MitlistTones.of(context).primaryText)
          : null,
      onTap: () => _pick(RecipeMeal(r.id), r),
    );
  }
}

/// A row of the picker that is not a recipe.
class _EntryChoice {
  final MealEntry entry;
  final String label;
  final String? detail;

  /// The recipe leftovers reuse, for its title on the day.
  final Recipe? recipe;

  const _EntryChoice({
    required this.entry,
    required this.label,
    this.detail,
    this.recipe,
  });
}

/// A planned meal's note: one short line, saved with the one button. Pops
/// the trimmed note ('' to remove it), or null when dismissed.
class _NoteSheet extends StatefulWidget {
  final String? note;
  const _NoteSheet({this.note});

  static Future<String?> show(BuildContext context, {String? note}) {
    final l10n = AppLocalizations.of(context)!;
    return showAppBottomSheet<String?>(
      context: context,
      title: note == null ? l10n.mealPlanAddNote : l10n.mealPlanEditNote,
      body: _NoteSheet(note: note),
    );
  }

  @override
  State<_NoteSheet> createState() => _NoteSheetState();
}

class _NoteSheetState extends State<_NoteSheet> {
  /// Short enough for a day's line; the server keeps up to 200.
  static const _maxLength = 80;

  late final TextEditingController _controller =
      TextEditingController(text: widget.note);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() => Navigator.of(context).pop(_controller.text.trim());

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FieldName(
            hint: l10n.mealPlanNoteHint,
            controller: _controller,
            child: TextField(
              controller: _controller,
              autofocus: true,
              maxLength: _maxLength,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _save(),
              decoration: InputDecoration(hintText: l10n.mealPlanNoteHint),
            )),
        const SizedBox(height: MitlistSpacing.md),
        SizedBox(
          width: double.infinity,
          child: AppButton(
            variant: AppButtonVariant.solid,
            text: l10n.commonSave,
            onPressed: _save,
          ),
        ),
      ],
    );
  }
}

/// A suggestion's reason as the picker says it.
String _reasonText(SuggestionReason reason, AppLocalizations l10n) =>
    switch (reason) {
      UsuallyEvery(:final weeks) => l10n.mealSuggestionUsuallyEvery(weeks),
      NotHadInWeeks(:final weeks) => l10n.mealSuggestionNotHadInWeeks(weeks),
      NewRecipe() => l10n.mealSuggestionNew,
      Favourite(:final times, cooked: false) => l10n.mealSuggestionFavourite(
          times,
        ),
      Favourite(:final times, cooked: true) =>
        l10n.mealSuggestionFavouriteCooked(times),
    };

class _ServingsPickerSheet extends StatefulWidget {
  final int defaultServings;
  const _ServingsPickerSheet({required this.defaultServings});

  static Future<int?> show(BuildContext context,
      {required int defaultServings}) async {
    final l10n = AppLocalizations.of(context)!;
    return showAppBottomSheet<int?>(
      context: context,
      title: l10n.mealPlanServingsSheet,
      body: _ServingsPickerSheet(defaultServings: defaultServings),
    );
  }

  @override
  State<_ServingsPickerSheet> createState() => _ServingsPickerSheetState();
}

class _ServingsPickerSheetState extends State<_ServingsPickerSheet> {
  late int _servings;

  @override
  void initState() {
    super.initState();
    _servings = widget.defaultServings;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              icon: const AppIcon(name: 'minusCircleOutline'),
              tooltip: l10n.mealPlanFewerServings,
              onPressed:
                  _servings > 1 ? () => setState(() => _servings--) : null,
            ),
            Text(
              '$_servings',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            IconButton(
              icon: const AppIcon(name: 'addCircleOutline'),
              tooltip: l10n.mealPlanMoreServings,
              onPressed: () => setState(() => _servings++),
            ),
          ],
        ),
        const SizedBox(height: MitlistSpacing.md),
        SizedBox(
          width: double.infinity,
          child: AppButton(
            variant: AppButtonVariant.solid,
            text: l10n.commonConfirm,
            onPressed: () => Navigator.of(context).pop(_servings),
          ),
        ),
      ],
    );
  }
}
