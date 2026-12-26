import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:clock/clock.dart';
import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/app_localizations.dart';
import '../../models/group_models.dart' show GroupMemberProfile;
import '../../models/list_models.dart';
import '../../providers/grocery_provider.dart';
import '../../providers/home_widgets_provider.dart';
import '../../services/widgets/widget_bridge.dart';
import '../../sheets/expense_creation_sheet.dart';
import '../../providers/group_provider.dart';
import '../../providers/list_provider.dart';
import '../../providers/store_provider.dart';
import '../../repositories/list_repository.dart';
import '../../storage/app_database.dart'
    show StoreAislesTableData, kGlobalGroupId;
import '../../providers/presence_provider.dart' show boardMembersProvider;
import '../../router.dart' show currentGroupIdProvider;
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../theme/theme.dart';
import '../../theme/typography.dart';
import '../../utils/format_number.dart';
import '../../utils/active_group_context.dart';
import '../../utils/aisle_label.dart';
import '../../utils/format_currency.dart';
import '../../utils/friendly_error.dart';
import '../../services/list_service.dart';
import '../../services/shopping_trip_announcer.dart';
import '../../services/store_walk.dart';
import '../../services/canonical_display.dart' show groceryDisplayLang;
import '../../services/scan/canonical_resolver_service.dart';
import '../../services/words/words.dart';
import '../../moments/ink_makers.dart';
import '../../moments/line_ink.dart';
import '../../moments/moment.dart';
import '../../moments/moment_director.dart';
import '../../providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import '../../utils/item_glyph.dart';
import '../../models/finance_models.dart' show Expense;
import '../../utils/silent_failure.dart';
import '../../utils/thread_ledger.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../utils/latest_request_guard.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_tap.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/hub/hub_create_actions.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/odometer.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/store_picker_sheet.dart';
import '../../widgets/list/list_item_line.dart';
import '../../widgets/list/list_settle_collapse.dart';
import '../../utils/connection_trouble.dart';
import '../../widgets/app_refresh.dart';
import '../../widgets/link_row.dart';
import '../../widgets/row_group.dart';

/// An item's aisle for the selected store: a display name plus its shopping-path
/// sort order (lower = earlier in the store).
class _ItemAisle {
  final String aisle;
  final int sortOrder;
  const _ItemAisle(this.aisle, this.sortOrder);
}

/// A run of items that live in the same aisle, used when shopping mode is
/// sorted by store layout instead of by list.
class _AisleGroup {
  final String aisle;
  final int sortOrder;
  final List<ListItem> items;
  _AisleGroup(this.aisle, this.sortOrder, this.items);
}

/// Canonical ids the trip resolved from the words of unlinked items, by
/// household and words, for the session.
final _tripCanonicalByWordsProvider =
    Provider<Map<String, String?>>((ref) => {});

class ShoppingTripScreen extends ConsumerStatefulWidget {
  const ShoppingTripScreen({super.key, this.startListId});

  /// The list the trip was started from: it is the trip. The household's
  /// other lists stand folded under it until they are taken along. Null when
  /// the trip was started from no list in particular: then all are along.
  final String? startListId;

  @override
  ConsumerState<ShoppingTripScreen> createState() => _ShoppingTripScreenState();
}

class _ShoppingTripScreenState extends ConsumerState<ShoppingTripScreen> {
  bool _isLoading = true;
  bool _hasHousehold = true;
  String? _error;
  final List<ItemList> _lists = [];
  final Map<String, List<ListItem>> _itemsByList = {};

  /// Lists taken along on the way, beside the one the trip began with.
  final Set<String> _taken = {};

  /// How many lines are open on each list that is not along.
  final Map<String, int> _aside = {};

  /// The lists as they first stood: a tick must not move one.
  final List<String> _order = [];

  /// Items ticked during this trip. Each tick is saved the moment it is made
  /// (the list, housemates and a killed app all see it); this set only keeps
  /// those lines on screen, struck through, so a mis-tap can be undone.
  final Set<String> _checkedItemIds = {};

  /// Lines of this trip a housemate ticked meanwhile, there or at home: they
  /// stay, struck through in that person's ink, so nobody looks for what is
  /// already in the other basket. Not part of what this person pays.
  final Set<String> _tickedByOthers = {};

  /// Whose tick just arrived, for the moment their name shows on the line.
  final Map<String, String> _arrivals = {};
  Timer? _arrivalsOver;

  /// Ticks being written: a read of the lists meanwhile still has them as
  /// they were.
  final Map<String, int> _saving = {};

  /// The device's copy of the lists changes as housemates add and tick.
  StreamSubscription<void>? _cacheChanges;
  Timer? _rereadSoon;

  bool _isDone(String id) =>
      _checkedItemIds.contains(id) || _tickedByOthers.contains(id);

  /// Bumped on every tick: the ticked line and the basket bar listen, so a
  /// tick redraws them and not the trip (plan 072, law 7).
  final ValueNotifier<int> _ticks = ValueNotifier(0);

  /// The tempo each fresh tick plays at (a run of ticks plays faster).
  final Map<String, double> _tickSpeed = {};

  /// Ticked lines folding away after "Finish trip".
  final Set<String> _leaving = {};

  /// When each line was ticked on this trip, so taking a tick back can take
  /// back the purchase it recorded.
  final Map<String, DateTime> _tickedAt = {};
  final LatestRequestGuard _loadGuard = LatestRequestGuard();
  final LatestRequestGuard _aisleGuard = LatestRequestGuard();

  /// The Lock Screen / Dynamic Island companion of this trip (iOS 16.2+,
  /// plans/047 stage 7). A no-op elsewhere.
  late final WidgetBridge _liveActivity = ref.read(widgetBridgeProvider);
  bool _liveActivityRunning = false;
  bool _liveActivityEnded = false;
  String _householdName = '';
  String _currency = 'EUR';

  /// Resolved aisle per item id for the selected store. Empty when no store is
  /// chosen (the trip then groups by list). Recomputed when items or store
  /// change.
  Map<String, _ItemAisle> _aisleByItemId = {};
  String? _groupId;

  /// The household's walking order, learned from earlier trips; with no
  /// store chosen each list reads in it.
  StoreWalk _walk = const StoreWalk();

  /// This trip's ticks in the order they were made, to learn the walk from.
  final List<String> _tickOrder = [];

  /// Tells housemates "you are shopping now" on the trip's lists.
  late final ShoppingTripAnnouncer _announcer = ShoppingTripAnnouncer(
    send: (listIds) async {
      final group = _groupId;
      if (group == null) return;
      final ListService api = _presenceApi ??
          await ref.read<Future<ListService>>(listServiceProviderAsync.future);
      _presenceApi = api;
      _presenceGroup = group;
      await api.shopNow(group, listIds);
    },
    // Also runs from dispose, so it reads nothing from ref.
    end: () async {
      final api = _presenceApi;
      final group = _presenceGroup;
      if (api == null || group == null) return;
      await api.doneShopping(group);
    },
    owedEnd: ref.read(owedTripEndProvider),
  );
  ListService? _presenceApi;
  String? _presenceGroup;

