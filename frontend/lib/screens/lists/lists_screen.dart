import 'dart:async';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/scan_config.dart';
import '../../l10n/app_localizations.dart';
import '../../models/list_models.dart';
import '../../models/section_models.dart';
import '../../providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import '../../providers/group_provider.dart';
import '../../providers/section_provider.dart';
import '../../providers/list_provider.dart';
import '../../providers/shopping_presence_provider.dart';
import '../../router.dart' show BottomNavScaffold, currentGroupIdProvider;
import '../../services/group_id_validator.dart';
import '../../sheets/create_list_sheet.dart';
import '../../theme/list_tile_accent.dart';
import '../../theme/spacing.dart';
import '../../utils/loaded_prefs.dart';
import '../../utils/shell_tab_load.dart';
import '../../utils/active_group_context.dart';
import '../../utils/friendly_error.dart';
import '../../moments/moment_director.dart';
import '../../widgets/fitting_title.dart';
import '../../widgets/offline_banner.dart' show ScreenErrorShown;
import '../../widgets/alert.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_tap.dart';
import '../../widgets/app_input.dart';
import '../../widgets/chip.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/empty_state_suggestions.dart';
import '../../widgets/hub/hub_create_actions.dart';
import '../../widgets/list/list_composer_bar.dart'
    show RuneLimitFormatter, kMaxListNameRunes;
import '../../widgets/skeleton.dart';
import '../../widgets/list/shopping_now_line.dart';
import '../../widgets/list_entrance.dart';
import '../../widgets/masonry_flow.dart';
import '../../widgets/member_search.dart' show isBigHousehold;
import '../../widgets/mitlist_app_bar.dart';
import 'list_detail_screen.dart';

import '../../widgets/app_toast.dart';

enum _SortOption { newest, oldest, az, mostItems }

enum _FilterOption { all, shopping, todo, custom }

enum _ListMenuAction {
  shoppingTrip,
  toggleView,
  scanReceipt,
  sortNewest,
  sortOldest,
  sortAz,
  sortMostItems,
}

class ListsScreen extends ConsumerStatefulWidget {
  final String? groupId;
  const ListsScreen({super.key, this.groupId});

  @override
  ConsumerState<ListsScreen> createState() => _ListsScreenState();
}

class _ListsScreenState extends ConsumerState<ListsScreen> {
  static const int _pageLimit = 50;

  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _hasMore = true;

  /// Server-side pagination cursor. Tracked separately from [_lists], which is
  /// fed by the local DB stream and can contain rows the server pages don't
  /// (archived lists, locally cached later pages) — using its length as the
  /// offset skipped or duplicated server pages.
  int _serverOffset = 0;
  String? _error;
  String? _loadMoreError;
  final List<ItemList> _lists = [];

  /// The section chip chosen (plans/064), null for every list.
  String? _sectionId;
  StreamSubscription<List<ItemList>>? _listsSub;
  final ScrollController _scrollController = ScrollController();
  bool _isGrid = true;
  _FilterOption _filter = _FilterOption.all;
  String _searchQuery = '';
  bool _showSearch = false;
  _SortOption _sort = _SortOption.newest;
  bool _hasHousehold = false;
  final TextEditingController _searchController = TextEditingController();

  bool _tabLoadStarted = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    withPrefs((prefs) {
      final savedGrid = prefs.getBool('lists_is_grid');
      final savedFilter = prefs.getInt('lists_filter');
      final savedSort = prefs.getInt('lists_sort');
      if (mounted) {
        setState(() {
          if (savedGrid != null) _isGrid = savedGrid;
          if (savedFilter != null &&
              savedFilter < _FilterOption.values.length) {
            _filter = _FilterOption.values[savedFilter];
          }
          if (savedSort != null && savedSort < _SortOption.values.length) {
            _sort = _SortOption.values[savedSort];
          }
        });
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _activateTabIfNeeded());
  }

  void _activateTabIfNeeded() {
    if (_tabLoadStarted || !mounted) return;
    final insideShell =
        context.findAncestorWidgetOfExactType<BottomNavScaffold>() != null;
    if (insideShell && !shouldActivateShellTab(ref, listsShellTabIndex)) {
      return;
    }
    _tabLoadStarted = true;
    ref.read(grocerySeedProvider);
    _loadLists();
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _listsSub?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ListsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Before the tab has activated nothing is loaded yet; _activateTabIfNeeded
    // will do the (correctly scoped) first load.
    if (oldWidget.groupId != widget.groupId && _tabLoadStarted) {
      _loadLists();
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients || _isLoadingMore || !_hasMore) {
      return;
    }

    if (_scrollController.position.extentAfter < 400) {
      _loadMoreLists();
    }
  }

  Future<String?> _resolveGroupId() async {
    final explicitGroupId = widget.groupId;
    if (isValidGroupId(explicitGroupId)) {
      return explicitGroupId;
    }

    await ref.read(currentGroupIdProvider.notifier).ensureLoaded();
    final groups = await ref.read(cachedGroupsProvider.future);
    final groupId = resolveActiveGroupId(
      groups,
      ref.read(currentGroupIdProvider),
    );
    return isValidGroupId(groupId) ? groupId : null;
  }

  Future<void> _loadLists() async {
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _isLoading = true;
      _error = null;
      _loadMoreError = null;
      _hasMore = true;
    });

