import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../models/meal_plan_models.dart';
import '../../models/recipe_models.dart';
import '../../providers/group_provider.dart';
import '../../providers/list_provider.dart'
    show listRepositoryProvider, sseServiceProvider;
import '../../providers/meal_plan_provider.dart';
import '../../providers/outbox_provider.dart';
import '../../providers/recipe_provider.dart';
import '../../repositories/meal_plan_repository.dart';
import '../../repositories/outbox_error_classifier.dart';
import '../../router.dart' show currentGroupIdProvider;
import '../../services/sse_service.dart';
import '../../theme/spacing.dart';
import '../../theme/theme.dart';
import '../../l10n/app_localizations.dart';
import '../../utils/active_group_context.dart';
import '../../utils/calendar_days.dart';
import '../../utils/coalesced_refresh.dart';
import '../../utils/friendly_error.dart';
import '../../utils/haptics.dart';
import '../../utils/latest_request_guard.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/app_button.dart';
import '../../widgets/chip.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/attachment_image.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/spinner.dart';
import '../../exceptions.dart';

class MealPlanScreen extends ConsumerStatefulWidget {
  final String groupId;
  const MealPlanScreen({super.key, this.groupId = ''});

  @override
  ConsumerState<MealPlanScreen> createState() => _MealPlanScreenState();
}