  /// "Finish trip" was tapped and is reading what is still to pay.
  bool _finishing = false;

  /// "Finish trip" ended it; a new tick starts it again.
  bool _tripFinished = false;
  late final AppLifecycleListener _lifecycle =
      AppLifecycleListener(onResume: _announcer.resumed);

  @override
  void initState() {
    super.initState();
    _lifecycle;
    _load();
  }

  @override
  void dispose() {
    unawaited(_cacheChanges?.cancel());
    _rereadSoon?.cancel();
    _arrivalsOver?.cancel();
    _ticks.dispose();
    _announcer.stop();
    _lifecycle.dispose();
    _loadGuard.dispose();
    _aisleGuard.dispose();
    // Leaving without finishing takes the Live Activity down with the trip.
    if (_liveActivityRunning && !_liveActivityEnded) {
      unawaited(_liveActivity.endShoppingTrip(
          totalCents: 0, currency: _currency, addExpenseUrl: ''));
    }
    super.dispose();
  }

  /// Starts the Live Activity once the trip has items, then keeps it on the
  /// basket: items left and the running total of priced items.
  void _syncLiveActivity() {
    if (_liveActivityEnded) return;
    final total = _totalItems;
    final left = total - _checkedCount;
    if (!_liveActivityRunning) {
      if (total == 0) return;
      _liveActivityRunning = true;
      unawaited(_liveActivity.startShoppingTrip(
        householdName: _householdName,
        itemsLeft: left,
        itemsTotal: total,
        totalCents: _checkedTotalCents,
        currency: _currency,
      ));
      return;
    }
    unawaited(_liveActivity.updateShoppingTrip(
      itemsLeft: left,
      itemsTotal: total,
      totalCents: _checkedTotalCents,
    ));
  }

  /// The trip is done: the activity ends on "Add expense" when there is a
  /// priced total to log, and goes away otherwise.
  void _endLiveActivity(int totalCents) {
    if (!_liveActivityRunning || _liveActivityEnded) return;
    _liveActivityEnded = true;
    final group = _groupId;
    final url = totalCents > 0 && group != null
        ? 'mitlist:///money?group=$group&add=1&amount_cents=$totalCents'
        : '';
    unawaited(_liveActivity.endShoppingTrip(
      totalCents: url.isEmpty ? 0 : totalCents,
      currency: _currency,
      addExpenseUrl: url,
    ));
  }

  Future<void> _load() async {
    final request = _loadGuard.begin();
    final hadContent = _lists.isNotEmpty || _itemsByList.isNotEmpty;
    setState(() {
      _isLoading = !hadContent;
      _error = null;
    });
    try {
      final groupId = await _resolveGroupId();
      if (!mounted || !_loadGuard.isCurrent(request)) return;
      if (groupId == null) {
        setState(() {
          _lists.clear();
          _itemsByList.clear();
          _hasHousehold = false;
          _isLoading = false;
        });
        return;
      }
      _groupId = groupId;
      if (_walk.isEmpty) _walk = await StoreWalk.load(groupId);
      if (!mounted || !_loadGuard.isCurrent(request)) return;
      final groups = await ref.read(cachedGroupsProvider.future);
      for (final g in groups) {
        if (g.id == groupId) {
          _householdName = g.name;
          _currency = g.currency;
        }
      }

      // The trip reads from the local cache, the same rows the lists screens
      // show: painted at once, and offline it is the whole trip. A refresh
      // then updates the cache and the trip is read back from it.
      final repo = await ref.read(listRepositoryProvider.future);
      final hadCache = await _showCachedTrip(
        repo,
        groupId,
        request,
        // Nothing cached yet: keep the skeleton up for the first fetch.
        keepLoadingIfEmpty: !hadContent,
      );
      if (!mounted || !_loadGuard.isCurrent(request)) return;

      try {
        await repo.refreshLists(groupId);
        final listIds = (await repo.getListsByGroupOnce(groupId))
            .where(_isTripList)
            .map((l) => l.id)
            .toList();
        await repo.refreshShoppingTrip(groupId, listIds);
      } catch (e) {
        // Offline the cached trip stands, empty or not (a list can still be
        // made from the empty state). Other failures only matter when there
        // is nothing on screen.
        if (!isConnectionTrouble(e) && !hadCache && !hadContent) rethrow;
      }
      if (!mounted || !_loadGuard.isCurrent(request)) return;
      await _showCachedTrip(repo, groupId, request);
    } catch (e) {
      if (!mounted || !_loadGuard.isCurrent(request)) return;
      final message = friendlyErrorMessage(e, AppLocalizations.of(context)!);
      if (hadContent) {
        setState(() => _isLoading = false);
        AppToast.error(context, message);
        return;
      }
      setState(() {
        _error = message;
        _isLoading = false;
      });
    }
  }

  /// Two people in one shop, or one at home still adding: what a housemate
  /// changes reaches the device's copy of the lists by itself (live updates),
  /// and the trip reads it from there.
  void _followCache(ListRepository repo, String groupId) {
    if (_cacheChanges != null) return;
    final db = ref.read(appDatabaseProvider);
    _cacheChanges = db
        .tableUpdates(
            TableUpdateQuery.onAllTables([db.listItemsTable, db.listsTable]))
        .listen((_) {
      _rereadLater(repo, groupId);
    });
  }

  /// A burst (a sync, a run of ticks) is read once.
  void _rereadLater(ListRepository repo, String groupId) {
    _rereadSoon ??= Timer(const Duration(milliseconds: 250), () {
      _rereadSoon = null;
      if (mounted) unawaited(_reread(repo, groupId));
    });
  }

  Future<void> _reread(ListRepository repo, String groupId) async {
    // Lines folding away end in a read of their own.
    if (_leaving.isNotEmpty) return;
    // A tick being written is read once it is there.
    if (_saving.isNotEmpty) return _rereadLater(repo, groupId);
    try {
      await _showCachedTrip(repo, groupId, _loadGuard.begin(),
          onlyIfChanged: true);
    } catch (e, st) {
      // The trip stands as it was; the next change reads it again.
      reportSilentFailure(e, st);
    }
  }

  /// What the trip shows of its lines, to tell a change from an echo of this
  /// person's own tick.
  String _shownOf(
    List<ItemList> lists,
    Map<String, List<ListItem>> itemsByList,
    Set<String> byOthers,
  ) =>
      [
        for (final list in lists) '${list.id}|${list.name}',
        for (final MapEntry(:key, value: items) in itemsByList.entries)
          for (final i in items)
            '$key|${i.id}|${i.name}|${i.quantity}|${i.unit}|${i.note}|'
                '${i.priceCents}|${i.generatedExpenseId}|'
                '${i.canonicalItemId}|${byOthers.contains(i.id)}',
      ].join('\n');

  Future<String?> _resolveGroupId() async {
    try {
      final groups = await ref.read(cachedGroupsProvider.future);
      return resolveActiveGroupId(groups, ref.read(currentGroupIdProvider));
    } catch (_) {
      return null;
    }
  }