    try {
      final repo = await ref.read(listRepositoryProvider.future);
      final effectiveGroupId = await _resolveGroupId();
      if (effectiveGroupId == null) {
        if (!mounted) return;
        setState(() {
          _lists.clear();
          _hasHousehold = false;
          _isLoading = false;
        });
        return;
      }

      // A housemate's new, renamed, archived or deleted list lands live.
      repo.attachSse(ref.read(sseServiceProvider), effectiveGroupId);

      // Subscribe to cached DB stream for instant paint.
      await _listsSub?.cancel();
      _listsSub = repo
          .watchListsByGroup(effectiveGroupId)
          .listen((List<ItemList> data) {
        if (!mounted) return;
        setState(() {
          _lists
            ..clear()
            ..addAll(data);
        });
      });

      final List<ItemList> cached =
          await repo.getListsByGroupOnce(effectiveGroupId);
      if (!mounted) return;
      final hadCache = cached.isNotEmpty;
      setState(() {
        _lists
          ..clear()
          ..addAll(cached);
        _hasHousehold = true;
        // Only show skeleton on true first-load (no cache).
        _isLoading = !hadCache;
        _error = null;
      });

      int fetchedCount = 0;
      try {
        fetchedCount = await repo.refreshLists(
          effectiveGroupId,
          limit: _pageLimit,
          offset: 0,
        );
      } catch (e) {
        // If we have cached content, don't replace it with an error state.
        if (!hadCache && mounted) {
          setState(() {
            _error = l10n.commonFailedToLoad;
          });
        }
      }

      if (mounted) {
        setState(() {
          _serverOffset = fetchedCount;
          _hasMore = fetchedCount == _pageLimit;
          _isLoading = false;
          _error = _lists.isEmpty ? _error : null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = friendlyErrorMessage(e, AppLocalizations.of(context)!);
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _loadMoreLists() async {
    if (_isLoadingMore || !_hasMore || _isLoading) return;

    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _isLoadingMore = true;
      _loadMoreError = null;
    });

    try {
      final repo = await ref.read(listRepositoryProvider.future);
      final effectiveGroupId = await _resolveGroupId();
      if (effectiveGroupId == null) return;
      final fetchedCount = await repo.refreshLists(
        effectiveGroupId,
        limit: _pageLimit,
        offset: _serverOffset,
      );

      if (mounted) {
        setState(() {
          _serverOffset += fetchedCount;
          _hasHousehold = true;
          _hasMore = fetchedCount == _pageLimit;
          _isLoadingMore = false;
          _loadMoreError = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadMoreError = l10n.commonFailedToLoad;
          _isLoadingMore = false;
        });
      }
    }
  }

  // The lists are in memory: filter on the keystroke's frame.
  void _onSearchChanged(String value) {
    setState(() => _searchQuery = value);
  }

  void _clearSearch() {
    FocusScope.of(context).unfocus();
    setState(() {
      _showSearch = false;
      _searchQuery = '';
      _searchController.clear();
    });
  }

  bool get _hasAnyList => _lists.any((l) => !l.isArchived);

  /// The sections the person is in that have lists (plans/064): a chip
  /// each on the bar. None in a household without sections.
  /// The chip bar watches them (in build); filtering only reads.
  List<HouseholdSection> _mySections({bool watch = true}) {
    T get<T>(ProviderListenable<T> p) => watch ? ref.watch(p) : ref.read(p);
    final explicit = widget.groupId;
    final groupId =
        isValidGroupId(explicit) ? explicit : get(currentGroupIdProvider);
    final me = get(currentUserIdProvider).valueOrNull;
    if (groupId == null || me == null) return const [];
    final groups = get(cachedGroupsProvider).valueOrNull ?? const [];
    final count =
        groups.where((g) => g.id == groupId).firstOrNull?.memberCount ?? 0;
    // A small household never asks for sections (plans/064).
    if (!isBigHousehold(count)) return const [];
    final sections =
        get(householdSectionsProvider(groupId)).valueOrNull ?? const [];
    return [
      for (final s in sections)
        if (s.memberIds.contains(me) && s.listIds.isNotEmpty) s,
    ];
  }

  List<ItemList> get _filteredLists {
    var result = List<ItemList>.from(_lists.where((l) => !l.isArchived));

    final sectionId = _sectionId;
    if (sectionId != null) {
      final section =
          _mySections(watch: false).where((s) => s.id == sectionId).firstOrNull;
      if (section != null) {
        final ids = section.listIds.toSet();
        result = result.where((l) => ids.contains(l.id)).toList();
      }
    }

    if (_filter != _FilterOption.all) {
      final wanted = switch (_filter) {
        _FilterOption.shopping => 'shopping',
        _FilterOption.todo => 'todo',
        _FilterOption.custom => 'custom',
        _FilterOption.all => '',
      };
      result = result.where((l) => l.type.toLowerCase() == wanted).toList();
    }

    if (_searchQuery.isNotEmpty) {
      final query = _searchQuery.toLowerCase();
      result = result.where((l) {
        if (l.name.toLowerCase().contains(query)) return true;
        return l.itemPreview.any((p) => p.toLowerCase().contains(query));
      }).toList();
    }

    switch (_sort) {
      case _SortOption.newest:
        result.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        break;
      case _SortOption.oldest:
        result.sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
        break;
      case _SortOption.az:
        result.sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        break;
      case _SortOption.mostItems:
        result.sort(_compareByItemCount);
        break;
    }

    return result;
  }

  int _compareByItemCount(ItemList a, ItemList b) {
    final aCount = a.itemCount;
    final bCount = b.itemCount;
    if (aCount == null && bCount == null) return 0;
    if (aCount == null) return 1;
    if (bCount == null) return -1;
    return bCount.compareTo(aCount);
  }

  String? _filterToListType() => switch (_filter) {
        _FilterOption.shopping => 'shopping',
        _FilterOption.todo => 'todo',
        _FilterOption.custom => 'custom',
        _FilterOption.all => null,
      };

  /// Mirrors [_buildBody]: true while it shows the no-household state or the
  /// no-lists state, both of which carry their own button.
  bool get _showsEmptyState {
    if (_lists.isEmpty && (_isLoading || _error != null)) return false;
    if (!_hasHousehold) return true;
    return _searchQuery.isEmpty && _filteredLists.isEmpty;
  }

  /// A suggestion chip: the create sheet prefilled, then straight into the new
  /// list with the composer focused.
  Future<void> _createSuggestedList(String name, String type) async {
    MomentDirector.of(context).touch();
    await createListAndOpen(
      context,
      initialGroupId: widget.groupId,
      initialName: name,
      initialType: type,
    );
    if (mounted) await _loadLists();
  }

  /// No list yet: the household's first shopping list in one tap.
  Future<void> _startShoppingList() async {
    MomentDirector.of(context).touch();
    final groupId = await _resolveGroupId();
    if (!mounted) return;
    if (groupId == null) return _showCreateSheet();
    await startShoppingList(context, ref, groupId: groupId);
    if (mounted) await _loadLists();
  }

  Future<void> _showCreateSheet() async {
    MomentDirector.of(context).touch();
    final created = await CreateListSheet.show(
      context,
      initialGroupId: widget.groupId,
      initialType: _filterToListType(),
    );
    if (created != null) {
      await _loadLists();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    ref.listen(shellVisitedTabsProvider, (previous, next) {
      _activateTabIfNeeded();
    });
    ref.listen<String?>(currentGroupIdProvider, (previous, next) {
      if (previous != next && _tabLoadStarted) {
        _loadLists();
      }
    });

    return PopScope(
      // System back while searching closes the search instead of leaving the
      // screen, matching the in-app back arrow.
      canPop: !_showSearch,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _clearSearch();
      },
      child: _buildScaffold(l10n),
    );
  }

  Widget _buildScaffold(AppLocalizations l10n) {
    return Scaffold(
      appBar: MitlistAppBar(
        centerTitle: false,
        showHousehold: !_showSearch,
        leading: _showSearch
            ? IconButton(
                icon: const AppIcon(name: 'arrowLeft'),
                tooltip: l10n.commonBack,
                onPressed: _clearSearch,
              )
            : null,
        title: _showSearch
            ? TextField(
                controller: _searchController,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: l10n.listSearchLabel,
                  hintText: l10n.listSearchHint,
                  border: InputBorder.none,
                ),
                onChanged: _onSearchChanged,
              )
            : Text(
                l10n.listAppBarTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
        actions: [
          if (!_showSearch) ...[
            // Nothing to search before the first list.
            if (_hasAnyList)
              IconButton(
                icon: const AppIcon(name: 'magnifyingGlass'),
                tooltip: l10n.commonSearch,
                onPressed: () => setState(() => _showSearch = true),
              ),
            // Trip, scan, view and sort all act on lists: none before the
            // first one, where the empty state is the one thing to do.
            if (_hasAnyList)
              PopupMenuButton<_ListMenuAction>(
                icon: const AppIcon(name: 'ellipsisVertical'),
                tooltip: l10n.commonOptions,
                onSelected: (action) {
                  setState(() {
                    switch (action) {
                      case _ListMenuAction.shoppingTrip:
                      case _ListMenuAction.scanReceipt:
                        break;
                      case _ListMenuAction.toggleView:
                        MomentDirector.of(context).touch();
                        _isGrid = !_isGrid;
                        SharedPreferences.getInstance()
                            .then((p) => p.setBool('lists_is_grid', _isGrid));
                        break;
                      case _ListMenuAction.sortNewest:
                        _sort = _SortOption.newest;
                        SharedPreferences.getInstance()
                            .then((p) => p.setInt('lists_sort', _sort.index));
                        break;
                      case _ListMenuAction.sortOldest:
                        _sort = _SortOption.oldest;
                        SharedPreferences.getInstance()
                            .then((p) => p.setInt('lists_sort', _sort.index));
                        break;
                      case _ListMenuAction.sortAz:
                        _sort = _SortOption.az;
                        SharedPreferences.getInstance()
                            .then((p) => p.setInt('lists_sort', _sort.index));
                        break;
                      case _ListMenuAction.sortMostItems:
                        _sort = _SortOption.mostItems;
                        SharedPreferences.getInstance()
                            .then((p) => p.setInt('lists_sort', _sort.index));
                        break;
                    }
                  });
                  if (action == _ListMenuAction.scanReceipt) {
                    context.pushNamed('scanner');
                  } else if (action == _ListMenuAction.shoppingTrip) {
                    context.pushNamed('shoppingTrip');
                  }
                },
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: _ListMenuAction.shoppingTrip,
                    child: Row(
                      children: [
                        AppIcon(
                            name: 'shoppingCart',
                            size: 18,
                            color: Theme.of(context).colorScheme.onSurface),
                        const SizedBox(width: MitlistSpacing.sm),
                        Text(l10n.listShoppingTripTooltip),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: _ListMenuAction.toggleView,
                    child: Row(
                      children: [
                        AppIcon(
                            name: _isGrid ? 'listBullet' : 'squares2x2',
                            size: 18,
                            color: Theme.of(context).colorScheme.onSurface),
                        const SizedBox(width: MitlistSpacing.sm),
                        Text(_isGrid
                            ? l10n.listSortListView
                            : l10n.listSortGridView),
                      ],
                    ),
                  ),
                  if (canScanPhotos)
                    PopupMenuItem(
                      value: _ListMenuAction.scanReceipt,
                      child: Row(
                        children: [
                          AppIcon(
                              name: 'camera',
                              size: 18,
                              color: Theme.of(context).colorScheme.onSurface),
                          const SizedBox(width: MitlistSpacing.sm),
                          Text(l10n.listScanTooltip),
                        ],
                      ),
                    ),
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    enabled: false,
                    child: Text(
                      l10n.listSortLabel,
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ),
                  CheckedPopupMenuItem(
                    value: _ListMenuAction.sortNewest,
                    checked: _sort == _SortOption.newest,
                    child: Text(l10n.listSortNewest),
                  ),
                  CheckedPopupMenuItem(
                    value: _ListMenuAction.sortOldest,
                    checked: _sort == _SortOption.oldest,
                    child: Text(l10n.listSortOldest),
                  ),
                  CheckedPopupMenuItem(
                    value: _ListMenuAction.sortAz,
                    checked: _sort == _SortOption.az,
                    child: Text(l10n.listSortAZ),
                  ),
                  CheckedPopupMenuItem(
                    value: _ListMenuAction.sortMostItems,
                    checked: _sort == _SortOption.mostItems,
                    child: Text(l10n.listSortMostItems),
                  ),
                ],
              ),
          ],
        ],
      ),
      body: _buildBody(),
      // An empty state with its own create button takes the FAB's place: one
      // primary action per screen.
      floatingActionButton: _showsEmptyState
          ? null
          : AppButton(
              size: AppButtonSize.lg,
              onPressed: _hasHousehold
                  ? _showCreateSheet
                  : () => context.goNamed('groupsList'),
              icon: const AppIcon(name: 'plus'),
              text: l10n.listNewList,
              tooltip: l10n.listNewList,
            ),
    );
  }

  Widget _buildBody() {
    if (_isLoading && _lists.isEmpty) {
      return _buildSkeleton();
    }

    if (_error != null && _lists.isEmpty) {
      return RefreshIndicator(
        color: Theme.of(context).colorScheme.primary,
        onRefresh: _loadLists,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final l10n = AppLocalizations.of(context)!;
            return SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(MitlistSpacing.md),
                    child: ScreenErrorShown(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AppAlert(type: AppAlertType.error, message: _error!),
                          const SizedBox(height: MitlistSpacing.md),
                          AppButton(
                            text: l10n.commonRetry,
                            icon: const AppIcon(name: 'arrowPath'),
                            onPressed: _loadLists,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );
    }

    if (!_hasHousehold) {
      return _buildNoHouseholdState();
    }

    final lists = _filteredLists;
    return Column(
      children: [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              MitlistSpacing.md,
              MitlistSpacing.md,
              MitlistSpacing.md,
              0,
            ),
            child: AppAlert(type: AppAlertType.error, message: _error!),
          ),
        // Filters over no lists at all are only more to read; they come
        // back with the first list (or stay while a filter is still set, so
        // it can be cleared).
        if (_hasAnyList || _filter != _FilterOption.all) _buildChipBar(),
        Expanded(
          child: RefreshIndicator(
            color: Theme.of(context).colorScheme.primary,
            onRefresh: _loadLists,
            child: lists.isEmpty
                ? _buildEmptyState()
                : (_isGrid ? _buildGrid(lists) : _buildList(lists)),
          ),
        ),
      ],
    );
  }

  String _chipLabel(_FilterOption option, String base) {
    if (_isLoading && _lists.isEmpty) return base;
    final active = _lists.where((l) => !l.isArchived);
    final count = switch (option) {
      _FilterOption.all => active.length,
      _FilterOption.shopping =>
        active.where((l) => l.type.toLowerCase() == 'shopping').length,
      _FilterOption.todo =>
        active.where((l) => l.type.toLowerCase() == 'todo').length,
      _FilterOption.custom =>
        active.where((l) => l.type.toLowerCase() == 'custom').length,
    };
    return count > 0 ? '$base ($count)' : base;
  }

  Widget _buildChipBar() {
    if (!_hasHousehold) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context)!;
    final labelMap = <_FilterOption, String>{
      _FilterOption.all: l10n.listFilterAll,
      _FilterOption.shopping: l10n.listFilterShopping,
      _FilterOption.todo: l10n.listFilterTodo,
      _FilterOption.custom: l10n.listFilterCustom,
    };

    // Offer only the kinds the household has: "Custom" with no custom lists
    // could only ever show nothing. When every list is one kind the bar has
    // nothing to choose between and goes. A filter already chosen stays, so
    // the person can always get back to All.
    // A refresh keeps the bar as it is.
    final known = !_isLoading || _lists.isNotEmpty;
    if (known) {
      final active = _lists.where((l) => !l.isArchived);
      final kinds = active.map((l) => l.type.toLowerCase()).toSet();
      bool offered(_FilterOption option) =>
          option == _filter ||
          switch (option) {
            _FilterOption.all => true,
            _FilterOption.shopping => kinds.contains('shopping'),
            _FilterOption.todo => kinds.contains('todo'),
            _FilterOption.custom => kinds.contains('custom'),
          };
      labelMap.removeWhere((option, _) => !offered(option));
    }
    final sections = _mySections();
    if (known &&
        sections.isEmpty &&
        labelMap.length <= 2 &&
        _filter == _FilterOption.all) {
      return const SizedBox.shrink();
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(
        horizontal: MitlistSpacing.md,
        vertical: MitlistSpacing.sm,
      ),
      child: Row(
        children: _withSectionChips(
            labelMap.entries.map((entry) {
              final option = entry.key;
              final label = _chipLabel(option, entry.value);
              return Padding(
                padding: const EdgeInsets.only(right: MitlistSpacing.sm),
                child: AppChip(
                  label: label,
                  selected: _filter == option,
                  onSelected: (_) {
                    setState(() => _filter = option);
                    SharedPreferences.getInstance()
                        .then((p) => p.setInt('lists_filter', _filter.index));
                  },
                ),
              );
            }).toList(),
            sections),
      ),
    );
  }

  /// A chip per section of the person's (plans/064), right after All, where
  /// a hall member looks first; tapped again, every list.
  List<Widget> _withSectionChips(
      List<Widget> kinds, List<HouseholdSection> sections) {
    final chips = [
      for (final section in sections)
        Padding(
          padding: const EdgeInsets.only(right: MitlistSpacing.sm),
          child: AppChip(
            label: section.name,
            selected: _sectionId == section.id,
            onSelected: (_) => setState(() =>
                _sectionId = _sectionId == section.id ? null : section.id),
          ),
        ),
    ];
    if (chips.isEmpty) return kinds;
    return [...kinds.take(1), ...chips, ...kinds.skip(1)];
  }

  // Shared grid geometry so the skeleton and the loaded grid agree on column
  // count and tile shape — prevents a layout shift when content replaces the
  // loading state.
  static const double _minTileWidth = 190.0;

  /// The bottom inset keeps the floating "New list" button off the last row.
  static EdgeInsets _contentPadding(BuildContext context) =>
      EdgeInsets.fromLTRB(
        MitlistSpacing.md,
        MitlistSpacing.md,
        MitlistSpacing.md,
        MitlistSpacing.fabClearanceOf(context),
      );

  /// Large text needs the room: two cards side by side on a phone would break
  /// a list's name in the middle of a word.
  static int _gridColumns(double maxWidth, double textScale) => textScale > 1.3
      ? (maxWidth / (_minTileWidth * textScale)).floor().clamp(1, 5)
      : (maxWidth / _minTileWidth).floor().clamp(2, 5);

  /// A card never gets shorter than this, so a freshly created empty list
  /// still reads as a card rather than a strip of title.
  static const double _minCardHeight = 116.0;

  /// The cards as they were last built.
  final Map<String, _ListCard> _cards = {};

  /// A list that reads as before keeps its card, so a line ticked in one list
  /// redraws one card and not the whole page.
  _ListCard _cardOf(ItemList list) {
    // When it last changed is not on the card.
    Map<String, dynamic> shown(ItemList list) =>
        list.toJson()..remove('updated_at');
    final kept = _cards[list.id];
    if (kept != null &&
        const DeepCollectionEquality().equals(shown(kept.list), shown(list)) &&
        kept.list.archivedAt == list.archivedAt) {
      return kept;
    }
    return _cards[list.id] = _ListCard(
      list: list,
      onChanged: () => unawaited(_loadLists()),
    );
  }

  /// The waterfall: cards keep their own height (a two-item list is visibly
  /// shorter than a four-item one) instead of every tile being stretched to a
  /// single aspect ratio. Laid out eagerly — the page is bounded by the same
  /// pagination that fed the old grid.
  Widget _buildGrid(List<ItemList> lists) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final columns = _gridColumns(constraints.maxWidth, textScale);
        final columnWidth = (constraints.maxWidth -
                _contentPadding(context).horizontal -
                MitlistSpacing.md * (columns - 1)) /
            columns;
        final groups = ref.watch(cachedGroupsProvider).valueOrNull ?? const [];
        final showsGroupLine = groups.length > 1;
        final shopped = {
          for (final l in lists)
            if (ref
                .watch(listShoppersProvider((groupId: l.groupId, listId: l.id)))
                .isNotEmpty)
              l.id,
        };

        return SingleChildScrollView(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: _contentPadding(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MasonryFlow(
                columnCount: columns,
                spacing: MitlistSpacing.md,
                itemCount: lists.length,
                estimateExtent: (i) => _estimateCardExtent(
                  lists[i],
                  columnWidth: columnWidth,
                  textScale: textScale,
                  showsGroupLine: showsGroupLine,
                  showsShopperLine: shopped.contains(lists[i].id),
                ),
                itemBuilder: (context, index) => ListEntrance(
                  index: index,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: _minCardHeight * textScale,
                    ),
                    child: _cardOf(lists[index]),
                  ),
                ),
              ),
              if (_isLoadingMore || _loadMoreError != null) ...[
                const SizedBox(height: MitlistSpacing.md),
                _buildPaginationFooter(),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildList(List<ItemList> lists) {
    return ListView.separated(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: _contentPadding(context),
      itemCount:
          lists.length + (_isLoadingMore || _loadMoreError != null ? 1 : 0),
      separatorBuilder: (_, __) => const SizedBox(height: MitlistSpacing.md),
      itemBuilder: (_, index) {
        if (index >= lists.length) return _buildPaginationFooter();
        return ListEntrance(
          index: index,
          child: _cardOf(lists[index]),
        );
      },
    );
  }

  Widget _buildPaginationFooter() {
    final l10n = AppLocalizations.of(context)!;
    if (_loadMoreError != null) {
      return Padding(
        padding: const EdgeInsets.all(MitlistSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppAlert(type: AppAlertType.error, message: _loadMoreError!),
            const SizedBox(height: MitlistSpacing.sm),
            AppButton(
              text: l10n.commonRetry,
              variant: AppButtonVariant.outline,
              size: AppButtonSize.sm,
              onPressed: _loadMoreLists,
            ),
          ],
        ),
      );
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(MitlistSpacing.md),
        child: CircularProgressIndicator(
          valueColor:
              AlwaysStoppedAnimation(Theme.of(context).colorScheme.primary),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    final l10n = AppLocalizations.of(context)!;
    final emptyTitle = switch (_filter) {
      _FilterOption.shopping => l10n.listEmptyShopping,
      _FilterOption.todo => l10n.listEmptyTodo,
      _FilterOption.custom => l10n.listEmptyCustom,
      _FilterOption.all => l10n.listEmptyAll,
    };
    final emptyDesc = switch (_filter) {
      _FilterOption.shopping => l10n.listEmptyShoppingDesc,
      _FilterOption.todo => l10n.listEmptyTodoDesc,
      _FilterOption.custom => l10n.listEmptyCustomDesc,
      _FilterOption.all => l10n.listEmptyAllDesc,
    };
    final actionLabel = switch (_filter) {
      _FilterOption.shopping => l10n.listCreateShopping,
      _FilterOption.todo => l10n.listCreateTodo,
      _FilterOption.custom => l10n.listCreateCustom,
      _FilterOption.all => l10n.listCreateFirst,
    };
    // The household has no list at all: its first is a shopping list, made in
    // one tap; the other kinds are the suggestions under it.
    final firstShopping = _lists.isEmpty &&
        (_filter == _FilterOption.all || _filter == _FilterOption.shopping);
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(MitlistSpacing.md),
                child: _searchQuery.isNotEmpty
                    ? _buildSearchEmptyState()
                    : AppEmptyState(
                        title: emptyTitle,
                        description: emptyDesc,
                        action: firstShopping
                            ? AppButton(
                                text: l10n.listStartShopping,
                                icon: const AppIcon(name: 'plus'),
                                onPressed: _startShoppingList,
                              )
                            : AppButton(
                                text: actionLabel,
                                icon: const AppIcon(name: 'plus'),
                                onPressed: _showCreateSheet,
                              ),
                        footer: _lists.isEmpty
                            ? SizedBox(
                                width: double.infinity,
                                child: EmptyStateSuggestions(
                                  suggestions: [
                                    if (!firstShopping)
                                      (
                                        label: l10n.listSuggestionGroceries,
                                        onTap: () => _createSuggestedList(
                                            l10n.listSuggestionGroceries,
                                            'shopping'),
                                      ),
                                    (
                                      label: l10n.listSuggestionSupplies,
                                      onTap: () => _createSuggestedList(
                                          l10n.listSuggestionSupplies,
                                          'shopping'),
                                    ),
                                    (
                                      label: l10n.listSuggestionTodo,
                                      onTap: () => _createSuggestedList(
                                          l10n.listSuggestionTodo, 'todo'),
                                    ),
                                    if (firstShopping)
                                      (
                                        label: l10n.listNewList,
                                        onTap: _showCreateSheet,
                                      ),
                                  ],
                                ),
                              )
                            : null,
                      ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSearchEmptyState() {
    final l10n = AppLocalizations.of(context)!;
    return AppEmptyState(
      paddingPreset: AppEmptyStatePadding.sm,
      title: l10n.listNoMatch(_searchQuery),
      description: l10n.listSearchDesc,
      action: AppButton(
        text: l10n.commonClearSearch,
        variant: AppButtonVariant.outline,
        onPressed: _clearSearch,
      ),
    );
  }

  Widget _buildNoHouseholdState() {
    final l10n = AppLocalizations.of(context)!;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(MitlistSpacing.md),
        child: AppEmptyState(
          title: l10n.commonNoHousehold,
          description: l10n.commonCreateJoinHousehold,
          action: AppButton(
            text: l10n.commonGoToHouseholds,
            onPressed: () => context.goNamed('groupsList'),
          ),
        ),
      ),
    );
  }

  /// Skeletons ride the same waterfall, with a repeating 3/1/2-line pattern so
  /// the loading state has the ragged silhouette the real cards will have.
  Widget _buildSkeleton() {
    const previewPattern = [3, 1, 2, 4, 2, 1];

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = _gridColumns(
            constraints.maxWidth, MediaQuery.textScalerOf(context).scale(1.0));
        final count = columns * 3;
        return SingleChildScrollView(
          padding: const EdgeInsets.all(MitlistSpacing.md),
          child: MasonryFlow(
            columnCount: columns,
            spacing: MitlistSpacing.md,
            itemCount: count,
            estimateExtent: (i) =>
                _minCardHeight + previewPattern[i % previewPattern.length] * 18,
            itemBuilder: (_, i) => _SkeletonCard(
              previewLines: previewPattern[i % previewPattern.length],
            ),
          ),
        );
      },
    );
  }
}

/// Approximate laid-out height of a [_ListCard], used only to decide which
/// waterfall column a card joins. Deliberately cheap and deliberately
/// approximate: the card still lays out to whatever it actually needs, so an
/// error here shows up as slightly uneven column bottoms, never as clipping.
double _estimateCardExtent(
  ItemList list, {
  required double columnWidth,
  required double textScale,
  required bool showsGroupLine,
  bool showsShopperLine = false,
}) {
  const cardPadding = MitlistSpacing.md * 2;
  const titleLineHeight = 19.2; // titleMedium 16 × 1.2
  const previewLineHeight = 16.2; // bodySmall 12 × 1.35
  const actionRowHeight = 44.0; // the 44px touch-target floor
  const badgeInset = MitlistSpacing.space5;

  // Rough character budget per title line at the card's inner width.
  final titleWidth = columnWidth - cardPadding - badgeInset;
  final titleCharsPerLine = (titleWidth / (16 * 0.52)).floor().clamp(6, 200);
  final titleLines =
      (list.name.length / titleCharsPerLine).ceil().clamp(1, 3).toDouble();

  final previewCount = list.itemPreview
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .take(4)
      .length;

  var height = cardPadding + titleLines * titleLineHeight;
  if (previewCount > 0) {
    height += MitlistSpacing.sm +
        previewCount * previewLineHeight +
        (previewCount - 1) * MitlistSpacing.xs;
  }
  height += MitlistSpacing.sm;
  if (showsGroupLine) height += 14 + MitlistSpacing.xs;
  // "Sam is shopping now": a 16px badge beside one label line.
  if (showsShopperLine) height += MitlistSpacing.space4 + MitlistSpacing.sm;
  height += actionRowHeight;

  return math.max(
    _ListsScreenState._minCardHeight * textScale,
    height * textScale,
  );
}

class _ListCard extends ConsumerWidget {
  final ItemList list;
  final VoidCallback onChanged;