class _MealPlanScreenState extends ConsumerState<MealPlanScreen> {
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
    _weekStart = DateTime(now.year, now.month, now.day);
    _resolveAndLoad();
  }

  @override
  void didUpdateWidget(covariant MealPlanScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.groupId == widget.groupId) return;
    _loadGuard.invalidate();
    _resolvedGroupId = null;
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
      if (event.groupId != groupId || !event.type.startsWith('meal_plan:')) {
        return;
      }
      _live.schedule(groupId);
    });
  }

  Future<void> _resolveAndLoad() async {
    if (widget.groupId.isNotEmpty) {
      _resolvedGroupId = widget.groupId;
      _listenLive(widget.groupId);
      await _load();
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
      final offline =
          classifyOutboxError(e) == OutboxErrorDisposition.unreachable;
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
        .map((p) => p.recipeId)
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
    setState(() => _weekStart = addDays(_weekStart, -7));
    _load();
  }

  void _nextWeek() {
    setState(() => _weekStart = addDays(_weekStart, 7));
    _load();
  }

  /// The servings this household plans for most often, so a new meal does
  /// not ask; null until something is planned.
  int? get _usualServings {
    if (_plans.isEmpty) return null;
    final counts = <int, int>{};
    for (final p in _plans) {
      counts[p.servings] = (counts[p.servings] ?? 0) + 1;
    }
    return counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }

  /// Two taps: the day's Add meal opens the recipes with the meal already
  /// chosen, and picking a recipe plans it at the household's usual servings
  /// (plans/052 journey 4). Servings change afterwards from the meal's menu.
  Future<void> _addMeal(DateTime date, List<String> freeSlots) async {
    final operation = 'add:${_formatDate(date)}';
    if (!_beginOperation(operation)) return;
    try {
      final picked =
          await _RecipePickerSheet.show(context, date: date, slots: freeSlots);
      if (picked == null || !mounted) return;
      final recipe = picked.recipe;
      final slot = picked.slot ?? _defaultSlot(freeSlots);
      final servings = _usualServings ?? recipe.servings;

      // Queued and shown at once; the outbox sends it when it can.
      final repo = await ref.read(mealPlanRepositoryProvider.future);
      final plan = await repo.createOfflineFirst(
        CreateMealPlanRequest(
          groupId: _resolvedGroupId!,
          date: _formatDate(date),
          slot: slot,
          recipeId: recipe.id,
          servings: servings,
        ),
        recipeTitle: recipe.title,
      );
      _editedWith = repo;
      if (!mounted) return;
      setState(() {
        _recipeCache[recipe.id] = recipe;
        _plans.add(plan);
      });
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
      final recipe = _recipeCache[plan.recipeId];
      AppToast.undo(
        context,
        message: l10n.mealPlanRemovedSnackbar(
            recipe?.title ?? l10n.mealPlanRecipeFallback),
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
          recipeId: removed.recipeId,
          servings: removed.servings,
        ),
        recipeTitle: recipe?.title,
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
    try {
      final plan = _plans.firstWhere(
        (p) => p.id == planId,
        orElse: () => throw const NotFoundException('Meal plan not found'),
      );
      final picked = await _RecipePickerSheet.show(context,
          date: plan.date, selectedRecipeId: plan.recipeId);
      if (picked == null || !mounted) return;
      final recipe = picked.recipe;

      final repo = await ref.read(mealPlanRepositoryProvider.future);
      final updated = await repo.updateOfflineFirst(
        plan,
        UpdateMealPlanRequest(recipeId: recipe.id, servings: plan.servings),
        recipeTitle: recipe.title,
      );
      _editedWith = repo;
      if (!mounted) return;
      setState(() {
        _recipeCache[recipe.id] = recipe;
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

  Future<void> _changeServings(String planId) async {
    final operation = 'plan:$planId';
    if (!_beginOperation(operation)) return;
    try {
      final plan = _plans.firstWhere(
        (p) => p.id == planId,
        orElse: () => throw const NotFoundException('Meal plan not found'),
      );
      final servings = await _ServingsPickerSheet.show(context,
          defaultServings: plan.servings);
      if (servings == null || servings == plan.servings || !mounted) return;
      final repo = await ref.read(mealPlanRepositoryProvider.future);
      final updated = await repo.updateOfflineFirst(
        plan,
        UpdateMealPlanRequest(recipeId: plan.recipeId, servings: servings),
        recipeTitle: _recipeCache[plan.recipeId]?.title,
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

  Future<void> _generateShoppingList() async {
    const operation = 'generate';
    if (!_beginOperation(operation)) return;
    unawaited(Haptics.light());
    try {
      final from = _formatDate(_weekStart);
      final to = _formatDate(addDays(_weekStart, 6));
      final (:listId, :itemCount) =
          await _generate(_resolvedGroupId!, from: from, to: to);
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        final router = GoRouter.of(context);
        final messenger = ScaffoldMessenger.of(context);
        AppToast.success(
          context,
          l10n.mealPlanShoppingListCreated(itemCount),
          actionLabel: l10n.mealPlanTrackCosts,
          onAction: () {
            messenger.hideCurrentSnackBar();
            router.goNamed('money');
          },
        );
        if (listId != null) {
          unawaited(context
              .pushNamed('listDetail', pathParameters: {'listId': listId}));
        }
      }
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

  /// The server generates the list when it can: one request, and its
  /// canonical grocery matching. It cannot when the device is offline, or when
  /// meals planned here are still queued (the server would build the list
  /// without them), so then the list is built on this device from cached
  /// recipes and queued through the list outbox like any other new list.
  Future<({String? listId, int itemCount})> _generate(
    String groupId, {
    required String from,
    required String to,
  }) async {
    final mealRepo = await ref.read(mealPlanRepositoryProvider.future);
    final online = await ref.read(connectivityServiceProvider).isOnline();
    if (online) {
      // Push this visit's edits first so the server sees the whole week.
      try {
        final coordinator = await ref.read(outboxCoordinatorProvider.future);
        await coordinator.flushSession(reason: 'generate shopping list');
      } catch (_) {
        // Still queued; the local path below covers it.
      }
      if (!await mealRepo.hasPendingChanges(groupId)) {
        try {
          final svc = await ref.read(mealPlanServiceProviderAsync.future);
          return await svc.generateShoppingList(
            groupId,
            from: from,
            to: to,
          );
        } catch (e) {
          // Only a request that never reached the server falls back: any
          // answer from it (including "nothing planned") is the real one.
          if (classifyOutboxError(e) != OutboxErrorDisposition.unreachable) {
            rethrow;
          }
        }
      }
    }

    final recipeRepo = await ref.read(recipeRepositoryProvider.future);
    final listRepo = await ref.read(listRepositoryProvider.future);
    final result = await mealRepo.generateShoppingListOfflineFirst(
      groupId: groupId,
      from: from,
      to: to,
      recipeOf: (id) async =>
          await recipeRepo.loadRecipeLocal(id) ??
          await recipeRepo.loadRecipe(id),
      ingredientsOf: recipeRepo.loadIngredients,
      createList: listRepo.createListOfflineFirst,
      createItem: (listId, req) => listRepo.createItemOfflineFirst(listId, req),
    );
    return (listId: result.listId, itemCount: result.itemCount);
  }

  List<MealPlan> _plansFor(DateTime date) {
    final ds = _formatDate(date);
    return _plans.where((p) => _formatDate(p.date) == ds).toList();
  }

  /// "Dec 10 – Dec 16", with the year only when the week is not in this
  /// one.
  static String _weekLabel(DateTime start, DateTime end, String locale) {
    final thisYear = DateTime.now().year;
    final format = start.year == thisYear && end.year == thisYear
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

    return Scaffold(
      appBar: MitlistAppBar(
        leading: IconButton(
          icon: const AppIcon(name: 'arrowLeft'),
          tooltip: l10n.commonBack,
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(l10n.mealPlanAppBarTitle),
        showStandardActions: false,
        actions: [
          // The server builds the list (its grocery matching decides what
          // goes on it), so the tap shows it is working until it answers.
          IconButton(
            icon: _activeOperations.contains('generate')
                ? const AppSpinner(size: AppSpinnerSize.sm)
                : const AppIcon(name: 'shoppingCart'),
            tooltip: l10n.mealPlanGenerateShoppingList,
            onPressed: _activeOperations.contains('generate')
                ? null
                : _generateShoppingList,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: MitlistSpacing.md, vertical: MitlistSpacing.sm),
            child: Row(
              children: [
                IconButton(
                  icon: const AppIcon(name: 'chevronLeft'),
                  tooltip: l10n.mealPlanPreviousWeek,
                  onPressed: _prevWeek,
                ),
                Expanded(
                  child: Text(
                    _weekLabel(_weekStart, weekEnd, locale),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleMedium,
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
          if (_isLoading)
            const Expanded(
              child: _MealPlanLoadingBody(),
            )
          else if (_error != null)
            Expanded(
              child: Center(
                child: AppEmptyState(
                  lottieAsset: 'assets/animations/lottie/404.lottie',
                  icon: const AppIcon(name: 'alertCircleOutline'),
                  title: l10n.commonSomethingWentWrong,
                  description: _error,
                  actions: [
                    AppButton(
                      variant: AppButtonVariant.outline,
                      text: l10n.commonRetry,
                      onPressed: _load,
                    ),
                  ],
                ),
              ),
            )
          else
            Expanded(
              child: RefreshIndicator(
                onRefresh: _load,
                child: ListView.builder(
                  padding:
                      const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
                  itemCount: 7,
                  itemBuilder: (context, index) {
                    final date = addDays(_weekStart, index);
                    return _DayCard(
                      date: date,
                      plans: _plansFor(date),
                      recipeCache: _recipeCache,
                      onAdd: (free) => _addMeal(date, free),
                      onRemove: _removePlan,
                      onEdit: _editPlan,
                      onServings: _changeServings,
                    );
                  },
                ),
              ),
            ),
        ],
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
                const Spacer(),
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
  final ValueChanged<String> onServings;

  const _DayCard({
    required this.date,
    required this.plans,
    required this.recipeCache,
    required this.onAdd,
    required this.onRemove,
    required this.onEdit,
    required this.onServings,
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
    final free = slots.where((s) => !plans.any((p) => p.slot == s)).toList();

    final header = Row(
      children: [
        Expanded(
          child: Text(
            DateFormat.EEEE(locale).format(date),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: isToday ? scheme.primary : null,
            ),
          ),
        ),
        const SizedBox(width: MitlistSpacing.sm),
        Text(
          DateFormat.MMMd(locale).format(date),
          maxLines: 1,
          style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );

    final addRow = Semantics(
      button: true,
      child: InkWell(
        onTap: () => onAdd(free),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(name: 'plus', size: 18, color: scheme.onSurfaceVariant),
              const SizedBox(width: MitlistSpacing.xs),
              Flexible(
                child: Text(
                  l10n.mealPlanAddMeal,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelLarge
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (plans.isEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.xs),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
        ),
        child: Row(
          children: [
            Expanded(child: header),
            const SizedBox(width: MitlistSpacing.md),
            addRow,
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.only(top: MitlistSpacing.md),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          const SizedBox(height: MitlistSpacing.xs),
          for (final slot in slots)
            for (final plan in plans.where((p) => p.slot == slot))
              _MealRow(
                slot: slot,
                plan: plan,
                recipe: recipeCache[plan.recipeId],
                onRemove: () => onRemove(plan.id),
                onEdit: () => onEdit(plan.id),
                onServings: () => onServings(plan.id),
                // The planned servings go along, so cooking and adding to a
                // list start from the amount the household planned for.
                onOpen: () => context.pushNamed('recipeDetail',
                    pathParameters: {'recipeId': plan.recipeId},
                    queryParameters: {'servings': '${plan.servings}'},
                    extra: recipeCache[plan.recipeId]),
              ),
          if (free.isNotEmpty) addRow,
        ],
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

enum _MealAction { changeRecipe, servings, remove }

/// A planned meal: the recipe, then which meal and for how many. Tapping it
/// opens the recipe; changing or removing it is in its menu, so the row
/// carries one control instead of three.
class _MealRow extends StatelessWidget {
  final String slot;
  final MealPlan plan;
  final Recipe? recipe;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onServings;
  final VoidCallback onRemove;

  const _MealRow({
    required this.slot,
    required this.plan,
    required this.recipe,
    required this.onOpen,
    required this.onEdit,
    required this.onServings,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final muted = textTheme.bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final slotLabel = _slotLabel(slot, l10n);

    return Row(
      children: [
        Expanded(
          child: Semantics(
            button: true,
            label: l10n.mealPlanOpenRecipe(slotLabel),
            child: InkWell(
              onTap: onOpen,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        recipe?.title ?? l10n.mealPlanRecipeFallback,
                        style: textTheme.bodyLarge
                            ?.copyWith(fontWeight: FontWeight.w500),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Wrap(
                        children: [
                          Text(slotLabel, style: muted),
                          Text(' · ', style: muted),
                          Text(l10n.mealPlanServings(plan.servings),
                              style: muted),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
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
              case _MealAction.remove:
                onRemove();
            }
          },
          itemBuilder: (context) => [
            PopupMenuItem(
              value: _MealAction.changeRecipe,
              child: Text(l10n.mealPlanChangeRecipe),
            ),
            PopupMenuItem(
              value: _MealAction.servings,
              child: Text(l10n.mealPlanServingsSheet),
            ),
            const PopupMenuDivider(),
            PopupMenuItem(
              value: _MealAction.remove,
              child: Text(
                l10n.commonRemove,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

typedef _PickedMeal = ({Recipe recipe, String? slot});

/// The recipes to plan from. Adding, it is titled with the day and, when more
/// than one meal of that day is free, offers them as chips with dinner (or
/// the latest free meal) chosen, so picking a recipe is the last tap.
class _RecipePickerSheet extends ConsumerStatefulWidget {
  final String? selectedRecipeId;

  /// The free meals of the day when adding; null when changing a recipe.
  final List<String>? slots;

  const _RecipePickerSheet({this.selectedRecipeId, this.slots});

  static Future<_PickedMeal?> show(
    BuildContext context, {
    required DateTime date,
    String? selectedRecipeId,
    List<String>? slots,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context).toLanguageTag();
    return showAppBottomSheet<_PickedMeal?>(
      context: context,
      title: slots == null
          ? l10n.mealPlanPickRecipe
          : DateFormat.MMMMEEEEd(locale).format(date),
      body: _RecipePickerSheet(
        selectedRecipeId: selectedRecipeId,
        slots: slots,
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

  @override
  void initState() {
    super.initState();
    final slots = widget.slots;
    if (slots != null && slots.isNotEmpty) {
      _slot = _MealPlanScreenState._defaultSlot(slots);
    }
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
    unawaited(Haptics.light());
    final created = await context.pushNamed<bool>(
      'recipeCreate',
      extra: <String, String?>{'entryMode': manual ? 'manual' : 'url'},
    );
    if (created == true && mounted) await _load();
  }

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
    if (_isLoading) {
      return const SizedBox(
        height: 200,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return AppEmptyState(
        lottieAsset: 'assets/animations/lottie/404.lottie',
        icon: const AppIcon(name: 'alertCircleOutline'),
        title: l10n.mealPlanCouldNotLoadRecipes,
        description: _error,
        actions: [
          AppButton(
            variant: AppButtonVariant.outline,
            text: l10n.commonRetry,
            onPressed: _load,
          ),
        ],
      );
    }
    if (_recipes.isEmpty) {
      return AppEmptyState(
        lottieAsset: 'assets/animations/lottie/Recipes.lottie',
        icon: const AppIcon(name: 'restaurantOutline'),
        title: l10n.mealPlanNoRecipes,
        description: l10n.mealPlanAddRecipesDesc,
        actions: [
          AppButton(
            text: l10n.mealPlanAddRecipe,
            icon: const AppIcon(name: 'plus'),
            onPressed: () => _createRecipe(manual: true),
          ),
          AppButton(
            text: l10n.mealPlanImportRecipe,
            variant: AppButtonVariant.outline,
            onPressed: () => _createRecipe(manual: false),
          ),
        ],
      );
    }
    final slots = widget.slots;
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
          ),
        ),
        SizedBox(
          height: 320,
          child: _filteredRecipes.isEmpty
              ? Center(
                  child: Text(
                    l10n.mealPlanNoMatch(_searchQuery),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                )
              : ListView.builder(
                  itemCount: _filteredRecipes.length,
                  itemBuilder: (context, index) {
                    final r = _filteredRecipes[index];
                    final isSelected = r.id == widget.selectedRecipeId;
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: r.imageUrl != null
                          ? ClipRRect(
                              borderRadius:
                                  BorderRadius.circular(MitlistTheme.radiusSm),
                              child: Semantics(
                                label: l10n.recipeImageSemantics(r.title),
                                child: AttachmentImage(
                                  cacheKey: r.imageUrl!,
                                  url: r.imageUrl!,
                                  width: 48,
                                  height: 48,
                                  fit: BoxFit.cover,
                                  cacheWidth: (48 *
                                          MediaQuery.devicePixelRatioOf(
                                              context) *
                                          1.5)
                                      .round(),
                                  errorBuilder: (_, __, ___) =>
                                      const AppIcon(name: 'image', size: 48),
                                ),
                              ),
                            )
                          : null,
                      title: Text(r.title,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: r.descriptionShort.isNotEmpty
                          ? Text(r.descriptionShort,
                              maxLines: 1, overflow: TextOverflow.ellipsis)
                          : null,
                      trailing: isSelected
                          ? AppIcon(
                              name: 'check',
                              color: Theme.of(context).colorScheme.primary)
                          : null,
                      onTap: () => Navigator.of(context)
                          .pop<_PickedMeal>((recipe: r, slot: _slot)),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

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