  static bool _isTripList(ItemList list) =>
      list.type == 'shopping' || list.type == 'general';

  /// Shows the trip as the local cache has it: the household's shopping lists
  /// (newest first, like the server orders them) and their open items. Returns
  /// whether the cache had any shopping list at all.
  Future<bool> _showCachedTrip(
    ListRepository repo,
    String groupId,
    int request, {
    bool keepLoadingIfEmpty = false,
    bool onlyIfChanged = false,
  }) async {
    final lists =
        (await repo.getListsByGroupOnce(groupId)).where(_isTripList).toList();
    if (lists.isEmpty && keepLoadingIfEmpty) return false;
    final rowsOf = {
      for (final list in lists) list.id: await repo.getItemsByListOnce(list.id),
    };
    _putInOrder(lists, rowsOf);
    final start = widget.startListId == null
        ? null
        : repo.resolveListId(widget.startListId!);
    // A list that is gone since leaves the whole household's trip.
    final along = lists.any((l) => l.id == start)
        ? {start, for (final id in _taken) repo.resolveListId(id)}
        : null;
    final aside = <String, int>{};
    final itemsByList = <String, List<ListItem>>{};
    // Ticked by someone else while it was on this trip.
    final byOthers = <String>{}, onList = <String>{};
    final me = ref.read(currentUserIdProvider).valueOrNull;
    for (final list in lists) {
      final rows = rowsOf[list.id]!;
      if (along != null && !along.contains(list.id)) {
        final open = rows.where((i) => !i.checked).length;
        if (open > 0) aside[list.id] = open;
        continue;
      }
      final mine = {for (final id in _checkedItemIds) repo.resolveItemId(id)};
      final onTrip = {
        for (final items in _itemsByList.values)
          for (final item in items) repo.resolveItemId(item.id),
      };
      final saving = {for (final id in _saving.keys) repo.resolveItemId(id)};
      for (final row in rows) {
        final id = repo.resolveItemId(row.id);
        if (!row.checked ||
            !onTrip.contains(id) ||
            mine.contains(id) ||
            saving.contains(id)) {
          continue;
        }
        // Theirs always come with their maker; the rest this person ticked
        // on the list itself, opened from the trip.
        final maker = InkMakers.instance.of(row.id);
        (maker == null || maker == me ? onList : byOthers).add(row.id);
      }
      // Every line that was on the trip and is still on its list stays.
      final basket = {...mine, ...onTrip};
      final open = rows
          .where((i) => !i.checked || basket.contains(repo.resolveItemId(i.id)))
          .toList()
        ..sort((a, b) => a.position.compareTo(b.position));
      // A chosen store's aisles order the trip; without one, the walk
      // learned from earlier trips does.
      final walked = ref.read(selectedStoreIdProvider) == null
          ? _walk.order(open, _kindOf)
          : open;
      if (walked.isNotEmpty) itemsByList[list.id] = walked;
    }
    if (!mounted || !_loadGuard.isCurrent(request)) return lists.isNotEmpty;
    // This person's own ticks change the copy too; a housemate's untick of
    // one of them is told by the row alone.
    if (onlyIfChanged &&
        onList.isEmpty &&
        mapEquals(aside, _aside) &&
        _shownOf(lists, itemsByList, byOthers) ==
            _shownOf(_lists, _itemsByList, _tickedByOthers) &&
        !itemsByList.values.any((items) =>
            items.any((i) => !i.checked && _checkedItemIds.contains(i.id)))) {
      return lists.isNotEmpty;
    }
    // With a store chosen, the items paint in their aisles, not under "Other"
    // and then again in their aisles. Grocery data still being installed (the
    // first open after an update) does not hold the trip back: it sorts once
    // that is done.
    final aisleRequest = _aisleGuard.begin();
    final groceryReady = ref.read(grocerySeedProvider).hasValue;
    final aisles = groceryReady ? await _aislesFor(itemsByList) : null;
    if (!mounted || !_loadGuard.isCurrent(request)) return lists.isNotEmpty;

    // A line made here has another id once its create syncs: what the trip
    // remembers about it (ticked, folding away) follows it there.
    final shownAs = {
      for (final items in itemsByList.values)
        for (final item in items) repo.resolveItemId(item.id): item.id,
    };
    String? shown(String id) => shownAs[repo.resolveItemId(id)];
    void follow(Set<String> ids) {
      final now = ids.map(shown).nonNulls.toList();
      ids
        ..clear()
        ..addAll(now);
    }

    setState(() {
      _lists
        ..clear()
        ..addAll(lists);
      _itemsByList
        ..clear()
        ..addAll(itemsByList);
      _aside
        ..clear()
        ..addAll(aside);
      follow(_checkedItemIds);
      follow(_leaving);
      for (final id in [..._tickedAt.keys]) {
        final now = shown(id) ?? id;
        if (now != id) _tickedAt[now] = _tickedAt.remove(id)!;
      }
      final order = [for (final id in _tickOrder) shown(id) ?? id];
      _tickOrder
        ..clear()
        ..addAll(order);
      // Items that left the trip (deleted) have dropped out of the basket,
      // and so does one a housemate un-ticked.
      final uncheckedIds = {
        for (final items in itemsByList.values)
          for (final item in items)
            if (!item.checked && !_saving.containsKey(item.id)) item.id,
      };
      _checkedItemIds
        ..removeWhere(uncheckedIds.contains)
        ..addAll(onList);
      _noteArrivals(byOthers.difference(_tickedByOthers));
      // What this person ticked or took back while the rows were read is
      // theirs.
      _tickedByOthers
        ..clear()
        ..addAll(byOthers.where(
            (id) => !_checkedItemIds.contains(id) && !_saving.containsKey(id)));
      if (aisles != null && _aisleGuard.isCurrent(aisleRequest)) {
        _aisleByItemId = aisles;
      }
      _hasHousehold = true;
      _isLoading = false;
      _error = null;
    });
    final wordsToResolve = itemsByList.values.any((items) => items.any((i) =>
        i.canonicalItemId == null &&
        !_canonicalByWords.containsKey(_wordsKey(i.name))));
    if (!groceryReady || wordsToResolve) unawaited(_recomputeAisles());
    _syncLiveActivity();
    _announcer.lists(itemsByList.keys);
    if (itemsByList.isNotEmpty && !_tripFinished) _announcer.start();
    _followCache(repo, groupId);
    return lists.isNotEmpty;
  }

  /// The list the trip began with first, then the ones used last. Kept as it
  /// first stood; a list that comes later goes to the end.
  void _putInOrder(List<ItemList> lists, Map<String, List<ListItem>> rowsOf) {
    DateTime touched(ItemList list) => [
          list.updatedAt,
          for (final row in rowsOf[list.id]!) row.updatedAt,
        ].reduce((a, b) => a.isAfter(b) ? a : b);
    int place(ItemList list) {
      if (list.id == widget.startListId) return -1;
      final at = _order.indexOf(list.id);
      return at < 0 ? _order.length : at;
    }

    final lastUse = {for (final list in lists) list.id: touched(list)};
    lists.sort((a, b) {
      final byPlace = place(a).compareTo(place(b));
      return byPlace != 0 ? byPlace : lastUse[b.id]!.compareTo(lastUse[a.id]!);
    });
    _order
      ..clear()
      ..addAll([for (final list in lists) list.id]);
  }

