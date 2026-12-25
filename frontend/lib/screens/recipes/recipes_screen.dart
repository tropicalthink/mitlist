import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../moments/patina.dart';
import '../../moments/moment_director.dart';
import '../../l10n/app_localizations.dart';
import '../../models/recipe_models.dart';
import '../../providers/group_provider.dart';
import '../../providers/list_provider.dart' show sseServiceProvider;
import '../../providers/meal_plan_provider.dart';
import '../../providers/recipe_provider.dart';
import '../../router.dart' show BottomNavScaffold, currentGroupIdProvider;
import '../../services/tabs_ahead.dart';
import '../../services/group_id_validator.dart';
import '../../sheets/recipe_add_to_list_sheet.dart';
import '../../theme/spacing.dart';
import '../../theme/theme.dart';
import '../../utils/shell_tab_load.dart';
import '../../utils/active_group_context.dart';
import '../../utils/coalesced_refresh.dart';
import '../../utils/on_screen.dart';
import '../../utils/format_number.dart';
import '../../utils/household_cooks.dart';
import '../../services/recipe_service.dart';
import '../../services/sse_service.dart' show SseEvent;
import '../../widgets/alert.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/app_input.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_tap.dart';
import '../../widgets/attachment_image.dart';
import '../../widgets/chip.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/load_error_state.dart';
import '../../widgets/list_entrance.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/tab_intro_line.dart';

class RecipesScreen extends ConsumerStatefulWidget {
  const RecipesScreen({super.key});

  @override
  ConsumerState<RecipesScreen> createState() => _RecipesScreenState();
}

class _Recipe {
  final String id;
  final String title;
  final String description;
  final int totalMinutes;
  final int servings;
  final String? imageUrl;

  /// Whether housemates can actually see this recipe.
  final bool isSharedWithHousehold;
  final DateTime updatedAt;
  final String author;
  final double ratingValue;
  final int ratingCount;
  final String sourceUrl;
  final String videoUrl;
  final String nutritionJson;
  final String equipmentJson;
  final List<String> tags;

  /// The household the recipe is shared with, and the server's count of its
  /// cooks (plans/064), for [HouseholdCooks.tallyOf].
  final String? groupId;
  final int? cookCount;
  final DateTime? lastCookedAt;

  const _Recipe({
    required this.id,
    required this.title,
    required this.description,
    required this.totalMinutes,
    required this.servings,
    this.imageUrl,
    required this.isSharedWithHousehold,
    required this.updatedAt,
    this.author = '',
    this.ratingValue = 0,
    this.ratingCount = 0,
    this.sourceUrl = '',
    this.videoUrl = '',
    this.nutritionJson = '',
    this.equipmentJson = '',
    this.tags = const [],
    this.groupId,
    this.cookCount,
    this.lastCookedAt,
  });
}

enum _ViewState { loading, error, empty, loaded }

enum _SortOption { newest, oldest, az, mostCooked }

enum _FilterOption { all, household, private }

class _RecipesScreenState extends ConsumerState<RecipesScreen> with OnScreen {
  static const int _pageLimit = kitchenPage;

  bool _hasHousehold = true;
  _ViewState _viewState = _ViewState.loading;
  String? _errorMessage;
  String? _loadMoreErrorMessage;
  final List<_Recipe> _recipes = <_Recipe>[];
  final List<RecipeCollection> _collections = <RecipeCollection>[];
  final ScrollController _scrollController = ScrollController();
  bool _isLoadingMore = false;
  bool _hasMore = true;

  /// Recipes the server has sent so far, where the next page starts. Not
  /// [_recipes]' length: that adds recipes made here and drops ones deleted
  /// here that the server has not heard of yet.
  int _serverOffset = 0;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  /// What the server (offline, the saved recipes) answered for
  /// [_searchedFor]: recipes found by what is in them, an ingredient or a
  /// tag, and ones further down the library than the loaded pages.
  List<_Recipe> _searchResults = const [];
  String _searchedFor = '';
  Timer? _searchDebounce;
  int _searchSeq = 0;

  /// How long typing rests before the server is asked.
  static const _searchSettle = Duration(milliseconds: 350);
  _FilterOption _filter = _FilterOption.all;

  /// Tags offered by the server, most-used first, and the subset the user has
  /// selected. Selection is ANDed and filters server-side, so it narrows the
  /// whole library, not just the loaded pages.
  List<RecipeTagCount> _availableTags = const [];
  final Set<String> _selectedTags = <String>{};

  /// Discards responses that arrive after a newer recipes request started.
  int _recipesRequestSeq = 0;
  _SortOption _sort = _SortOption.newest;
  String? _groupId;

  /// The household's cooks, for "Most cooked" and favourites; set each build.
  HouseholdCooks _cooks = HouseholdCooks.empty;