  const _ListCard({required this.list, required this.onChanged});

  String _semanticLabel(String? countLabel) {
    final parts = <String>[list.name];
    final lines = list.itemPreview
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .take(4);
    if (lines.isNotEmpty) {
      parts.add(lines.join(', '));
    }
    if (countLabel != null) parts.add(countLabel);
    return parts.join('. ');
  }

  /// Card actions in a bottom sheet, on a long press of the card.
  Future<void> _showActions(BuildContext context, WidgetRef ref) async {
    MomentDirector.of(context).press();
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final action = await showAppBottomSheet<String>(
      context: context,
      title: list.name,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const AppIcon(name: 'pencil'),
            title: Text(l10n.commonRename),
            onTap: () => Navigator.of(context).pop('rename'),
          ),
          ListTile(
            leading: AppIcon(name: 'trash', color: colorScheme.error),
            title: Text(
              l10n.listDeleteTitle,
              style: TextStyle(color: colorScheme.error),
            ),
            onTap: () => Navigator.of(context).pop('delete'),
          ),
          const SizedBox(height: MitlistSpacing.sm),
        ],
      ),
    );
    if (action == 'rename' && context.mounted) {
      await _renameList(context, ref);
    } else if (action == 'delete' && context.mounted) {
      await _deleteList(context, ref);
    }
  }

  Future<void> _renameList(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context)!;
    final controller = TextEditingController(text: list.name);
    final newName = await showAppDialog<String>(
      context: context,
      title: l10n.listRenameTitle,
      body: AppInput(
        label: l10n.commonListName,
        controller: controller,
        maxLength: kMaxListNameRunes,
        inputFormatters: const [RuneLimitFormatter(kMaxListNameRunes)],
        textInputAction: TextInputAction.done,
      ),
      actions: [
        AppButton(
          text: l10n.commonCancel,
          variant: AppButtonVariant.outline,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(null),
        ),
        AppButton(
          text: l10n.commonSave,
          onPressed: () => Navigator.of(context, rootNavigator: true)
              .pop(controller.text.trim()),
        ),
      ],
    );
    controller.dispose();
    if (newName == null || newName.isEmpty || newName == list.name) return;
    try {
      // Offline-first: the card renames at once from the cache, the server
      // catches up when the queued edit syncs.
      final repo = await ref.read(listRepositoryProvider.future);
      await repo.updateListOfflineFirst(
        list.id,
        UpdateListRequest(name: newName),
      );
    } catch (_) {
      if (context.mounted) {
        AppToast.error(context, l10n.listCouldNotRename);
      }
    }
  }

  Future<void> _deleteList(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showAppDialog<bool>(
      context: context,
      title: l10n.listDeleteTitle,
      body: Text(l10n.listDeleteBody),
      actions: [
        AppButton(
          text: l10n.commonCancel,
          variant: AppButtonVariant.outline,
          onPressed: () =>
              Navigator.of(context, rootNavigator: true).pop(false),
        ),
        AppButton(
          text: l10n.commonDelete,
          color: AppButtonColor.error,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
        ),
      ],
    );
    if (confirmed != true) return;
    try {
      final repo = await ref.read(listRepositoryProvider.future);
      await repo.deleteListOfflineFirst(list.id);
    } catch (_) {
      if (context.mounted) {
        AppToast.error(context, l10n.listCouldNotDelete);
      }
    }
  }

  /// Opens the list detail; with [composer] set it lands with the item
  /// composer focused. This replaced a cramped one-shot quick-add dialog that
  /// duplicated (a worse, online-only version of) the detail composer.
  Future<void> _openList(BuildContext context, {bool composer = false}) async {
    final changed = await context.pushNamed<bool>(
      'listDetail',
      pathParameters: {'listId': list.id},
      extra: ListDetailRouteArgs(
        listName: list.name,
        autoFocusComposer: composer,
      ),
    );
    if (changed == true) onChanged();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final accent = ListTileAccent.fromSeed(
      list.id,
      Theme.of(context).brightness,
    );
    // The waterfall sizes each card to its own content, so every preview line
    // the server sent can be shown — that variation is what gives the column
    // flow its rhythm.
    final previewLines = list.itemPreview
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .take(4)
        .toList();
    final snippetColor = accent.snippetOnTile;
    final isTodo = list.type.toLowerCase() == 'todo';

    final groups = ref.watch(cachedGroupsProvider).valueOrNull ?? const [];
    // Only worth a line when the user actually belongs to several households;
    // for the common single-household case it repeated the same name on every
    // card.
    final groupName = groups.length > 1
        ? groups.where((g) => g.id == list.groupId).firstOrNull?.name
        : null;

    // "N left" from live local counts; lists never opened on this device have
    // no local items yet, so fall back to the server's total item count.
    // Selects this card's counts: a write to one list re-emits the whole
    // household's map, and only that list's card should redraw.
    final counts = ref.watch(listItemCountsProvider(list.groupId)
        .select((counts) => counts.valueOrNull?[list.id]));
    final String? countLabel;
    if (counts != null && counts.total > 0) {
      countLabel = l10n.listOpenCount(counts.open);
    } else if (list.itemCount != null && list.itemCount! > 0) {
      countLabel = l10n.commonItemCount(list.itemCount!);
    } else {
      countLabel = null;
    }

    return AppCard(
      backgroundColor: accent.tileBackground,
      interactive: true,
      holdsControls: true,
      onTap: () => _openList(context),
      onLongPress: () => _showActions(context, ref),
      longPressHint: l10n.commonOptions,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          TapWords(
            label: _semanticLabel(countLabel),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // The type icon used to float in the top-right corner, which cost
                // the title a notch out of every one of its lines. It reads the same
                // down in the footer beside the count, and the title gets the card's
                // full width back.
                // A word wider than the card ("Weekboodschappen") is written
                // smaller, never broken.
                FittingTitle(
                  list.name,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: accent.titleColor,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                      ),
                  minScale: 1,
                ),
                if (previewLines.isNotEmpty) ...[
                  const SizedBox(height: MitlistSpacing.sm),
                  for (var i = 0; i < previewLines.length; i++)
                    Padding(
                      padding:
                          EdgeInsets.only(top: i == 0 ? 0 : MitlistSpacing.xs),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (isTodo) ...[
                            AppIcon(
                              name: 'checkCircleOutline',
                              size: 14,
                              color: snippetColor.withValues(alpha: 0.5),
                            ),
                            const SizedBox(width: MitlistSpacing.xs),
                          ],
                          Expanded(
                            child: Text(
                              previewLines[i],
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: snippetColor,
                                    height: 1.35,
                                  ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                if (groupName != null) ...[
                  const SizedBox(height: MitlistSpacing.sm),
                  Row(
                    children: [
                      AppIcon(name: 'userGroup', size: 11, color: snippetColor),
                      const SizedBox(width: MitlistSpacing.xs),
                      Expanded(
                        child: Text(
                          l10n.listSharedWith(groupName),
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: snippetColor,
                                  ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          ShoppingNowLine(
            groupId: list.groupId,
            listId: list.id,
            compact: true,
            color: snippetColor,
          ),
          const SizedBox(height: MitlistSpacing.sm),
          Row(
            children: [
              _TypeBadge(type: list.type, color: accent.titleColor),
              if (countLabel != null) ...[
                const SizedBox(width: MitlistSpacing.xs),
                Expanded(
                  child: Text(
                    countLabel,
                    // The card's name ends with it.
                    semanticsLabel: '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: snippetColor,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
              ] else
                const Spacer(),
              // Rename and delete are a long press away: the footer keeps
              // its room for the count.
              _CardActionButton(
                iconName: 'addCircleOutline',
                color: accent.iconColor,
                tooltip: l10n.listQuickAddItemTooltip,
                semanticLabel: l10n.listQuickAddItemSemantics(list.name),
                onTap: () => _openList(context, composer: true),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A 44×44 icon target for the card's bottom action row — full-strength icon
/// color so the affordance is visible, unlike the old 20px 70%-alpha icon.
class _CardActionButton extends StatelessWidget {
  const _CardActionButton({
    required this.iconName,
    required this.color,
    required this.tooltip,
    required this.semanticLabel,
    required this.onTap,
  });

  final String iconName;
  final Color color;
  final String tooltip;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppTap(
      label: semanticLabel,
      tooltip: tooltip,
      onTap: () {
        MomentDirector.of(context).touch();
        onTap();
      },
      child: SizedBox(
        width: 44,
        height: 44,
        child: Center(
          child: AppIcon(name: iconName, size: 22, color: color),
        ),
      ),
    );
  }
}

class _TypeBadge extends StatelessWidget {
  final String type;
  final Color color;

  const _TypeBadge({required this.type, required this.color});

  @override
  Widget build(BuildContext context) {
    final iconName = switch (type.toLowerCase()) {
      'shopping' => 'shoppingCart',
      'todo' => 'checkCircle',
      // Lowercase x — 'squares2X2' isn't a registered icon name and rendered
      // as an empty box for custom lists.
      _ => 'squares2x2',
    };
    return AppIcon(
      name: iconName,
      size: 16,
      color: color.withValues(alpha: 0.45),
    );
  }
}

class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard({this.previewLines = 2});

  /// How many preview rows this placeholder stands in for — the only thing
  /// that varies the card's height, mirroring the real card.
  final int previewLines;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        // Matches AppCard's resting border so loaded cards don't pop in with
        // a different silhouette.
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      padding: const EdgeInsets.all(MitlistSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const AppSkeleton(
            width: double.infinity,
            height: MitlistSpacing.space5,
          ),
          const SizedBox(height: MitlistSpacing.sm),
          for (var i = 0; i < previewLines; i++) ...[
            if (i > 0) const SizedBox(height: MitlistSpacing.xs),
            AppSkeleton(
              width: i.isEven ? double.infinity : MitlistSpacing.space10 * 2,
              height: MitlistSpacing.space3,
            ),
          ],
          const SizedBox(height: MitlistSpacing.md),
          const AppSkeleton(
            width: MitlistSpacing.space10,
            height: MitlistSpacing.space3,
          ),
        ],
      ),
    );
  }
}