  Future<void> _takeAlong(String listId) async {
    final groupId = _groupId;
    if (groupId == null) return;
    MomentDirector.of(context).touch();
    _taken.add(listId);
    final repo = await ref.read(listRepositoryProvider.future);
    if (!mounted) return;
    await _showCachedTrip(repo, groupId, _loadGuard.begin());
  }

  /// The household's other lists with something open, under the trip.
  Widget _otherLists() {
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          MitlistSpacing.md, MitlistSpacing.lg, MitlistSpacing.md, 0),
      child: RowGroup(
        title: l10n.shoppingTripOtherLists,
        children: [
          for (final MapEntry(key: id, value: open) in _aside.entries)
            LinkRow(
              key: ValueKey('trip-aside-$id'),
              label: _listName(id),
              value: l10n.listOpenCount(open),
              expanded: false,
              onTap: () => _takeAlong(id),
            ),
        ],
      ),
    );
  }

  /// A housemate's ticks arrive with their name for a moment, as on the list.
  void _noteArrivals(Set<String> ids) {
    for (final id in ids) {
      final maker = InkMakers.instance.of(id);
      if (maker != null) _arrivals[id] = maker;
    }
    if (_arrivals.isEmpty) return;
    _arrivalsOver?.cancel();
    _arrivalsOver = Timer(MitlistAnimations.inkArrivalName, _arrivals.clear);
  }

  /// Canonical ids resolved from the words of unlinked items, kept for the
  /// session so a refresh, a change of store or the next trip does not
  /// resolve the same words again.
  Map<String, String?> get _canonicalByWords =>
      ref.read(_tripCanonicalByWordsProvider);

  String _wordsKey(String name) =>
      '${_groupId ?? ''}|${name.trim().toLowerCase()}';

  /// Re-sorts the trip after the store changes, or once the words of
  /// unlinked items are resolved.
  Future<void> _recomputeAisles() async {
    await _resolveWords(_itemsByList);
    if (!mounted) return;
    final request = _aisleGuard.begin();
    final result = await _aislesFor(_itemsByList);
    if (result == null || !mounted || !_aisleGuard.isCurrent(request)) return;
    if (result.isEmpty && _aisleByItemId.isEmpty) return;
    setState(() => _aisleByItemId = result);
  }

  /// Resolves the words of items with no canonical link, for [_aislesFor]:
  /// free-entered items sort by what they were typed as.
  Future<void> _resolveWords(Map<String, List<ListItem>> itemsByList) async {
    final groupId = _groupId;
    if (groupId == null || ref.read(selectedStoreIdProvider) == null) return;
    final items = [for (final items in itemsByList.values) ...items];
    final unresolved = [
      for (final item in items)
        if (item.canonicalItemId == null &&
            !_canonicalByWords.containsKey(_wordsKey(item.name)))
          item,
    ];
    if (unresolved.isEmpty) return;
    await ref.read(grocerySeedProvider.future);
    if (!mounted) return;
    final resolver = ref.read(canonicalResolverServiceProvider);
    final ctx = await resolver.prepareContext(groupId);
    for (final item in unresolved) {
      final key = _wordsKey(item.name);
      if (_canonicalByWords.containsKey(key)) continue;
      final read = await resolver.resolve(item.name, groupId, context: ctx);
      // A mere likeness says less than the kind of thing the words say.
      _canonicalByWords[key] = read.score < CanonicalResolverService.links
          ? null
          : read.canonicalItemId;
    }
  }

  /// Resolves each open item to an aisle for the selected store so the trip can
  /// be walked in shopping-path order. Runs off the canonical graph + global
  /// store layout; items that don't resolve fall into an "Other" bucket, and
  /// so does an item with no link until [_resolveWords] has read its words.
  /// Empty with no store chosen; null once the screen has gone.
  Future<Map<String, _ItemAisle>?> _aislesFor(
    Map<String, List<ListItem>> itemsByList,
  ) async {
    final storeId = ref.read(selectedStoreIdProvider);
    final groupId = _groupId;
    if (storeId == null || groupId == null) return const {};

    await ref.read(grocerySeedProvider.future);
    if (!mounted) return null;
    final db = ref.read(appDatabaseProvider);
    // The store's whole layout in two reads, the household's own aisles first
    // so they win over the shipped ones, instead of a read per item.
    final layout = [
      ...await db.getStoreAisles(groupId: groupId, storeId: storeId),
      ...await db.getStoreAisles(groupId: kGlobalGroupId, storeId: storeId),
    ];
    final rowByCanonicalId = <String, StoreAislesTableData>{};
    for (final row in layout) {
      rowByCanonicalId.putIfAbsent(row.canonicalItemId, () => row);
    }

    final items = [for (final items in itemsByList.values) ...items];
    // Prefer the canonical link stored on the item (set when added from a
    // suggestion — e.g. "Pringles" → potato_chips) so a preserved brand
    // name still sorts into the right aisle; else the words it was typed
    // with, as resolved before.
    final result = <String, _ItemAisle>{};
    final pending = <String, String>{}, kinds = <String, String>{};
    for (final item in items) {
      final canonicalId =
          item.canonicalItemId ?? _canonicalByWords[_wordsKey(item.name)];
      if (canonicalId == null) {
        final kind = Words.shipped.kindOf(item.name, lang: groceryDisplayLang);
        if (kind.isNotEmpty) kinds[item.id] = kind;
        continue;
      }
      final row = rowByCanonicalId[canonicalId];
      if (row != null && row.aisle.isNotEmpty) {
        result[item.id] = _ItemAisle(row.aisle, row.sortOrder);
      } else {
        pending[item.id] = canonicalId;
      }
    }

    // Shipped layouts list only a few hundred items per store. Anything not
    // listed walks with its category: it joins the aisle where most of that
    // category's listed items are, instead of piling up under "Other".
    if ((pending.isNotEmpty || kinds.isNotEmpty) && layout.isNotEmpty) {
      final categoryById = {
        for (final item in await db.getCanonicalItemsByIds({
          for (final row in layout) row.canonicalItemId,
          ...pending.values,
        }))
          item.id: item.category,
      };
      final categoryAisles = _categoryAisles(layout, categoryById);
      for (final MapEntry(key: item, value: id) in pending.entries) {
        kinds[item] = categoryById[id] ?? '';
      }
      for (final MapEntry(key: item, value: kind) in kinds.entries) {
        if (categoryAisles[kind] case final aisle?) result[item] = aisle;
      }
    }
    return result;
  }

  /// For each category, the aisle holding most of its items in this store's
  /// layout (household overrides included), at that aisle's first position.
  static Map<String, _ItemAisle> _categoryAisles(
    List<StoreAislesTableData> layout,
    Map<String, String> categoryById,
  ) {
    final votes = <String, Map<String, int>>{};
    final firstSort = <String, int>{};
    for (final row in layout) {
      final category = categoryById[row.canonicalItemId];
      if (category == null || category.isEmpty || row.aisle.isEmpty) continue;
      final counts = votes.putIfAbsent(category, () => {});
      counts[row.aisle] = (counts[row.aisle] ?? 0) + 1;
      final sort = firstSort[row.aisle];
      if (sort == null || row.sortOrder < sort) {
        firstSort[row.aisle] = row.sortOrder;
      }
    }
    return {
      for (final entry in votes.entries)
        entry.key: () {
          final aisle = entry.value.entries
              .reduce((a, b) => b.value > a.value ? b : a)
              .key;
          return _ItemAisle(aisle, firstSort[aisle] ?? 100000);
        }(),
    };
  }

  /// Groups all open items by aisle, ordered by shopping path. Items without a
  /// known aisle for this store collect under "Other" at the end.
  List<_AisleGroup> _buildAisleGroups(String otherAisle) {
    final byAisle = <String, _AisleGroup>{};
    for (final items in _itemsByList.values) {
      for (final item in items) {
        final info = _aisleByItemId[item.id];
        final name = info?.aisle ?? otherAisle;
        final sort = info?.sortOrder ?? 100000;
        final group = byAisle.putIfAbsent(
          name,
          () => _AisleGroup(name, sort, []),
        );
        group.items.add(item);
        // A group sorts by its earliest item on the shopping path.
        if (sort < group.sortOrder) {
          byAisle[name] = _AisleGroup(name, sort, group.items);
        }
      }
    }
    final groups = byAisle.values.toList()
      ..sort((a, b) {
        if (a.aisle == otherAisle) return 1;
        if (b.aisle == otherAisle) return -1;
        return a.sortOrder.compareTo(b.sortOrder);
      });
    for (final g in groups) {
      g.items.sort((x, y) {
        final sx = _aisleByItemId[x.id]?.sortOrder ?? 100000;
        final sy = _aisleByItemId[y.id]?.sortOrder ?? 100000;
        return sx.compareTo(sy);
      });
    }
    return groups;
  }

  /// Ticks or un-ticks an item and saves it at once, offline-first like a
  /// tick on the list itself. The line stays on the trip either way.
  Future<void> _toggleItem(String itemId) async {
    String? listId;
    for (final entry in _itemsByList.entries) {
      if (entry.value.any((i) => i.id == itemId)) listId = entry.key;
    }
    if (listId == null) return;
    if (_leaving.contains(itemId)) return;
    final checked = !_isDone(itemId);
    final byOther = _tickedByOthers.remove(itemId);
    // Said to the rest of the app too: the list draws it in the same hand.
    InkMakers.instance.note(
        itemId, checked ? ref.read(currentUserIdProvider).valueOrNull : null);
    final tickedAt = checked ? clock.now() : _tickedAt.remove(itemId);
    if (checked) _tickedAt[itemId] = tickedAt!;
    // Drawn in the person's hand like a tick on the list itself; its
    // haptic plays as the pen lifts (plan 072). An untick is a touch.
    final director = MomentDirector.of(context);
    if (checked) {
      _tickSpeed[itemId] = director
          .play(ItemTicked(itemId),
              reduceMotion: !MitlistAnimations.enabled(context))
          .speed;
    } else {
      director.touch();
    }
    checked ? _checkedItemIds.add(itemId) : _checkedItemIds.remove(itemId);
    _ticks.value++;
    checked ? _tickOrder.add(itemId) : _tickOrder.remove(itemId);
    _syncLiveActivity();
    _tripFinished = false;
    _announcer.ticked();
    _saving[itemId] = (_saving[itemId] ?? 0) + 1;
    try {
      final repo = await ref.read(listRepositoryProvider.future);
      await repo.updateItemOfflineFirst(
        listId,
        itemId,
        UpdateListItemRequest(checked: checked),
      );
      if (!checked && tickedAt != null) {
        // A tick taken back was not a purchase. One already sent stays.
        await repo.withdrawQueuedPurchases([itemId], since: tickedAt);
      }
    } catch (e) {
      if (checked) _tickedAt.remove(itemId);
      if (!mounted) return;
      if (byOther) {
        _tickedByOthers.add(itemId);
      } else {
        checked ? _checkedItemIds.remove(itemId) : _checkedItemIds.add(itemId);
      }
      _ticks.value++;
      _syncLiveActivity();
      AppToast.error(
          context, friendlyErrorMessage(e, AppLocalizations.of(context)!));
    } finally {
      final left = _saving[itemId]! - 1;
      left == 0 ? _saving.remove(itemId) : _saving[itemId] = left;
    }
  }

  /// Takes over from the device's copy of the lists which lines an expense has
  /// come to cover since the trip was read (a housemate's "Generate expense"
  /// meanwhile), or no longer does.
  Future<void> _readCovered() async {
    try {
      final repo = await ref.read(listRepositoryProvider.future);
      for (final MapEntry(key: listId, value: items)
          in _itemsByList.entries.toList()) {
        final coveredBy = {
          for (final row in await repo.getItemsByListOnce(listId))
            repo.resolveItemId(row.id): row.generatedExpenseId,
        };
        for (var i = 0; i < items.length; i++) {
          final id = repo.resolveItemId(items[i].id);
          if (!coveredBy.containsKey(id)) continue;
          items[i] = items[i].coveredBy(coveredBy[id]);
        }
      }
    } catch (e, st) {
      // The trip ends on what it knew.
      reportSilentFailure(e, st);
    }
  }

  /// Wraps the trip up. Every tick is already saved, so this only closes it:
  /// the ticked lines fold away where they are, the Live Activity ends, and
  /// one toast says what was bought and offers to log what it cost.
  Future<void> _finishTrip() async {
    if (_leaving.isNotEmpty || _finishing) return;
    if (_checkedItemIds.isEmpty) {
      // Housemates got it all: nothing of this person's to count or to pay.
      if (_tickedByOthers.isEmpty) return;
      _tripFinished = true;
      _announcer.stop();
      _endLiveActivity(0);
      setState(() => _leaving.addAll(_tickedByOthers));
      return;
    }
    _finishing = true;
    try {
      await _readCovered();
    } finally {
      _finishing = false;
    }
    if (!mounted || _checkedItemIds.isEmpty || _leaving.isNotEmpty) return;
    var count = 0;
    var totalCents = 0;
    final listIds = <String>{};
    // The priced lines the expense pays for (plans/072): not those an
    // expense already covers.
    final pricedIds = <String>[];
    for (final entry in _itemsByList.entries) {
      for (final item in entry.value) {
        if (_checkedItemIds.contains(item.id)) {
          count++;
          totalCents += item.unpaidCents;
          listIds.add(entry.key);
          if (item.unpaidCents > 0) pricedIds.add(item.id);
        }
      }
    }
    _learnWalk();
    _tripFinished = true;
    _announcer.stop();
    // One list names the expense; a trip across lists leaves it to the person.
    final description = listIds.length == 1 ? _listName(listIds.single) : null;
    final shopping = _lists
        .where((l) => listIds.contains(l.id))
        .every((l) => l.type == 'shopping');
    _endLiveActivity(totalCents);
    // The lines stay ticked while they fold.
    setState(() => _leaving
      ..addAll(_checkedItemIds)
      ..addAll(_tickedByOthers));
    _tickedAt.clear();
    final l10n = AppLocalizations.of(context)!;
    // The trip is closed (plan 072, tier 2): its one haptic, and its words
    // when the day's words allow; else the plain count.
    final play = MomentDirector.of(context).play(
      TripFinished(listIds.length == 1 ? listIds.single : 'trip'),
      reduceMotion: !MitlistAnimations.enabled(context),
    );
    final total = formatCurrency(totalCents, _currency);
    // The bar counted what housemates got too, but the money is this
    // person's basket: with both, only the money is said.
    final together = _tickedByOthers.isNotEmpty;
    final gone = count + _tickedByOthers.length;
    // The toast outlives the trip: its action opens over whatever screen
    // the person has gone on to.
    final navigator = Navigator.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final groupId = _groupId;
    // Every trip ends at the till, priced or not: offer the expense straight
    // away, with the total when the items carried prices.
    AppToast.success(
      context,
      totalCents > 0
          ? (play.words && !together
              ? l10n.momentTripFinished(count, total)
              : l10n.shoppingTripItemsWorthDone(total))
          : play.words
              ? l10n.momentTripFinishedNoTotal(gone)
              : l10n.shoppingTripItemsDone(gone),
      haptic: false,
      actionLabel: l10n.shoppingTripAddExpense,
      onAction: () {
        // Signed out meanwhile: there is no screen left to open it over.
        if (!navigator.mounted) return;
        ExpenseCreationSheet.show(
          navigator.context,
          initialDescription: description,
          initialAmount: totalCents > 0
              ? deviceDecimalText(
                  totalCents / 100, currencyDecimalDigits(_currency))
              : null,
          initialCategory: shopping ? 'groceries' : null,
          listItemIds: pricedIds,
          onCreated: (expense) => unawaited(
              _noteTripShop(container, groupId, expense, description)),
        );
      },
    );
  }

  /// The trip's expense is in (plans/072): Money's balance says where it
  /// came from on the next visit, as after "Split this shop" ("+ Groceries,
  /// Tuesday"). One list names it; a trip across lists says what the person
  /// called the expense.
  static Future<void> _noteTripShop(ProviderContainer container,
      String? groupId, Expense expense, String? listName) async {
    if (groupId == null) return;
    try {
      final me = await container.read(currentUserIdProvider.future);
      if (me == null) return;
      await ShopThreadNote.save(
        await SharedPreferences.getInstance(),
        userId: me,
        groupId: groupId,
        note: ShopThreadNote(
          expenseId: expense.id,
          listName: listName ?? expense.description,
          at: clock.now(),
        ),
      );
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  /// The kind of item a line is (produce, dairy...), from its catalog link or
  /// its words; '' when neither says.
  static String _kindOf(ListItem item) =>
      itemGlyphFor(canonicalItemId: item.canonicalItemId, name: item.name)
          ?.glyph
          .category ??
      Words.shipped.kindOf(item.name, lang: groceryDisplayLang);

  /// The order of this trip's ticks teaches the walk, when no store's own
  /// aisles were ordering the trip.
  void _learnWalk() {
    final groupId = _groupId;
    if (groupId == null || ref.read(selectedStoreIdProvider) != null) return;
    final byId = {
      for (final items in _itemsByList.values)
        for (final item in items) item.id: item,
    };
    _walk = _walk.learn([
      for (final id in _tickOrder)
        if (byId[id] case final item?) _kindOf(item),
    ]);
    _tickOrder.clear();
    unawaited(_walk.save(groupId));
  }

  /// The trip's empty state: make a shopping list, put something on it, and
  /// come back to a trip that has items to shop for.
  Future<void> _createList() async {
    MomentDirector.of(context).touch();
    await createListAndOpen(context, initialType: 'shopping');
    if (mounted) await _load();
  }

  /// A finished line has folded away: it leaves the trip. Once the last
  /// one has, the trip is read back from the cache (the ticks are saved).
  void _lineLeft(String itemId) {
    if (!_leaving.contains(itemId)) return;
    void drop() {
      if (!mounted || !_leaving.remove(itemId)) return;
      setState(() {
        _checkedItemIds.remove(itemId);
        _tickedByOthers.remove(itemId);
        for (final items in _itemsByList.values) {
          items.removeWhere((i) => i.id == itemId);
        }
        _itemsByList.removeWhere((_, items) => items.isEmpty);
      });
      if (_leaving.isEmpty) unawaited(_load());
    }

    // The fold's end can land inside a build: wait for the frame then.
    // Otherwise (the spring's last tick, reduced motion's post-frame) the
    // line goes in the next frame, not one later.
    if (WidgetsBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => drop());
    } else {
      drop();
    }
  }

  _TripLines get _lines => _TripLines(
        isDone: _isDone,
        ticks: _ticks,
        leaving: _leaving,
        onToggle: _toggleItem,
        onLeft: _lineLeft,
        currency: _currency,
        ink: _inkOf,
        kindOf: _kindOf,
      );

  /// Whose hand ticked a line, in the colour their badge has everywhere.
  LineInk _inkOf(ListItem item) {
    final groupId = _groupId;
    final members = groupId == null
        ? null
        : ref.read(boardMembersProvider(groupId)).valueOrNull;
    final me = ref.read(currentUserIdProvider).valueOrNull;
    final byOther = _tickedByOthers.contains(item.id);
    final arriving = byOther ? _arrivals[item.id] : null;
    String? name;
    for (final m in members ?? const <GroupMemberProfile>[]) {
      if (m.userId == arriving) name = m.displayName.trim().split(' ').first;
    }
    if (name?.isEmpty ?? false) name = null;
    return LineInk.of(
      makerId: byOther ? InkMakers.instance.of(item.id) : me,
      meId: me,
      own: !byOther,
      roster: [
        for (final m in members ?? const <GroupMemberProfile>[]) m.userId
      ],
      theme: Theme.of(context),
      speed: _tickSpeed[item.id] ?? 1,
      arrivalName: name,
      announcement: name == null
          ? null
          : AppLocalizations.of(context)!.momentTickedBy(item.name, name),
    );
  }

  String _listName(String listId) {
    final l10n = AppLocalizations.of(context)!;
    final list = _lists.cast<ItemList?>().firstWhere(
          (l) => l?.id == listId,
          orElse: () => null,
        );
    return list?.name ?? l10n.shoppingTripFallbackList;
  }

  int get _totalItems {
    return _itemsByList.values.fold(0, (sum, items) => sum + items.length);
  }

  int get _checkedCount => _checkedItemIds.length + _tickedByOthers.length;

  int get _checkedTotalCents {
    var cents = 0;
    for (final items in _itemsByList.values) {
      for (final item in items) {
        if (_checkedItemIds.contains(item.id)) {
          cents += item.unpaidCents;
        }
      }
    }
    return cents;
  }

  bool get _showBasketBar =>
      !_isLoading &&
      _hasHousehold &&
      _error == null &&
      _lists.isNotEmpty &&
      _totalItems > 0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;

    // Re-plan the aisle order whenever the chosen store changes.
    ref.listen<String?>(selectedStoreIdProvider, (_, __) => _recomputeAisles());
    if (_groupId case final groupId?) ref.watch(boardMembersProvider(groupId));

    return Scaffold(
      appBar: MitlistAppBar.titleText(
        l10n.shoppingTripAppBarTitle,
        actions: [
          IconButton(
            icon: const AppIcon(name: 'storeOutline'),
            tooltip: l10n.shoppingTripChooseStore,
            onPressed: () => showStorePicker(context),
          ),
        ],
      ),
      body: _buildBody(textTheme),
      bottomNavigationBar: _showBasketBar
          ? ValueListenableBuilder<int>(
              valueListenable: _ticks,
              builder: (context, _, __) => _BasketBar(
                checkedCount: _checkedCount,
                totalCount: _totalItems,
                totalCents: _checkedTotalCents,
                currency: _currency,
                onDone:
                    _checkedCount > 0 && _leaving.isEmpty ? _finishTrip : null,
              ),
            )
          : null,
    );
  }

  Widget _buildBody(TextTheme textTheme) {
    final l10n = AppLocalizations.of(context)!;
    if (_isLoading) {
      return _buildSkeleton();
    }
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
    if (_error != null) {
      return Center(
        child: AppEmptyState(
          title: l10n.commonSomethingWentWrong,
          description: _error,
          action: AppButton(
            variant: AppButtonVariant.outline,
            text: l10n.commonRetry,
            onPressed: _load,
          ),
        ),
      );
    }
    if (_lists.isEmpty) {
      return Center(
        child: AppEmptyState(
          title: l10n.shoppingTripNoLists,
          description: l10n.shoppingTripNoListsDesc,
          action: AppButton(
            text: l10n.shoppingTripCreateList,
            icon: const AppIcon(name: 'plus'),
            onPressed: _createList,
          ),
        ),
      );
    }
    if (_totalItems == 0) {
      final done = AppEmptyState(
        title: l10n.shoppingTripAllCaughtUp,
        description: l10n.shoppingTripAllCaughtUpDesc,
      );
      if (_aside.isEmpty) return Center(child: done);
      return ListView(children: [done, _otherLists()]);
    }

    final storeId = ref.watch(selectedStoreIdProvider);
    if (storeId != null) {
      return AppRefresh(onRefresh: _load, child: _buildAisleView());
    }

    return AppRefresh(
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
        itemCount: _itemsByList.length + (_aside.isEmpty ? 0 : 1),
        itemBuilder: (context, index) {
          if (index == _itemsByList.length) return _otherLists();
          final listId = _itemsByList.keys.elementAt(index);
          final items = _itemsByList[listId]!;
          final listName = _listName(listId);
          return _ListSection(
            // Started from it: the page is that list.
            listName: _itemsByList.length == 1 && widget.startListId == listId
                ? null
                : listName,
            items: items,
            lines: _lines,
            onTapList: () => context
                .pushNamed('listDetail', pathParameters: {'listId': listId}),
          );
        },
      ),
    );
  }

  /// Trip grouped by store aisle in shopping-path order. A header banner names
  /// the store and offers a tap target to change it.
  Widget _buildAisleView() {
    final l10n = AppLocalizations.of(context)!;
    final groups = _buildAisleGroups(l10n.aisleOther);
    final colorScheme = Theme.of(context).colorScheme;
    final storeName = ref.watch(storeCatalogProvider).maybeWhen(
          data: (stores) {
            final id = ref.read(selectedStoreIdProvider);
            for (final s in stores) {
              if (s.id == id) return s.name;
            }
            return null;
          },
          orElse: () => null,
        );

    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
      itemCount: groups.length + 1 + (_aside.isEmpty ? 0 : 1),
      itemBuilder: (context, index) {
        if (index == groups.length + 1) return _otherLists();
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(
              MitlistSpacing.md,
              0,
              MitlistSpacing.md,
              MitlistSpacing.sm,
            ),
            child: AppTap(
              ink: true,
              label:
                  '${storeName == null ? l10n.shoppingTripSortedByAisles : l10n.shoppingTripSortedByStoreAisles(storeName)}. ${l10n.shoppingTripChooseStore}',
              onTap: () => showStorePicker(context),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(
                  children: [
                    AppIcon(
                      name: 'storeOutline',
                      size: 18,
                      color: MitlistTones.of(context).primaryText,
                    ),
                    const SizedBox(width: MitlistSpacing.sm),
                    Expanded(
                      child: Text(
                        storeName == null
                            ? l10n.shoppingTripSortedByAisles
                            : l10n.shoppingTripSortedByStoreAisles(storeName),
                        style:
                            Theme.of(context).textTheme.labelMedium?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                      ),
                    ),
                    Text(
                      l10n.commonChange,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: MitlistTones.of(context).primaryText,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        final group = groups[index - 1];
        return _AisleSection(
          aisle: group.aisle,
          items: group.items,
          lines: _lines,
        );
      },
    );
  }

  Widget _buildSkeleton() {
    return ListView(
      padding: const EdgeInsets.all(MitlistSpacing.md),
      children: [
        const AppSkeleton(width: 140, height: 16),
        const SizedBox(height: MitlistSpacing.md),
        for (var i = 0; i < 8; i++)
          const Padding(
            padding: EdgeInsets.only(bottom: MitlistSpacing.md),
            child: Row(
              children: [
                AppSkeleton(width: 22, height: 22),
                SizedBox(width: MitlistSpacing.md),
                Expanded(
                  child: AppSkeleton(width: double.infinity, height: 14),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The bar under the trip: a thin progress line, how much is in the basket
/// (and what it cost, when items carry prices), and "Finish trip" within
/// thumb reach. Ticks are saved as they happen, so finishing is optional.
class _BasketBar extends StatelessWidget {
  const _BasketBar({
    required this.checkedCount,
    required this.totalCount,
    required this.totalCents,
    required this.currency,
    required this.onDone,
  });

  final int checkedCount;
  final int totalCount;
  final int totalCents;
  final String currency;
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final disableAnimations = MediaQuery.of(context).disableAnimations;
    final fraction =
        totalCount == 0 ? 0.0 : (checkedCount / totalCount).clamp(0.0, 1.0);
    final countStyle = TextStyle(
      fontFamily: MitlistTypography.bodyFamily,
      fontFeatures: const [FontFeature.tabularFigures()],
      fontSize: 20,
      fontWeight: FontWeight.w700,
      height: 1.0,
      color: checkedCount > 0
          ? MitlistTones.of(context).primaryText
          : colorScheme.onSurfaceVariant,
    );
    final priceSuffix =
        totalCents > 0 ? '  ·  ${formatCurrency(totalCents, currency)}' : '';

    return DecoratedBox(
      decoration: BoxDecoration(color: colorScheme.surface),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The count under it says it in words.
            ExcludeSemantics(
              child: SizedBox(
                height: 4,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: ColoredBox(color: colorScheme.outlineVariant),
                    ),
                    AnimatedFractionallySizedBox(
                      duration: disableAnimations
                          ? Duration.zero
                          : MitlistAnimations.medium,
                      curve: MitlistAnimations.easeEnter,
                      widthFactor: fraction,
                      heightFactor: 1,
                      alignment: Alignment.centerLeft,
                      child: ColoredBox(color: colorScheme.primary),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                MitlistSpacing.md,
                MitlistSpacing.sm,
                MitlistSpacing.md,
                MitlistSpacing.sm,
              ),
              // At large text (German at 200 % on a small phone) the button
              // takes its own line under the count instead of squeezing it.
              child: LayoutBuilder(builder: (context, constraints) {
                // The button keeps its label on one line; when the label,
                // the count and a little of the summary do not fit beside
                // each other, the button gets its own line.
                final scaler = MediaQuery.textScalerOf(context);
                double width(String text, TextStyle? style) => (TextPainter(
                      text: TextSpan(text: text, style: style),
                      textDirection: Directionality.of(context),
                      textScaler: scaler,
                      maxLines: 1,
                    )..layout())
                        .width;
                final needed = width('00', countStyle) +
                    MitlistSpacing.xs +
                    scaler.scale(96) +
                    MitlistSpacing.sm +
                    width(l10n.shoppingTripFinish, textTheme.labelLarge) +
                    2 * MitlistSpacing.space4 +
                    MitlistSpacing.xs;
                final stacked = needed > constraints.maxWidth;
                final summary = Text(
                  l10n.shoppingTripBasketBar(totalCount, priceSuffix),
                  maxLines: stacked ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                );
                final finish = AppButton(
                  key: const ValueKey('trip-finish'),
                  text: l10n.shoppingTripFinish,
                  onPressed: onDone,
                );
                final count = [
                  MitlistOdometer(value: checkedCount, textStyle: countStyle),
                  const SizedBox(width: MitlistSpacing.xs),
                  Expanded(child: summary),
                ];
                if (stacked) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      MergeSemantics(child: Row(children: count)),
                      const SizedBox(height: MitlistSpacing.sm),
                      finish,
                    ],
                  );
                }
                return Row(children: [
                  Expanded(child: MergeSemantics(child: Row(children: count))),
                  const SizedBox(width: MitlistSpacing.sm),
                  finish,
                ]);
              }),
            ),
          ],
        ),
      ),
    );
  }
}

/// A heading over a run of trip lines: a list's name (tap to open it) or a
/// store aisle.
class _TripHeading extends StatelessWidget {
  const _TripHeading({required this.title, this.icon, this.onTap});

  final String title;
  final String? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            if (icon != null) ...[
              AppIcon(name: icon!, size: 16, color: scheme.onSurfaceVariant),
              const SizedBox(width: MitlistSpacing.sm),
            ],
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            if (onTap != null)
              AppIcon(
                name: 'chevronRight',
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
          ],
        ),
      ),
    );
    if (onTap == null) return row;
    return AppTap(
      ink: true,
      onTap: onTap,
      child: row,
    );
  }
}

