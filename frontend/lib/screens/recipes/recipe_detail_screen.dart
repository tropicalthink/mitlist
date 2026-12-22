import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../moments/moment_director.dart';
import '../../l10n/app_localizations.dart';
import '../../models/recipe_models.dart';
import '../../providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import '../../providers/list_provider.dart' show sseServiceProvider;
import '../../providers/outbox_provider.dart';
import '../../providers/recipe_provider.dart';
import '../../repositories/recipe_repository.dart';
import '../../services/api_error_mapper.dart' show isNotFoundError;
import '../../services/sse_service.dart' show SseEvent;
import '../../sheets/recipe_add_to_cookbook_sheet.dart';
import '../../sheets/plan_recipe_sheet.dart';
import '../../sheets/recipe_add_to_list_sheet.dart';
import '../../theme/spacing.dart';
import '../../theme/theme.dart';
import '../../theme/typography.dart';
import '../../utils/coalesced_refresh.dart';
import '../../utils/cook_mode.dart' show cookScale;
import '../../utils/cooked_summary.dart';
import '../../utils/household_cooks.dart';
import '../../utils/friendly_error.dart';
import '../../utils/format_number.dart';
import '../../utils/latest_request_guard.dart';
import '../../utils/recipe_ingredient_sections.dart';
import '../../utils/recipe_quantity.dart';
import '../../utils/safe_launch.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/item_icon.dart';
import '../../widgets/recipe_ingredient_rows.dart';
import '../../widgets/servings_stepper.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/attachment_image.dart';
import '../../widgets/skeleton.dart';
import 'recipe_creation_screen.dart' show RecipeEditStart;

enum _RecipeMenuAction { edit, addToCookbook, delete }

class RecipeDetailScreen extends ConsumerStatefulWidget {
  final String recipeId;

  /// The recipe as the opening screen already holds it, painted on the push
  /// frame while the full copy loads.
  final Recipe? initial;

  /// The servings a meal plan set for this recipe, when opened from it:
  /// cook mode and "Add to list" start from it instead of the recipe's own.
  final int? plannedServings;

  /// The planned meal this was opened from: finishing cook mode records
  /// that meal as cooked.
  final String? plannedMealId;

  const RecipeDetailScreen({
    super.key,
    required this.recipeId,
    this.initial,
    this.plannedServings,
    this.plannedMealId,
  });

  @override
  ConsumerState<RecipeDetailScreen> createState() => _RecipeDetailScreenState();
}

class _RecipeDetailScreenState extends ConsumerState<RecipeDetailScreen> {
  Recipe? _recipe;
  List<RecipeIngredient> _ingredients = const [];
  List<RecipeStep> _steps = const [];
  bool _isLoading = true;
  bool _hasError = false;

  /// The server has no such recipe (any more).
  bool _gone = false;
  bool _isDeleting = false;
  bool _isSharing = false;

  /// What the servings stepper is at, once the person has moved it.
  int? _chosenServings;
  final LatestRequestGuard _loadGuard = LatestRequestGuard();