  bool _tabLoadStarted = false;
  bool _householdChangedWhileHidden = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    final ahead = ref
        .read(tabsAheadProvider)
        .takeKitchen(ref.read(currentGroupIdProvider));
    if (ahead != null) {
      _groupId = ahead.groupId;
      _recipes.addAll(ahead.recipes.map(_fromApi));
      _collections.addAll(ahead.collections);
      _availableTags = ahead.tags;
      _viewState = _recipes.isEmpty ? _ViewState.empty : _ViewState.loaded;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _activateTabIfNeeded());
    _liveSub = ref.read(sseServiceProvider).events.listen((event) {
      if (!_tabLoadStarted || event.groupId != _groupId) return;
      if (event.isResync ||
          event.type.startsWith('recipe:') && event.type != 'recipe:cooked') {
        _live.schedule(0);
      }
    });
  }

  StreamSubscription<SseEvent>? _liveSub;
  late final CoalescedRefresh<int> _live = CoalescedRefresh((_) => _catchUp());

  /// A housemate shared, changed or removed a recipe: the newest page is read
  /// again and laid over what is shown, which keeps its place.
  Future<void> _catchUp() async {
    final groupId = _groupId;
    if (!mounted || groupId == null) return;
    if (_viewState != _ViewState.loaded && _viewState != _ViewState.empty) {
      return;
    }
    final asked = _recipesRequestSeq;
    final repo = await ref.read(recipeRepositoryProvider.future);
    final page = await repo.loadRecipesPage(
      limit: _pageLimit,
      groupId: groupId,
      tags: _selectedTags.toList(),
    );
    if (!mounted || page.fromCache || groupId != _groupId) return;
    if (asked != _recipesRequestSeq) return;
    final fresh = page.recipes.map(_fromApi).toList();
    final ids = {for (final r in fresh) r.id};
    // Past the first page a recipe that is missing may only be further down.
    final older = page.hasMore
        ? _recipes.skip(_pageLimit).where((r) => !ids.contains(r.id)).toList()
        : const <_Recipe>[];
    setState(() {
      _recipes
        ..clear()
        ..addAll(fresh)
        ..addAll(older);
      if (older.isEmpty) {
        _serverOffset = page.serverCount;
        _hasMore = page.hasMore;
      }
      _viewState = _recipes.isEmpty && _selectedTags.isEmpty
          ? _ViewState.empty
          : _ViewState.loaded;
    });
  }

  @override
  void cameOnScreen() {
    if (!_householdChangedWhileHidden) return;
    _householdChangedWhileHidden = false;
    _loadKitchen();
  }

  void _activateTabIfNeeded() {
    if (_tabLoadStarted || !mounted) return;
    final insideShell =
        context.findAncestorWidgetOfExactType<BottomNavScaffold>() != null;
    if (insideShell && !shouldActivateShellTab(ref, kitchenShellTabIndex)) {
      return;
    }
    _tabLoadStarted = true;
    _loadKitchen();
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    _searchDebounce?.cancel();
    unawaited(_liveSub?.cancel());
    _live.cancel();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients || _isLoadingMore || !_hasMore) {
      return;
    }

    if (_scrollController.position.extentAfter < 400) {
      _loadMoreRecipes();
    }
  }

  /// From this many recipes on, the kitchen shows search, filters and tags
  /// (and keeps them while any of them narrows the list).
  static const int _findingToolsFrom = 7;

  bool get _needsFindingTools =>
      _recipes.length >= _findingToolsFrom || _hasActiveFilters;

  bool get _hasActiveFilters =>
      _filter != _FilterOption.all ||
      _selectedTags.isNotEmpty ||
      _searchQuery.trim().isNotEmpty;

  Future<void> _onAddRecipe() async {
    MomentDirector.of(context).touch();
    final created = await context.pushNamed<bool>('recipeCreate');
    if (created == true) {
      await _loadKitchen();
    }
  }

  Future<void> _openRecipeDetail(_Recipe recipe) async {
    MomentDirector.of(context).touch();
    final changed = await context.pushNamed<bool>(
      'recipeDetail',
      pathParameters: {'recipeId': recipe.id},
    );
    if (changed == true && mounted) {
      await _loadKitchen();
    }
  }

  Future<void> _openCookbooks() async {
    MomentDirector.of(context).touch();
    await context.pushNamed('cookbooks');
    // Cookbooks may have been created or deleted; the tile count should not
    // lag behind what the user just did.
    if (mounted) await _reloadCollections();
  }

  Future<void> _openMealPlan() async {
    MomentDirector.of(context).touch();
    final groupId = await _resolveGroupId();
    if (!mounted || groupId == null) return;
    await context.pushNamed('mealPlan');
    if (mounted) ref.invalidate(weekMealPlansSummaryProvider(groupId));
  }

  // The loaded recipes filter at each keystroke with no wait; once typing
  // rests, the server's answer adds what they cannot show (a recipe further
  // down the library, one found by an ingredient).
  void _onSearchChanged(String value) {
    setState(() => _searchQuery = value.trim().isEmpty ? '' : value);
    _searchDebounce?.cancel();
    if (_searchQuery.isEmpty) return;
    _searchDebounce = Timer(_searchSettle, () => unawaited(_search()));
  }

  Future<void> _search() async {
    final query = _searchQuery.trim();
    if (query.isEmpty) return;
    final seq = ++_searchSeq;
    try {
      final repo = await ref.read(recipeRepositoryProvider.future);
      // Offline the repository answers from the saved recipes, ingredients
      // included where their page was opened before.
      final page = await repo.loadRecipesPage(
        limit: _pageLimit,
        offset: 0,
        groupId: _groupId,
        tags: _selectedTags.toList(),
        search: query,
      );
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _searchResults = page.recipes.map(_fromApi).toList();
        _searchedFor = query;
      });
    } catch (_) {
      // The loaded recipes still filter; the search is only wider.
    }
  }

  List<_Recipe> get _filteredRecipes {
    final q = _searchQuery.trim().toLowerCase();
    final found = q.isNotEmpty && _searchedFor.toLowerCase() == q
        ? {for (final r in _searchResults) r.id: r}
        : const <String, _Recipe>{};
    var result = [
      ..._recipes.where((r) => !found.containsKey(r.id)),
      ...found.values,
    ];

    if (_filter != _FilterOption.all) {
      final wanted = _filter == _FilterOption.household;
      result = result.where((r) => r.isSharedWithHousehold == wanted).toList();
    }

    if (_selectedTags.isNotEmpty) {
      // Exact and ANDed, matching the server's `tags @>` semantics so rows
      // still in flight from an older query filter the same way the server
      // filters the new one.
      result =
          result.where((r) => _selectedTags.every(r.tags.contains)).toList();
    }

    if (q.isNotEmpty) {
      result = result
          .where((r) =>
              found.containsKey(r.id) ||
              r.title.toLowerCase().contains(q) ||
              r.description.toLowerCase().contains(q) ||
              r.tags.any((tag) => tag.toLowerCase().contains(q)))
          .toList();
    }

    final tallies = _sort == _SortOption.mostCooked
        ? {for (final r in result) r.id: _tally(r)}
        : const <String, CookTally>{};
    int byCooks(_Recipe a, _Recipe b) {
      final ta = tallies[a.id]!, tb = tallies[b.id]!;
      final byCount = tb.count.compareTo(ta.count);
      if (byCount != 0) return byCount;
      final la = ta.last, lb = tb.last;
      if (la != null && lb != null && la != lb) return lb.compareTo(la);
      return b.updatedAt.compareTo(a.updatedAt);
    }

    result.sort((a, b) {
      return switch (_sort) {
        _SortOption.newest => b.updatedAt.compareTo(a.updatedAt),
        _SortOption.oldest => a.updatedAt.compareTo(b.updatedAt),
        _SortOption.az => a.title.toLowerCase().compareTo(
              b.title.toLowerCase(),
            ),
        _SortOption.mostCooked => byCooks(a, b),
      };
    });

    return result;
  }

  Future<void> _loadKitchen() async {
    final l10n = AppLocalizations.of(context)!;
    // Pulling to refresh keeps the page; a first load, a retry or another
    // household shows the skeleton.
    final keeps =
        (_viewState == _ViewState.loaded || _viewState == _ViewState.empty) &&
            ref.read(currentGroupIdProvider) == _groupId;
    setState(() {
      if (!keeps) _viewState = _ViewState.loading;
      _errorMessage = null;
      _loadMoreErrorMessage = null;
      _hasMore = true;
    });

    final groupId = await _resolveGroupId();
    if (groupId != null) {
      ref.invalidate(weekMealPlansSummaryProvider(groupId));
    }

    try {
      final service = await ref.read(recipeServiceProviderAsync.future);
      final repo = await ref.read(recipeRepositoryProvider.future);

      // Paint the kitchen from the cache before asking the server, so a
      // visit never waits a round trip for recipes already on the device.
      final cached = await repo.cachedRecipesPage(
        groupId: groupId,
        tags: _selectedTags.toList(),
      );
      final prefs = await SharedPreferences.getInstance();
      final emptyKey = kitchenEmptyPref(groupId);
      if (!mounted) return;
      if (cached != null && cached.recipes.isNotEmpty) {
        setState(() {
          _recipes
            ..clear()
            ..addAll(cached.recipes.map(_fromApi));
          _hasMore = false;
          _viewState = _ViewState.loaded;
        });
      } else if (_selectedTags.isEmpty && (prefs.getBool(emptyKey) ?? false)) {
        // Nothing cached because the kitchen was empty when last fetched:
        // say so now rather than show a skeleton for an empty answer.
        setState(() => _viewState = _ViewState.empty);
      }

      // The page, the cookbooks and the tags need nothing of each other.
      final collections = _reloadCollections(service: service);
      final tagsAnswer = _askTags(service, groupId);

      try {
        _recipesRequestSeq++;
        // Passing the household widens the list beyond the user's own recipes
        // to everything shared with it. The repository adds recipes made
        // offline and answers from the cache when the server is unreachable.
        final page = await repo.loadRecipesPage(
          limit: _pageLimit,
          offset: 0,
          groupId: groupId,
          tags: _selectedTags.toList(),
        );
        if (_selectedTags.isEmpty && !page.fromCache) {
          unawaited(prefs.setBool(emptyKey, page.recipes.isEmpty));
        }
        if (!mounted) return;
        setState(() {
          _recipes
            ..clear()
            ..addAll(page.recipes.map(_fromApi));
          _serverOffset = page.serverCount;
          _hasMore = page.hasMore;
          // With a tag filter active an empty page means "no matches", not an
          // empty kitchen; the loaded body renders that with a way out.
          _viewState = _recipes.isEmpty && _selectedTags.isEmpty
              ? _ViewState.empty
              : _ViewState.loaded;
        });
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _errorMessage = l10n.recipeFailedLoad;
          _viewState = _ViewState.error;
        });
      }
      if (_searchQuery.isNotEmpty) unawaited(_search());

      await collections;
      final tags = await tagsAnswer;
      if (!mounted) return;
      if (tags != null) {
        setState(() {
          _availableTags = tags;
          // Drop any selection the new tag set no longer offers, or the bar
          // would filter by a tag the user can no longer see or clear.
          _selectedTags
              .removeWhere((t) => !tags.any((available) => available.tag == t));
        });
      } else if (_availableTags.isEmpty) {
        // The tag bar is an enhancement; the list works without it. Offline,
        // count the tags of what is on screen so filtering still works.
        setState(() => _availableTags = _localTagCounts());
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = l10n.recipeFailedLoad;
        _viewState = _ViewState.error;
      });
    }
  }

  /// The household's tags, or null when the server did not say.
  Future<List<RecipeTagCount>?> _askTags(
      RecipeService service, String? groupId) async {
    try {
      return await service.listRecipeTags(groupId: groupId);
    } catch (_) {
      return null;
    }
  }

  /// Tag counts over the loaded recipes, most used first — the offline
  /// stand-in for the server's tag listing.
  List<RecipeTagCount> _localTagCounts() {
    final counts = <String, int>{};
    for (final r in _recipes) {
      for (final tag in r.tags) {
        counts[tag] = (counts[tag] ?? 0) + 1;
      }
    }
    final entries = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return [
      for (final e in entries.take(30))
        RecipeTagCount(tag: e.key, count: e.value),
    ];
  }

  Future<void> _reloadCollections({RecipeService? service}) async {
    try {
      // Cookbooks made or changed offline are laid over the server's list.
      final repo = await ref.read(recipeRepositoryProvider.future);
      final collections = await repo.loadCollections(
        limit: 50,
        groupId: _groupId,
      );
      if (!mounted) return;
      setState(() {
        _collections
          ..clear()
          ..addAll(collections);
      });
    } catch (_) {
      // Cookbook support is optional.
    }
  }

  _Recipe _fromApi(Recipe api) => _Recipe(
        id: api.id,
        title: api.title,
        description: api.description,
        totalMinutes: api.totalMinutes,
        servings: api.servings,
        imageUrl: api.imageUrl,
        isSharedWithHousehold: api.isSharedWithHousehold,
        updatedAt: api.updatedAt,
        author: api.author,
        ratingValue: api.ratingValue,
        ratingCount: api.ratingCount,
        sourceUrl: api.sourceUrl,
        videoUrl: api.videoUrl,
        nutritionJson: api.nutritionJson,
        equipmentJson: api.equipmentJson,
        // All of them, not a prefix: the tag filter matches against these, and
        // the card already caps how many it draws.
        tags: api.tags,
        groupId: api.groupId,
        cookCount: api.cookCount,
        lastCookedAt: api.lastCookedAt,
      );

  CookTally _tally(_Recipe r) => _cooks.tallyOf(
        r.id,
        recipeGroupId: r.groupId,
        serverCount: r.cookCount,
        serverLast: r.lastCookedAt,
      );

  Future<void> _loadMoreRecipes() async {
    if (_isLoadingMore || !_hasMore || _viewState != _ViewState.loaded) {
      return;
    }

    final l10n = AppLocalizations.of(context)!;

    setState(() {
      _isLoadingMore = true;
      _loadMoreErrorMessage = null;
    });

    try {
      final repo = await ref.read(recipeRepositoryProvider.future);
      // Same scope and tag filter as the first page, or page two would
      // silently mix in rows the bar says are filtered out.
      final page = await repo.loadRecipesPage(
        limit: _pageLimit,
        offset: _serverOffset,
        groupId: _groupId,
        tags: _selectedTags.toList(),
      );
      if (!mounted) return;
      setState(() {
        // Offline-created recipes sit on page one, so a later page can
        // repeat a row the first one already shows.
        final seen = _recipes.map((r) => r.id).toSet();
        _recipes.addAll(
            page.recipes.where((r) => !seen.contains(r.id)).map(_fromApi));
        _serverOffset += page.serverCount;
        _hasMore = page.hasMore;
        _isLoadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadMoreErrorMessage = l10n.recipeFailedMore;
        _isLoadingMore = false;
      });
    }
  }

  Future<String?> _resolveGroupId() async {
    try {
      final groups = await ref.read(cachedGroupsProvider.future);
      final groupId = resolveActiveGroupId(
        groups,
        ref.read(currentGroupIdProvider),
      );
      if (!mounted) return null;
      final valid = isValidGroupId(groupId) ? groupId : null;
      setState(() {
        _hasHousehold = groups.isNotEmpty;
        _groupId = valid;
      });
      return valid;
    } catch (_) {
      if (mounted) {
        setState(() => _hasHousehold = true);
      }
      return null;
    }
  }

  void _toggleTag(String tag) {
    setState(() {
      if (!_selectedTags.remove(tag)) {
        _selectedTags.add(tag);
      }
    });
    unawaited(_reloadRecipes());
    if (_searchQuery.isNotEmpty) unawaited(_search());
  }

  /// Refetches page one for the current tag selection, without the full-screen
  /// skeleton of [_loadKitchen]: the already-loaded rows stay up (locally
  /// filtered the same way) until the server answers.
  Future<void> _reloadRecipes() async {
    final l10n = AppLocalizations.of(context)!;
    final seq = ++_recipesRequestSeq;
    try {
      final repo = await ref.read(recipeRepositoryProvider.future);
      final page = await repo.loadRecipesPage(
        limit: _pageLimit,
        offset: 0,
        groupId: _groupId,
        tags: _selectedTags.toList(),
      );
      if (!mounted || seq != _recipesRequestSeq) return;
      setState(() {
        _recipes
          ..clear()
          ..addAll(page.recipes.map(_fromApi));
        _serverOffset = page.serverCount;
        _hasMore = page.hasMore;
        _loadMoreErrorMessage = null;
        _viewState = _recipes.isEmpty && _selectedTags.isEmpty
            ? _ViewState.empty
            : _ViewState.loaded;
      });
    } catch (_) {
      if (!mounted || seq != _recipesRequestSeq) return;
      setState(() => _loadMoreErrorMessage = l10n.recipeFailedLoad);
    }
  }

  void _resetFilters() {
    FocusScope.of(context).unfocus();
    final hadTags = _selectedTags.isNotEmpty;
    setState(() {
      _filter = _FilterOption.all;
      _selectedTags.clear();
      _searchQuery = '';
      _searchController.clear();
      _searchResults = const [];
      _searchedFor = '';
    });
    _searchDebounce?.cancel();
    _searchSeq++;
    // Tags filtered server-side, so clearing them needs the wide list back.
    if (hadTags) unawaited(_reloadRecipes());
  }

  Future<void> _pickSort() async {
    final l10n = AppLocalizations.of(context)!;
    final picked = await showAppBottomSheet<_SortOption>(
      context: context,
      title: l10n.recipeSortLabel,
      body: _SortPicker(current: _sort),
    );
    if (picked != null && mounted) {
      setState(() => _sort = picked);
    }
  }

  String _sortLabel(AppLocalizations l10n, _SortOption option) =>
      switch (option) {
        _SortOption.newest => l10n.recipeSortNewest,
        _SortOption.oldest => l10n.recipeSortOldest,
        _SortOption.az => l10n.recipeSortAZ,
        _SortOption.mostCooked => l10n.recipeSortMostCooked,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final groupId = _groupId;
    _cooks = groupId == null
        ? HouseholdCooks.empty
        : ref.watch(householdCooksProvider(groupId)).valueOrNull ??
            HouseholdCooks.empty;
    ref.listen(shellVisitedTabsProvider, (previous, next) {
      _activateTabIfNeeded();
    });
    // A household switch reloads this tab now only while it is on screen;
    // a hidden tab reloads when it is shown again ([cameOnScreen]).
    ref.listen<String?>(currentGroupIdProvider, (previous, next) {
      if (previous == next || !_tabLoadStarted) return;
      if (onScreen) {
        _loadKitchen();
      } else {
        _householdChangedWhileHidden = true;
      }
    });
    // The first-visit line (D-79) while the kitchen has no recipe yet.
    final introScope = groupId == null || !_hasHousehold
        ? null
        : (tab: TabIntro.kitchen, groupId: groupId);
    final showIntro = watchTabIntro(
      ref,
      introScope,
      areaEmpty: switch (_viewState) {
        _ViewState.empty => true,
        _ViewState.loaded => _recipes.isNotEmpty ? false : null,
        _ => null,
      },
    );
    return Scaffold(
      appBar: MitlistAppBar(
        centerTitle: false,
        showHousehold: true,
        title: Text(
          l10n.recipeAppBarTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: _buildBody(intro: showIntro ? introScope : null),
      // The no-household and empty-kitchen states carry their own button; one
      // primary action per screen.
      floatingActionButton: !_hasHousehold || _viewState == _ViewState.empty
          ? null
          : AppButton(
              size: AppButtonSize.lg,
              icon: const AppIcon(name: 'plus'),
              text: l10n.recipeAddRecipe,
              onPressed: _onAddRecipe,
              tooltip: l10n.recipeAddRecipe,
            ),
    );
  }

  Widget _buildBody({TabIntroScope? intro}) {
    final l10n = AppLocalizations.of(context)!;
    if (!_hasHousehold) {
      return Center(
        child: AppEmptyState(
          title: l10n.commonNoHousehold,
          description: l10n.commonCreateJoinHousehold,
          action: AppButton(
            text: l10n.commonGoToHouseholds,
            onPressed: () => context.goNamed('groupsList'),
          ),
        ),
      );
    }
    switch (_viewState) {
      case _ViewState.loading:
        return const _LoadingListBody();
      case _ViewState.error:
        return _buildErrorState();
      case _ViewState.empty:
        return _buildEmptyState(intro: intro);
      case _ViewState.loaded:
        return _buildLoadedBody();
    }
  }

  Widget _buildLoadedBody() {
    final visible = _filteredRecipes;
    // Patina (plan 072): how often each was cooked here, and the one the
    // house cooks most.
    final cooked = {for (final r in _recipes) r.id: _tally(r).count};
    final favouriteId = houseFavourite(cooked);
    final footerCount = _isLoadingMore || _loadMoreErrorMessage != null ? 1 : 0;

    return RefreshIndicator(
      color: Theme.of(context).colorScheme.primary,
      onRefresh: _loadKitchen,
      child: CustomScrollView(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                MitlistSpacing.md,
                MitlistSpacing.md,
                MitlistSpacing.md,
                MitlistSpacing.sm,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _QuickActions(
                    collectionCount: _collections.length,
                    showCookbooks:
                        _needsFindingTools || _collections.isNotEmpty,
                    groupId: _groupId,
                    onCookbooks: _openCookbooks,
                    onMealPlan: _openMealPlan,
                  ),
                  // Search, filters and tags arrive once there are enough
                  // recipes to look for one; a short kitchen is read at a
                  // glance.
                  if (_needsFindingTools) ...[
                    const SizedBox(height: MitlistSpacing.md),
                    _buildSearchField(),
                    const SizedBox(height: MitlistSpacing.sm),
                    _buildFilterRow(),
                    if (_availableTags.isNotEmpty) ...[
                      const SizedBox(height: MitlistSpacing.sm),
                      _buildTagRow(),
                    ],
                  ],
                  // Only a narrowed list needs counting.
                  if (visible.length != _recipes.length) ...[
                    const SizedBox(height: MitlistSpacing.md),
                    _buildCountLine(visible.length),
                  ],
                  const SizedBox(height: MitlistSpacing.sm),
                ],
              ),
            ),
          ),
          if (_loadMoreErrorMessage != null && visible.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  MitlistSpacing.md,
                  0,
                  MitlistSpacing.md,
                  MitlistSpacing.sm,
                ),
                child: AppAlert(
                  type: AppAlertType.error,
                  message: _loadMoreErrorMessage!,
                ),
              ),
            ),
          if (visible.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: _buildNoMatchState(),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                MitlistSpacing.md,
                0,
                MitlistSpacing.md,
                // Room for the floating "Add recipe" button.
                MitlistSpacing.xxl + MitlistSpacing.xl,
              ),
              sliver: SliverList.separated(
                itemCount: visible.length + footerCount,
                separatorBuilder: (_, __) => const SizedBox.shrink(),
                itemBuilder: (context, index) {
                  if (index >= visible.length) {
                    return _buildLoadMoreFooter();
                  }
                  final recipe = visible[index];
                  return ListEntrance(
                    index: index,
                    child: _RecipeCard(
                      recipe: recipe,
                      favourite: _cooks.isFavourite(recipe.id),
                      wear: patinaLevel(
                          cooked[recipe.id] ?? _tally(recipe).count),
                      houseFavourite: recipe.id == favouriteId,
                      cookCount: _sort == _SortOption.mostCooked
                          ? _tally(recipe).count
                          : 0,
                      onTap: () => _openRecipeDetail(recipe),
                      onAddToList: () => RecipeAddToListSheet.show(
                        context,
                        recipeId: recipe.id,
                        recipeTitle: recipe.title,
                        recipeServings: recipe.servings,
                      ),
                    ),
                  );
                },
              ),
            ),
          SliverToBoxAdapter(
            child: SizedBox(height: MitlistSpacing.fabClearanceOf(context)),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchField() {
    final l10n = AppLocalizations.of(context)!;
    return AppInput(
      controller: _searchController,
      focusNode: _searchFocus,
      hint: l10n.recipeSearchHint,
      prefixIcon: const AppIcon(name: 'magnifyingGlass'),
      clearable: true,
      textInputAction: TextInputAction.search,
      onChanged: _onSearchChanged,
    );
  }

  /// Scope chips (all / shared / private) and the sort chip share a row: they
  /// are the two controls that change *which* recipes are listed and in what
  /// order, so they belong together and next to the list they act on.
  Widget _buildFilterRow() {
    final l10n = AppLocalizations.of(context)!;
    // Shared and Private only filter when the kitchen holds both kinds;
    // with every recipe shared they were three chips that changed nothing.
    final shared = _recipes.where((r) => r.isSharedWithHousehold).length;
    final mixed = shared > 0 && shared < _recipes.length;
    final filters = <_FilterOption, String>{
      if (mixed || _filter != _FilterOption.all) ...{
        _FilterOption.all: l10n.recipeFilterAll,
        _FilterOption.household: l10n.recipeFilterShared,
        _FilterOption.private: l10n.recipeFilterPrivate,
      },
    };

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          for (final entry in filters.entries) ...[
            AppChip(
              label: entry.value,
              selected: _filter == entry.key,
              onSelected: (_) => setState(() => _filter = entry.key),
            ),
            const SizedBox(width: MitlistSpacing.sm),
          ],
          AppChip(
            label: l10n.recipeSortChip(_sortLabel(l10n, _sort)),
            leading: const AppIcon(name: 'tune'),
            selected: false,
            onSelected: (_) => _pickSort(),
          ),
          if (_hasActiveFilters) ...[
            const SizedBox(width: MitlistSpacing.sm),
            AppChip(
              label: l10n.recipeFiltersClear,
              leading: const AppIcon(name: 'xMark'),
              selected: false,
              onSelected: (_) => _resetFilters(),
            ),
          ],
        ],
      ),
    );
  }

  /// The tag filter: one horizontally scrolling line, never taller than a
  /// single chip row.
  ///
  /// Tags come from the server across the whole library, not just the loaded
  /// page, so "Desserts" finds every dessert rather than the ones that happen
  /// to be in the first 50 rows. The scraper already fills these from
  /// schema.org recipeCategory/recipeCuisine/keywords, so most clipped recipes
  /// arrive pre-tagged.
  Widget _buildTagRow() {
    // Selected tags lead the line so an active filter always has its chip in
    // reach to turn off; the rest keep the server's most-used-first order.
    final ordered = <RecipeTagCount>[
      ..._availableTags.where((t) => _selectedTags.contains(t.tag)),
      ..._availableTags.where((t) => !_selectedTags.contains(t.tag)),
    ];

    final colorScheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          // A muted tag glyph marks this row as the tag filter, so it doesn't
          // read as a second copy of the scope chips above it.
          AppIcon(
            name: 'tagOutline',
            size: MitlistSpacing.space4,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: MitlistSpacing.sm),
          for (var i = 0; i < ordered.length; i++) ...[
            if (i > 0) const SizedBox(width: MitlistSpacing.sm),
            if (_selectedTags.contains(ordered[i].tag))
              // Active tags carry an × so it's obvious a tap removes them.
              AppChip(
                label: '${ordered[i].tag} · ${ordered[i].count}',
                leading: const AppIcon(name: 'xMark'),
                selected: true,
                onSelected: (_) => _toggleTag(ordered[i].tag),
              )
            else
              AppChip(
                label: '${ordered[i].tag} · ${ordered[i].count}',
                selected: false,
                onSelected: (_) => _toggleTag(ordered[i].tag),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildCountLine(int visibleCount) {
    final l10n = AppLocalizations.of(context)!;
    return Text(
      l10n.recipeCountLabel(visibleCount, _recipes.length),
      style: Theme.of(context).textTheme.titleSmall,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  Widget _buildLoadMoreFooter() {
    if (_loadMoreErrorMessage != null) {
      return _LoadMoreErrorTile(
        message: _loadMoreErrorMessage!,
        onRetry: _loadMoreRecipes,
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.md),
      child: Center(
        child: SizedBox(
          width: MitlistSpacing.lg,
          height: MitlistSpacing.lg,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      ),
    );
  }

  Widget _buildErrorState() {
    final l10n = AppLocalizations.of(context)!;
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      child: LoadErrorState(
        title: l10n.commonSomethingWentWrong,
        message: _errorMessage,
        onRetry: _loadKitchen,
      ),
    );
  }

  Widget _buildEmptyState({TabIntroScope? intro}) {
    final l10n = AppLocalizations.of(context)!;
    final groupId = _groupId;
    final weekPlanned = isValidGroupId(groupId) &&
        (ref
                .watch(weekMealPlansSummaryProvider(groupId!))
                .valueOrNull
                ?.isNotEmpty ??
            false);
    final addRecipe = AppButton(
      text: l10n.recipeAddRecipe,
      icon: const AppIcon(name: 'plus'),
      onPressed: _onAddRecipe,
    );
    if (intro != null && !weekPlanned) {
      // The line says what the empty state would, so it takes its place.
      return RefreshIndicator(
        color: Theme.of(context).colorScheme.primary,
        onRefresh: _loadKitchen,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            TabIntroLine(
              key: const ValueKey('kitchen-tab-intro'),
              text: l10n.tabIntroKitchen,
              onDismiss: () => unawaited(markTabIntroDone(ref, intro)),
              action: AppButton(
                text: l10n.recipeAddRecipe,
                variant: AppButtonVariant.outline,
                size: AppButtonSize.sm,
                icon: AppIcon(
                  name: 'plus',
                  size: 16,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
                onPressed: _onAddRecipe,
              ),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      color: Theme.of(context).colorScheme.primary,
      onRefresh: _loadKitchen,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          return SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Padding(
                padding: const EdgeInsets.all(MitlistSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // No cookbook or meal-plan tiles before the first recipe:
                    // they only lead to another empty screen. A week with
                    // meals in it (eating out, leftovers, a recipe since
                    // deleted) keeps its way in.
                    if (weekPlanned) ...[
                      _QuickActions(
                        collectionCount: _collections.length,
                        showCookbooks: _collections.isNotEmpty,
                        groupId: _groupId,
                        onCookbooks: _openCookbooks,
                        onMealPlan: _openMealPlan,
                      ),
                      const SizedBox(height: MitlistSpacing.md),
                    ],
                    AppEmptyState(
                      title: l10n.recipeBuildKitchen,
                      description: l10n.recipeBuildKitchenDesc,
                      action: addRecipe,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildNoMatchState() {
    final l10n = AppLocalizations.of(context)!;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(MitlistSpacing.md),
        child: AppEmptyState(
          paddingPreset: AppEmptyStatePadding.md,
          title: l10n.recipeNoMatchTitle,
          description: l10n.recipeNoMatchDesc,
          action: AppButton(
            text: l10n.recipeShowAllRecipes,
            variant: AppButtonVariant.outline,
            onPressed: _resetFilters,
          ),
        ),
      ),
    );
  }
}

/// Sort options as a picker sheet rather than an overflow menu: the choice is
/// a view control and belongs where the view is, not behind three dots.
class _SortPicker extends StatelessWidget {
  final _SortOption current;

  const _SortPicker({required this.current});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final options = <(_SortOption, String)>[
      (_SortOption.newest, l10n.recipeSortNewest),
      (_SortOption.oldest, l10n.recipeSortOldest),
      (_SortOption.az, l10n.recipeSortAZ),
      (_SortOption.mostCooked, l10n.recipeSortMostCooked),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (option, label) in options)
          Padding(
            padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
            child: AppCard(
              variant: AppCardVariant.outlined,
              padding: AppCardPadding.md,
              interactive: true,
              onTap: () => Navigator.of(context).pop(option),
              selected: option == current,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontWeight: option == current
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (option == current)
                    AppIcon(
                        name: 'check',
                        color: MitlistTones.of(context).primaryText),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// The two places the kitchen leads to besides a recipe. Tiles, not icon
/// buttons: cookbooks and the meal plan were the two most-missed features when
/// they hid behind an unlabelled grid icon.
class _QuickActions extends ConsumerWidget {
  final int collectionCount;

  /// Cookbooks sort a kitchen that has grown; before that the tile only
  /// leads to an empty page.
  final bool showCookbooks;
  final String? groupId;
  final VoidCallback onCookbooks;
  final VoidCallback onMealPlan;

  const _QuickActions({
    required this.collectionCount,
    required this.showCookbooks,
    required this.groupId,
    required this.onCookbooks,
    required this.onMealPlan,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final mealPlansAsync = isValidGroupId(groupId)
        ? ref.watch(weekMealPlansSummaryProvider(groupId!))
        : null;
    final mealCount = mealPlansAsync?.whenOrNull(
          data: (plans) => plans.length,
        ) ??
        0;

    return Row(
      children: [
        if (showCookbooks) ...[
          Expanded(
            child: _QuickActionTile(
              icon: 'squares2x2',
              title: l10n.recipeQuickCookbooks,
              subtitle: l10n.recipeQuickCookbooksDesc(collectionCount),
              onTap: onCookbooks,
            ),
          ),
          const SizedBox(width: MitlistSpacing.sm),
        ],
        Expanded(
          child: _QuickActionTile(
            icon: 'calendarDays',
            title: l10n.recipeQuickMealPlan,
            subtitle: l10n.recipeQuickMealPlanDesc(mealCount),
            onTap: groupId == null ? null : onMealPlan,
          ),
        ),
      ],
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  final String icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  const _QuickActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return AppCard(
      variant: AppCardVariant.outlined,
      padding: AppCardPadding.md,
      interactive: onTap != null,
      animated: true,
      onTap: onTap,
      child: Row(
        children: [
          AppIcon(
              name: icon,
              size: 22,
              color: MitlistTones.of(context).primaryText),
          const SizedBox(width: MitlistSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LoadingListBody extends StatelessWidget {
  const _LoadingListBody();

  @override
  Widget build(BuildContext context) {
    // The shape of the recipe rows it stands in for.
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(MitlistSpacing.md),
      itemCount: 8,
      itemBuilder: (_, __) => const Padding(
        padding: EdgeInsets.symmetric(vertical: MitlistSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            AppSkeleton(width: 200, height: MitlistSpacing.space5),
            SizedBox(height: MitlistSpacing.xs),
            AppSkeleton(width: 140, height: MitlistSpacing.space4),
          ],
        ),
      ),
    );
  }
}

class _RecipeCard extends StatelessWidget {
  final _Recipe recipe;
  final VoidCallback? onTap;
  final VoidCallback? onAddToList;

  /// Cooked often lately (plans/064): said first, in words.
  final bool favourite;

  /// How often it was cooked, said when the kitchen is sorted by it; 0 says
  /// nothing.
  final int cookCount;

  /// The row's wear (plan 072 patina): 0 new, 1 used, 2 well used.
  final int wear;

  /// The one the house cooks most: underlined twice, like the most cooked.
  final bool houseFavourite;

  const _RecipeCard({
    required this.recipe,
    this.onTap,
    this.onAddToList,
    this.favourite = false,
    this.cookCount = 0,
    this.wear = 0,
    this.houseFavourite = false,
  });

  static const double _thumb = MitlistSpacing.space14;

  /// A photo when the recipe has one; no grey placeholder box when it has
  /// none, so a kitchen without photos reads as a clean list.
  Widget? _thumbnail(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final hasImage = recipe.imageUrl != null && recipe.imageUrl!.isNotEmpty;
    if (!hasImage) return null;

    return Semantics(
      label: l10n.recipeImageSemantics(recipe.title),
      child: AttachmentImage(
        cacheKey: recipe.imageUrl!,
        url: recipe.imageUrl!,
        width: _thumb,
        height: _thumb,
        fit: BoxFit.cover,
        cacheWidth:
            (_thumb * MediaQuery.devicePixelRatioOf(context) * 1.5).round(),
        placeholder: Container(
          width: _thumb,
          height: _thumb,
          color: colorScheme.surfaceContainerHighest,
        ),
        errorBuilder: (context, error, stackTrace) => Container(
          width: _thumb,
          height: _thumb,
          color: colorScheme.surfaceContainerHighest,
        ),
      ),
    );
  }

  /// Time and servings, then tags; "Only you" only on a private recipe,
  /// since shared is what a household kitchen holds by default.
  String _metaLine(AppLocalizations l10n) {
    final parts = <String>[
      if (favourite) l10n.recipeFavourite,
      if (cookCount > 0) l10n.recipeCookedCount(cookCount),
      if (!recipe.isSharedWithHousehold) l10n.recipeDetailPrivateLabel,
      if (recipe.totalMinutes > 0) l10n.recipeMinLabel(recipe.totalMinutes),
      if (recipe.servings > 0) l10n.recipeServesLabel(recipe.servings),
      if (recipe.ratingValue > 0 && recipe.ratingCount > 0)
        l10n.recipeRatingLabel(
            formatDecimal(recipe.ratingValue, minDecimals: 1, maxDecimals: 1),
            recipe.ratingCount),
    ];
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: colorScheme.onSurfaceVariant);
    final thumbnail = _thumbnail(context);
    final meta = _metaLine(l10n);
    final Widget row = Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
      child: Row(
        children: <Widget>[
          if (thumbnail != null) ...[
            // The title beside it says whose picture it is.
            ExcludeSemantics(child: thumbnail),
            const SizedBox(width: MitlistSpacing.md),
          ],
          Expanded(
            child: TapWords(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  PatinaTitle(
                    recipe.title,
                    // The house favourite is marked like the most cooked.
                    level: houseFavourite ? 2 : wear,
                    seed: patinaSeed(recipe.id),
                    style: theme.textTheme.bodyLarge
                        ?.copyWith(fontWeight: FontWeight.w500),
                  ),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(meta,
                        style: muted,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis),
                  ],
                  if (recipe.tags.isNotEmpty)
                    Text(
                      recipe.tags.join(', '),
                      style: muted,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: l10n.recipeAddToList,
            icon: AppIcon(
              name: 'shoppingCartOutline',
              size: 20,
              color: colorScheme.onSurfaceVariant,
            ),
            onPressed: onAddToList,
          ),
        ],
      ),
    );
    return AppTapAround(ink: true, onTap: onTap, child: row);
  }
}

class _LoadMoreErrorTile extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _LoadMoreErrorTile({
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        AppAlert(
          type: AppAlertType.error,
          message: message,
        ),
        const SizedBox(height: MitlistSpacing.sm),
        AppButton(
          text: l10n.commonRetry,
          onPressed: onRetry,
        ),
      ],
    );
  }
}