/// Trip lines read like the list itself; on a trip the whole line is the
/// target, since a hand holding a basket aims badly.
List<Widget> _tripLines(_TripLines lines, List<ListItem> items) => [
      for (final item in items)
        SettleCollapse(
          key: ValueKey(item.id),
          collapsed: lines.leaving.contains(item.id),
          onCollapsed: () => lines.onLeft(item.id),
          child: _TickWatch(
            ticks: lines.ticks,
            checked: () => lines.isDone(item.id),
            builder: (checked) => ListItemLine(
              item: item,
              category: lines.kindOf(item),
              checked: checked,
              currency: lines.currency,
              showPicture: true,
              ink: lines.ink(item),
              onToggle: (_) => lines.onToggle(item.id),
              onEdit: () => lines.onToggle(item.id),
            ),
          ),
        ),
    ];

/// What every trip line needs from the screen.
class _TripLines {
  const _TripLines({
    required this.isDone,
    required this.ticks,
    required this.leaving,
    required this.onToggle,
    required this.onLeft,
    required this.currency,
    required this.ink,
    required this.kindOf,
  });

  /// What sort of thing a line is, for the picture of one without its own.
  final String Function(ListItem item) kindOf;
  final bool Function(String itemId) isDone;
  final ValueListenable<int> ticks;
  final LineInk Function(ListItem item) ink;
  final Set<String> leaving;
  final ValueChanged<String> onToggle;
  final ValueChanged<String> onLeft;
  final String currency;
}