  /// The load whose network answer is on screen; a saved copy arriving
  /// after it must not cover it.
  int? _liveRequest;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (initial != null && initial.id == widget.recipeId) _recipe = initial;
    _load();
    // A housemate changed the recipe being read.
    _liveSub = ref.read(sseServiceProvider).events.listen((event) {
      if (event.isResync ||
          event.type.startsWith('recipe:') &&
              event.payload['recipe_id'] == widget.recipeId) {
        _live.schedule(widget.recipeId);
      }
    });
  }

  StreamSubscription<SseEvent>? _liveSub;
  late final CoalescedRefresh<String> _live = CoalescedRefresh((id) async {
    if (mounted && id == widget.recipeId && !_isDeleting) await _load();
  });

  @override
  void didUpdateWidget(covariant RecipeDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.recipeId == widget.recipeId) return;
    _loadGuard.invalidate();
    _recipe = null;
    _ingredients = const [];
    _steps = const [];
    _hasError = false;
    _gone = false;
    _isDeleting = false;
    _isLoading = true;
    _load();
  }

  @override
  void dispose() {
    unawaited(_liveSub?.cancel());
    _live.cancel();
    _loadGuard.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final request = _loadGuard.begin();
    final hadContent = _recipe != null;
    setState(() {
      _isLoading = !hadContent;
      _hasError = false;
    });
    try {
      // The repository answers offline too: from the cache, or from the
      // queued create for a recipe made on this device that has not synced.
      final repo = await ref.read(recipeRepositoryProvider.future);
      final remote = repo.loadRecipe(widget.recipeId);
      final ingredientsLoad = repo
          .loadIngredients(widget.recipeId)
          .catchError((Object _) => const <RecipeIngredient>[]);
      final stepsLoad = repo
          .loadSteps(widget.recipeId)
          .catchError((Object _) => const <RecipeStep>[]);
      unawaited(_paintSaved(repo, request));
      final recipe = await remote;
      final ingredients = await ingredientsLoad;
      final steps = await stepsLoad;
      if (!mounted || !_loadGuard.isCurrent(request)) return;
      _liveRequest = request;
      setState(() {
        _recipe = recipe;
        _ingredients = ingredients;
        _steps = steps;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted || !_loadGuard.isCurrent(request)) return;
      if (isNotFoundError(e)) {
        _liveRequest = request;
        setState(() {
          _recipe = null;
          _isLoading = false;
          _gone = true;
        });
        return;
      }
      if (_recipe != null) {
        setState(() => _isLoading = false);
        AppToast.error(
            context, AppLocalizations.of(context)!.recipeDetailCouldNotLoad);
        return;
      }
      setState(() {
        _isLoading = false;
        _hasError = true;
      });
    }
  }

  /// Paints what this device saved (the recipe, and the ingredients and
  /// steps of the last visit) while the network answers, unless the network
  /// got there first.
  Future<void> _paintSaved(RecipeRepository repo, int request) async {
    final saved = await repo.loadSavedDetail(widget.recipeId);
    if (!mounted || !_loadGuard.isCurrent(request)) return;
    if (_liveRequest == request) return;
    setState(() {
      if (_recipe == null && saved.recipe != null) {
        _recipe = saved.recipe;
        _isLoading = false;
      }
      if (_ingredients.isEmpty) _ingredients = saved.ingredients;
      if (_steps.isEmpty) _steps = saved.steps;
    });
  }

  /// Hands a share link to the OS share sheet.
  ///
  /// The link opens the recipe inside Mitlist for anyone who has it, and falls
  /// back to the web app — recipe visible, with a prompt to install — for
  /// anyone who does not. The server mints the token on first share and
  /// returns the same one afterwards, so sharing twice does not scatter extra
  /// live links.
  Future<void> _shareRecipe() async {
    final recipe = _recipe;
    if (recipe == null) return;
    final l10n = AppLocalizations.of(context)!;

    setState(() => _isSharing = true);
    try {
      // A share link is minted by the server, so the recipe has to exist
      // there. One created offline gets a chance to sync first; if it still
      // cannot, say so instead of sending a temporary id the server rejects.
      final repo = await ref.read(recipeRepositoryProvider.future);
      var recipeId = recipe.id;
      if (await repo.isPendingCreate(recipeId)) {
        try {
          final coordinator = await ref.read(outboxCoordinatorProvider.future);
          await coordinator.flushSession(reason: 'share recipe');
        } catch (_) {
          // The check below shows the connection toast when the recipe is still unsaved.
        }
        if (await repo.isPendingCreate(recipeId)) {
          if (mounted) AppToast.error(context, l10n.commonCheckConnection);
          return;
        }
      }
      recipeId = repo.resolveRecipeId(recipeId);
      final service = await ref.read(recipeServiceProviderAsync.future);
      final link = await service.createShareLink(recipeId);
      if (!mounted) return;

      // iOS renders a shared URL as a link card; everywhere else a URL is
      // plain text anyway, so the text form carries the title too.
      final box = context.findRenderObject() as RenderBox?;
      final origin =
          box == null ? null : box.localToGlobal(Offset.zero) & box.size;
      final asLink = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
      try {
        await SharePlus.instance.share(
          ShareParams(
            uri: asLink ? Uri.parse(link.url) : null,
            text: asLink ? null : l10n.recipeShareText(recipe.title, link.url),
            subject: l10n.recipeShareSubject(recipe.title),
            title: recipe.title,
            sharePositionOrigin: origin,
            mailToFallbackEnabled: false,
          ),
        );
      } catch (_) {
        if (!kIsWeb) rethrow;
        // A desktop browser without a share sheet: the plugin would open an
        // email. The link itself is what the person came for.
        await Clipboard.setData(ClipboardData(text: link.url));
        if (mounted) AppToast.success(context, l10n.recipeShareCopied);
      }
    } catch (e) {
      if (!mounted) return;
      AppToast.error(context, friendlyErrorMessage(e, l10n));
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  Future<void> _confirmDelete() async {
    if (_isDeleting) return;
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showAppDialog<bool>(
      context: context,
      title: l10n.recipeDetailDeleteTitle,
      body: Text(l10n.recipeDetailDeleteBody),
      actions: [
        AppButton(
          text: l10n.commonCancel,
          variant: AppButtonVariant.outline,
          onPressed: () =>
              Navigator.of(context, rootNavigator: true).pop(false),
        ),
        const SizedBox(width: MitlistSpacing.sm),
        AppButton(
          text: l10n.commonDelete,
          color: AppButtonColor.error,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
        ),
      ],
    );
    if (confirmed != true || !mounted) return;
    setState(() => _isDeleting = true);
    try {
      // Removed locally at once; the delete replays from the outbox.
      final repo = await ref.read(recipeRepositoryProvider.future);
      await repo.deleteRecipeOfflineFirst(widget.recipeId);
      if (!mounted) return;
      context.pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isDeleting = false);
      AppToast.error(
          context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
    }
  }

  /// Whether the recipe says how many it serves, so amounts can follow a
  /// different count.
  bool get _scalable => (_recipe?.servings ?? 0) > 0;

  /// The servings the page shows amounts for: the stepper's, else the meal
  /// plan's, else the recipe's own.
  int get _servings =>
      (_chosenServings ?? widget.plannedServings ?? _recipe?.servings ?? 1)
          .clamp(1, 99);

  double get _scale =>
      _scalable ? cookScale(_recipe!.servings, _servings) : 1.0;

  Future<void> _startCook() async {
    final recipe = _recipe;
    if (recipe == null) return;
    await context.pushNamed(
      'recipeCook',
      pathParameters: {'recipeId': widget.recipeId},
      extra: <String, Object?>{
        'recipe': recipe,
        'ingredients': _ingredients,
        'steps': _steps,
        'servings': _scalable ? _servings : widget.plannedServings,
        'mealPlanId': widget.plannedMealId,
      },
    );
    // It may have been cooked: the page says how often.
    _live.schedule(widget.recipeId);
  }

  Future<void> _addToList() async {
    final recipe = _recipe;
    if (recipe == null) return;
    MomentDirector.of(context).touch();
    // The recipe's own amounts and servings; the sheet opens at the servings
    // this page shows and scales from the recipe's.
    await RecipeAddToListSheet.show(
      context,
      recipeId: recipe.id,
      recipeTitle: recipe.title,
      recipeServings: recipe.servings,
      servings: _scalable ? _servings : null,
      ingredients: _ingredients,
      mealPlanId: widget.plannedMealId,
    );
  }

  Future<void> _plan() async {
    final recipe = _recipe;
    if (recipe == null) return;
    await PlanRecipeSheet.show(context, recipe: recipe, servings: _servings);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    // Sharing, editing and deleting are the owner's (the server refuses
    // anyone else).
    final mine =
        _recipe?.canChange(ref.watch(currentUserIdProvider).valueOrNull) ??
            false;
    return Scaffold(
      appBar: MitlistAppBar(
        title: Text(
          l10n.recipeDetailTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        showStandardActions: false,
        leading: IconButton(
          icon: const AppIcon(name: 'arrowLeft'),
          tooltip: l10n.commonBack,
          onPressed: () => context.pop(),
        ),
        actions: [
          if (mine)
            IconButton(
              icon: const AppIcon(name: 'share'),
              tooltip: l10n.recipeDetailShareTooltip,
              onPressed: _isSharing ? null : _shareRecipe,
            ),
          // Delete is never one tap away next to Share (plans/051).
          if (_recipe != null)
            PopupMenuButton<_RecipeMenuAction>(
              icon: const AppIcon(name: 'ellipsisVertical'),
              tooltip: l10n.commonOptions,
              onSelected: (action) {
                switch (action) {
                  case _RecipeMenuAction.edit:
                    _edit();
                  case _RecipeMenuAction.addToCookbook:
                    RecipeAddToCookbookSheet.show(
                      context,
                      recipeId: _recipe!.id,
                    );
                  case _RecipeMenuAction.delete:
                    if (!_isDeleting) _confirmDelete();
                }
              },
              itemBuilder: (context) {
                final scheme = Theme.of(context).colorScheme;
                return [
                  if (mine)
                    PopupMenuItem(
                      value: _RecipeMenuAction.edit,
                      child: Row(
                        children: [
                          AppIcon(
                              name: 'pencil',
                              size: 18,
                              color: scheme.onSurface),
                          const SizedBox(width: MitlistSpacing.sm),
                          Text(l10n.recipeDetailEdit),
                        ],
                      ),
                    ),
                  PopupMenuItem(
                    value: _RecipeMenuAction.addToCookbook,
                    child: Row(
                      children: [
                        AppIcon(
                            name: 'squares2x2',
                            size: 18,
                            color: scheme.onSurface),
                        const SizedBox(width: MitlistSpacing.sm),
                        Text(l10n.recipeDetailAddToCookbook),
                      ],
                    ),
                  ),
                  if (mine) ...[
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: _RecipeMenuAction.delete,
                      child: Row(
                        children: [
                          AppIcon(name: 'trash', size: 18, color: scheme.error),
                          const SizedBox(width: MitlistSpacing.sm),
                          Text(
                            l10n.recipeDetailDeleteTooltip,
                            style: TextStyle(color: scheme.error),
                          ),
                        ],
                      ),
                    ),
                  ],
                ];
              },
            ),
        ],
      ),
      body: _buildBody(context),
      bottomNavigationBar: _recipe == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  MitlistSpacing.md,
                  MitlistSpacing.sm,
                  MitlistSpacing.md,
                  MitlistSpacing.md,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: AppButton(
                        text: l10n.recipeDetailAddToList,
                        size: AppButtonSize.lg,
                        variant: AppButtonVariant.outline,
                        onPressed: _addToList,
                      ),
                    ),
                    // Cook takes the room its short label needs and
                    // Add to list the rest: halves made "Zur Liste
                    // hinzufügen" wrap at 360 wide.
                    if (_steps.isNotEmpty) ...[
                      const SizedBox(width: MitlistSpacing.sm),
                      AppButton(
                        text: l10n.recipeDetailCook,
                        size: AppButtonSize.lg,
                        onPressed: _startCook,
                      ),
                    ],
                  ],
                ),
              ),
            ),
    );
  }

  /// Opens the recipe in the form, filled in with what this page shows, and
  /// reloads once an edit is saved.
  Future<void> _edit() async {
    final recipe = _recipe;
    if (recipe == null) return;
    final saved = await context.pushNamed<bool>(
      'recipeEdit',
      pathParameters: {'recipeId': recipe.id},
      extra: RecipeEditStart(
        recipe: recipe,
        ingredients: _ingredients,
        steps: _steps,
      ),
    );
    if (saved == true && mounted) await _load();
  }

  Widget _buildBody(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    if (_isLoading) {
      return _buildLoading();
    }
    if (_gone) {
      return Center(
        child: AppEmptyState(
          title: l10n.recipeDetailGone,
          description: l10n.recipeDetailGoneDesc,
          action: AppButton(
            text: l10n.navKitchen,
            variant: AppButtonVariant.outline,
            onPressed: () => context.go('/recipes'),
          ),
        ),
      );
    }
    if (_hasError || _recipe == null) {
      return Center(
        child: AppEmptyState(
          title: l10n.recipeDetailCouldNotLoad,
          description: l10n.commonCheckConnection,
          action: AppButton(
            text: l10n.commonRetry,
            variant: AppButtonVariant.outline,
            onPressed: _load,
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(MitlistSpacing.md),
        child: _buildContent(context, _recipe!),
      ),
    );
  }

  Widget _buildLoading() {
    return ListView(
      padding: const EdgeInsets.all(MitlistSpacing.md),
      children: const [
        AppSkeleton(width: 80, height: 28),
        SizedBox(height: MitlistSpacing.md),
        AppSkeleton(width: double.infinity, height: 32),
        SizedBox(height: MitlistSpacing.md),
        AppSkeleton(width: double.infinity, height: 200),
        SizedBox(height: MitlistSpacing.md),
        AppSkeleton(width: double.infinity, height: 160),
        SizedBox(height: MitlistSpacing.md),
        AppSkeleton(width: double.infinity, height: 240),
      ],
    );
  }

  Widget _buildContent(BuildContext context, Recipe recipe) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final nutritionMap = _parseNutrition(recipe.nutritionJson);
    final equipmentList = _parseEquipment(recipe.equipmentJson);
    final cooks = ref.watch(activeHouseholdCooksProvider).valueOrNull ??
        HouseholdCooks.empty;
    final cooked = cookedSummary(cooks.tally(recipe), l10n);
    final facts = [
      if (recipe.prepTime > 0)
        _Fact(
            label: l10n.recipeDetailPrep,
            value: l10n.recipeMinLabel(recipe.prepTime)),
      if (recipe.cookTime > 0)
        _Fact(
            label: l10n.recipeDetailCook,
            value: l10n.recipeMinLabel(recipe.cookTime)),
      // The source's own total, not prep plus cook: many pages give only it.
      if (recipe.totalTime > 0)
        _Fact(
            label: l10n.recipeDetailTotal,
            value: l10n.recipeMinLabel(recipe.totalTime)),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          recipe.title,
          style: theme.textTheme.headlineSmall,
        ),
        const SizedBox(height: MitlistSpacing.xs),
        // Who sees it and who wrote it, as words under the title rather than
        // a black pill that looked like a button (plans/053).
        Text(
          [
            recipe.isSharedWithHousehold
                ? l10n.recipeDetailSharedLabel
                : l10n.recipeDetailPrivateLabel,
            if (recipe.author.isNotEmpty) l10n.recipeDetailBy(recipe.author),
            if (recipe.tags.isNotEmpty) recipe.tags.join(', '),
          ].join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        if (cooked != null) ...[
          const SizedBox(height: MitlistSpacing.xs),
          Text(
            cooked,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (recipe.ratingValue > 0) ...[
          const SizedBox(height: MitlistSpacing.xs),
          Row(
            children: [
              AppIcon(
                  name: 'star',
                  size: 16,
                  color: MitlistTones.of(context).primaryText),
              const SizedBox(width: MitlistSpacing.xs),
              Text(
                l10n.recipeRatingLabel(
                    formatDecimal(recipe.ratingValue,
                        minDecimals: 1, maxDecimals: 1),
                    recipe.ratingCount),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ],
        if (recipe.imageUrl != null && recipe.imageUrl!.isNotEmpty) ...[
          const SizedBox(height: MitlistSpacing.md),
          ClipRRect(
            borderRadius: BorderRadius.zero,
            child: AttachmentImage(
              cacheKey: recipe.imageUrl!,
              url: recipe.imageUrl!,
              height: 220,
              width: double.infinity,
              fit: BoxFit.cover,
              cacheWidth: (MediaQuery.sizeOf(context).width *
                      MediaQuery.devicePixelRatioOf(context) *
                      1.5)
                  .round(),
              errorBuilder: (_, __, ___) => Container(
                color: colorScheme.surfaceContainerLow,
                height: 220,
                child:
                    const Center(child: AppIcon(name: 'restaurant', size: 48)),
              ),
            ),
          ),
        ],
        if (recipe.description.isNotEmpty) ...[
          const SizedBox(height: MitlistSpacing.md),
          Text(
            recipe.description,
            style: theme.textTheme.bodyMedium,
          ),
        ],
        // Prep, cook and servings side by side: three facts, one glance. Only
        // the ones the recipe has: a typed-in recipe without times read
        // "Not set · Not set" over its ingredients.
        if (facts.isNotEmpty) ...[
          const SizedBox(height: MitlistSpacing.lg),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final fact in facts) Expanded(child: fact),
              for (var i = facts.length; i < 3; i++)
                const Expanded(child: SizedBox.shrink()),
            ],
          ),
        ],
        if (nutritionMap.isNotEmpty) ...[
          const SizedBox(height: MitlistSpacing.md),
          _SectionHeader(title: l10n.recipeDetailNutrition),
          const SizedBox(height: MitlistSpacing.xs),
          Text(
            nutritionMap.entries.map((e) => '${e.key}: ${e.value}').join(' · '),
            style: theme.textTheme.bodyMedium,
          ),
        ],
        if (equipmentList.isNotEmpty) ...[
          const SizedBox(height: MitlistSpacing.md),
          _SectionHeader(title: l10n.recipeDetailEquipment),
          const SizedBox(height: MitlistSpacing.xs),
          Text(
            equipmentList.join(', '),
            style: theme.textTheme.bodyMedium,
          ),
        ],
        if (_scalable) ...[
          const SizedBox(height: MitlistSpacing.md),
          ServingsStepper(
            servings: _servings,
            onChanged: (servings) => setState(() => _chosenServings = servings),
          ),
        ],
        // Planning starts here too, not only from the meal plan's picker.
        const SizedBox(height: MitlistSpacing.sm),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: AppButton(
            text: l10n.recipePlanForDinner,
            variant: AppButtonVariant.outline,
            icon: const AppIcon(name: 'calendarDays', size: 18),
            onPressed: _plan,
          ),
        ),
        if (_ingredients.isNotEmpty) ...[
          const SizedBox(height: MitlistSpacing.lg),
          _SectionHeader(
            title: l10n.recipeDetailIngredients,
            count: _ingredients.length,
          ),
          const SizedBox(height: MitlistSpacing.xs),
          _PlainRows(
            child: Semantics(
              label: l10n.recipeDetailIngredientCount(_ingredients.length),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final group in groupIngredients(_ingredients)) ...[
                    if (group.heading.isNotEmpty)
                      RecipeIngredientGroupHeading(group.heading),
                    for (final (idx, ing) in group.items.indexed) ...[
                      _ingredientRow(ing, theme, colorScheme,
                          scale: _scale, locale: l10n.localeName),
                      if (idx < group.items.length - 1)
                        Divider(
                          height: 1,
                          thickness: 1,
                          color: colorScheme.outlineVariant,
                        ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ],
        if (_steps.isNotEmpty) ...[
          const SizedBox(height: MitlistSpacing.lg),
          _SectionHeader(
            title: l10n.recipeDetailSteps,
            count: _steps.length,
          ),
          const SizedBox(height: MitlistSpacing.xs),
          _PlainRows(
            child: Semantics(
              label: l10n.recipeDetailStepCount(_steps.length),
              child: Column(
                children: _steps.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final step = entry.value;
                  final desc = step.description.isNotEmpty
                      ? step.description
                      : step.name;
                  return Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: MitlistSpacing.sm,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: MitlistSpacing.lg,
                              child: Text(
                                '${idx + 1}',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                desc,
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (idx < _steps.length - 1)
                        Divider(
                          height: 1,
                          thickness: 1,
                          color: colorScheme.outlineVariant,
                        ),
                    ],
                  );
                }).toList(),
              ),
            ),
          ),
        ],
        if (recipe.videoUrl.isNotEmpty) ...[
          const SizedBox(height: MitlistSpacing.md),
          _LinkRow(
            icon: 'playCircleOutline',
            label: l10n.recipeDetailWatchVideo,
            semanticLabel: l10n.recipeDetailWatchVideoSemantics,
            onTap: () => safeLaunchUrl(recipe.videoUrl),
          ),
        ],
        if (recipe.sourceUrl.isNotEmpty) ...[
          const SizedBox(height: MitlistSpacing.md),
          _LinkRow(
            icon: 'openInNew',
            label: l10n.recipeDetailViewOriginal,
            semanticLabel: l10n.recipeDetailViewOriginalSemantics,
            onTap: () => safeLaunchUrl(recipe.sourceUrl),
          ),
        ],
        const SizedBox(height: MitlistSpacing.lg),
      ],
    );
  }

  /// One ingredient: its name with the note muted after it, the amount on
  /// the right.
  static Widget _ingredientRow(
      RecipeIngredient ing, ThemeData theme, ColorScheme colorScheme,
      {required double scale, required String locale}) {
    final amount = formatAmount(ing.quantity, ing.unit,
        quantityMax: ing.quantityMax, scale: scale, locale: locale);
    final name = ing.name.isNotEmpty ? ing.name : ing.rawText;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
      child: Row(
        children: [
          // Sized to the line beside it, so the row keeps its height.
          ItemIcon(name: name, size: 16),
          const SizedBox(width: MitlistSpacing.xs),
          Expanded(
            child: RecipeIngredientLabel(
              name,
              note: noteBesideName(ing),
              style: theme.textTheme.bodyMedium,
            ),
          ),
          if (amount.isNotEmpty) ...[
            const SizedBox(width: MitlistSpacing.sm),
            Text(
              amount,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
    );
  }

  static Map<String, String> _parseNutrition(String jsonStr) {
    if (jsonStr.trim().isEmpty) return {};
    try {
      final decoded = jsonDecode(jsonStr);
      if (decoded is Map) {
        return decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
      }
    } catch (_) {
      // Failed to parse nutrition JSON; return empty map.
    }
    return {};
  }

  static List<String> _parseEquipment(String jsonStr) {
    if (jsonStr.trim().isEmpty) return [];
    try {
      final decoded = jsonDecode(jsonStr);
      if (decoded is List) {
        return decoded.whereType<String>().toList();
      }
    } catch (_) {
      // Failed to parse equipment JSON; return empty list.
    }
    return [];
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.count});

  final String title;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(title, style: theme.textTheme.titleSmall),
        if (count != null) ...[
          const SizedBox(width: MitlistSpacing.xs),
          Text(
            count.toString(),
            style: MitlistTypography.labelXSmall(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

/// One of the facts under the title: the value large, its name small.
class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// Rows under a section heading: a hairline above and below, no box.
class _PlainRows extends StatelessWidget {
  const _PlainRows({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final line =
        BorderSide(color: Theme.of(context).colorScheme.outlineVariant);
    return DecoratedBox(
      decoration: BoxDecoration(border: Border(top: line, bottom: line)),
      child: child,
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({
    required this.icon,
    required this.label,
    required this.semanticLabel,
    required this.onTap,
  });

  final String icon;
  final String label;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticLabel,
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.xs),
          child: Row(
            children: [
              AppIcon(
                  name: icon,
                  size: 16,
                  color: MitlistTones.of(context).primaryText),
              const SizedBox(width: MitlistSpacing.xs),
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: MitlistTones.of(context).primaryText,
                      ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