class _ListSection extends StatelessWidget {
  const _ListSection({
    required this.listName,
    required this.items,
    required this.lines,
    required this.onTapList,
  });

  /// Null where the page is one list and needs no heading.
  final String? listName;
  final List<ListItem> items;
  final _TripLines lines;
  final VoidCallback onTapList;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: MitlistSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (listName case final name?)
            _TripHeading(title: name, onTap: onTapList),
          ..._tripLines(lines, items),
        ],
      ),
    );
  }
}

/// A store-aisle section, in shopping-path order. Items may span several
/// source lists.
class _AisleSection extends StatelessWidget {
  const _AisleSection({
    required this.aisle,
    required this.items,
    required this.lines,
  });

  final String aisle;
  final List<ListItem> items;
  final _TripLines lines;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: MitlistSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _TripHeading(
            title: aisleLabel(AppLocalizations.of(context)!, aisle),
            icon: 'tagOutline',
          ),
          ..._tripLines(lines, items),
        ],
      ),
    );
  }
}

/// Rebuilds one trip line when its own tick changes, not when another
/// line's does: a tick redraws its line (plan 072, law 7).
class _TickWatch extends StatefulWidget {
  const _TickWatch({
    required this.ticks,
    required this.checked,
    required this.builder,
  });

  final ValueListenable<int> ticks;
  final bool Function() checked;
  final Widget Function(bool checked) builder;

  @override
  State<_TickWatch> createState() => _TickWatchState();
}

class _TickWatchState extends State<_TickWatch> {
  late bool _checked = widget.checked();

  @override
  void initState() {
    super.initState();
    widget.ticks.addListener(_onTick);
  }

  @override
  void didUpdateWidget(_TickWatch old) {
    super.didUpdateWidget(old);
    if (old.ticks != widget.ticks) {
      old.ticks.removeListener(_onTick);
      widget.ticks.addListener(_onTick);
    }
    _checked = widget.checked();
  }

  void _onTick() {
    final checked = widget.checked();
    if (checked != _checked) setState(() => _checked = checked);
  }

  @override
  void dispose() {
    widget.ticks.removeListener(_onTick);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_checked);
}
