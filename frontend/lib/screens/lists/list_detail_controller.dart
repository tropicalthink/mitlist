import 'dart:async';
import 'package:shared_preferences/shared_preferences.dart';
import '../../providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import '../../utils/thread_ledger.dart';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import '../../models/list_item_photo_models.dart';
import '../../models/list_models.dart';
import '../../providers/attachment_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/finance_provider.dart';
import '../../providers/group_provider.dart';
import '../../providers/grocery_provider.dart';
import '../../providers/list_provider.dart';
import '../../providers/outbox_provider.dart';
import '../../repositories/grocery_repository.dart';
import '../../repositories/list_repository.dart';
import '../../services/api_error_mapper.dart' show isGoneError;
import '../../services/background_uploads.dart';
import '../../services/group_service.dart';
import '../../services/list_service.dart';
import '../../services/response_cache_interceptor.dart';
import '../../services/restock_service.dart';
import '../../services/canonical_display.dart' show groceryDisplayLang;
import '../../services/learning_service.dart';
import '../../services/scan/everyday_groceries.dart';
import '../../services/sse_service.dart';
import '../../utils/live_events.dart';
import '../../services/scan/grocery_suggestion_service.dart';
import '../../services/scan/household_suggestion_engine.dart';
import '../../services/words/words.dart';
import '../../theme/animations.dart';
import '../../moments/ink_makers.dart';
import '../../moments/moment.dart';
import '../../moments/moment_director.dart';
import '../../utils/list_composer_parser.dart';
import '../../utils/list_line_match.dart';
import '../../services/scan/resolution/string_sim.dart';
import 'list_undo_stack.dart';
import '../../utils/connection_trouble.dart';
import '../../utils/silent_failure.dart';

/// What an [ListDetailController.addItem] call actually did, so the screen can
/// tell the user when the add landed on a row that was already there instead of
/// creating a new one.
enum AddItemOutcome {
  /// A new row was created.
  created,

  /// A checked-off row came back to the open section.
  restored,

  /// The name was already on the list, unchecked; nothing changed.
  alreadyOnList,

  /// An explicit amount was added on top of an existing open row.
  increased,
}

/// What an undo or redo did.
enum ListUndoOutcome {
  /// The step was applied.
  applied,

  /// A housemate changed or removed what the step would have changed, so it
  /// was left alone and dropped from the history.
  changedElsewhere,

  /// There was nothing to undo or redo (or another one is still running).
  nothing,
}

/// The result of [ListDetailController.undo] / [ListDetailController.redo].
class ListUndoResult {
  const ListUndoResult(this.outcome, {this.restoredCount = 0});

  static const ListUndoResult nothing = ListUndoResult(ListUndoOutcome.nothing);
  static const ListUndoResult changedElsewhere =
      ListUndoResult(ListUndoOutcome.changedElsewhere);

  final ListUndoOutcome outcome;

  /// Rows put back on the list (an undone delete or clear), so the screen can
  /// confirm a bulk restore.
  final int restoredCount;
}

/// Thrown by actions that need the server to have the list (generating an
/// expense from it) while the list was created offline and has not synced.
class ListNotSyncedException implements Exception {
  const ListNotSyncedException();
}

/// Thrown by Generate expense while a change to the list's items has failed
/// to save: the server's total would not be the one shown.
class ListChangesFailedException implements Exception {
  const ListChangesFailedException();
}

/// Owns all data + side-effect state for [ListDetailScreen]: the items stream,
/// photos, suggestions, the settle/collapse animation bookkeeping, and every
/// offline-first mutation. The screen keeps only BuildContext-bound concerns
/// (dialogs, snackbars, image picking, navigation, text fields) and listens to
/// this controller for rebuilds.
///
/// Mutation methods are intentionally UI-agnostic: they perform the write and
/// **throw** on failure so the screen can show the operation-specific message.
/// They do not own the re-entrancy guard — the screen wraps each user gesture
/// with its own `_isSaving` lock exactly as before, so the guard still spans
/// the full gesture (dialog input included).
class ListDetailController extends ChangeNotifier {
  ListDetailController({
    required this.ref,
    required String listId,
    String? initialListName,
    ItemList? initialList,
    List<ListItem> initialItems = const [],
    HouseholdSuggestionEngine? initialSuggestions,
  })  : _listId = listId,
        _suggestionEngine = initialSuggestions ?? HouseholdSuggestionEngine(),
        _listName = (initialListName != null && initialListName.isNotEmpty)
            ? initialListName
            : '' {
    // Handed over with the route (the first launch's list): the first frame
    // shows it, and the load refreshes it like any cached list.
    if (initialList != null) {
      _hasLocalSnapshot = true;
      _isLoading = false;
      _items.addAll(initialItems);
      if (initialList.name.isNotEmpty) _listName = initialList.name;
      _listType = initialList.type;
      _groupId = initialList.groupId;
    }
  }

  final WidgetRef ref;

  /// The list's id. A list created offline starts under a temporary id and
  /// moves to the server's once its create syncs; the controller follows that
  /// switch (see [ListRepository.listIdChanges]) so a screen opened on the
  /// temporary id keeps working across it.
  String get listId => _listId;
  String _listId;
  StreamSubscription<ListIdChange>? _listIdSub;
  StreamSubscription<String>? _deletedSub;

  /// Undo / redo history of this visit (the app bar arrows). Dropped with the
  /// controller when the person leaves the list.
  final ListUndoStack undoStack = ListUndoStack();

  /// Told when an item created on this device moves to its server id (its
  /// create synced, e.g. in the flush when the app is paused), synchronously
  /// and before the items stream shows the row under the new id.
  void Function(String from, String to)? onItemIdAdopted;

  /// Told the list's server id once it has one in place of the id this
  /// device made it under.
  void Function(String listId)? onListIdAdopted;
  final Map<String, String> _adoptedItemIds = {};

  /// When this visit ticked each item it still shows ticked, so taking the
  /// tick back takes back the purchase it recorded.
  final Map<String, DateTime> _tickedAt = {};

  /// The id [itemId] has now: the server's when it was created on this
  /// device and its create has synced during this visit.
  String currentItemId(String itemId) {
    var id = itemId;
    for (var hops = 0; hops < 4; hops++) {
      final next = _adoptedItemIds[id];
      if (next == null) break;
      id = next;
    }
    return id;
  }

  StreamSubscription<ListItemIdChange>? _itemIdSub;
  bool _replaying = false;

  /// True while a reminder change made here is still queued, so a refresh
  /// does not show the server's older value over it.
  bool _reminderQueued = false;

  bool _disposed = false;
  Future<void>? _loadFuture;

  bool _isLoading = true;
  bool _hasError = false;
  bool _gone = false;
  bool _hasLocalSnapshot = false;
  bool _refreshFailed = false;
  String _listName;
  final List<ListItem> _items = [];
  final Map<String, ListItem> _pendingCreates = {};

  /// The adds not stored yet, by the id their line is shown under. Storing can
  /// take many seconds (a browser still unpacking the catalog).
  final Map<String, Completer<ListUndoStep?>> _storing = {};

  /// Lines whose add is being undone: gone from the screen, not yet from the
  /// device.
  final Set<String> _takenBack = {};

  /// The id a row was first shown under, for rows whose id has since moved
  /// (a pending add saved locally, a local create synced to the server id).
  final Map<String, String> _rowKeys = {};
  StreamSubscription<List<ListItem>>? _itemsSub;
  GroceryRepository? _groceryRepo;
  ListService? _service;
  bool _dirty = false;

  /// True once this session added at least one item. Consumed on dispose to
  /// flush the server-side item-added digest, so housemates get their single
  /// summary notification right after the person leaves the list instead of
  /// after the server's idle-window fallback.
  bool _itemsAddedThisSession = false;
  bool _doneSectionExpanded = true;
  String? _groupId;
  String? _listType;
  DateTime? _remindAt;
  DateTime? _reminderSentAt;
  final HouseholdSuggestionEngine _suggestionEngine;
  Future<List<Product>>? _productCatalogFuture;
  Timer? _suggestDebounce;
  final Map<String, List<ListItemPhoto>> _photosByItemId = {};

  /// Photos picked on this screen and still on their way to the server
  /// (app-wide, so an upload outlives the screen); null until one is added
  /// or the list loads.
  BackgroundUploads? _uploads;

  /// The bytes of photos this visit attached, by attachment id: their lines
  /// paint from these, so a photo never waits on a download or on the
  /// server listing it.
  final Map<String, Uint8List> _sentPhotoBytes = {};
  final Set<String> _photoLoadAttempted = {};
  bool _batchPhotosSupported = true;
  bool _canonicalBackfillStarted = false;
  final Map<String, String> _categoryByCanonicalId = {};
  final Set<String> _resolvedCategoryIds = {};
  final Set<String> _categoryIdsInFlight = {};

  /// Max in-flight photo-metadata requests while hydrating a list's
  /// thumbnails (see [_loadPhotosForItems]).
  static const int _photoLoadConcurrency = 4;
  static const int _canonicalBackfillLimit = 20;

  /// Cap on already-on-the-list cards so they never crowd out the catalog and
  /// restock suggestions sharing the composer's single row.
  static const int _listItemSuggestionLimit = 3;
  String _groupCurrency = 'USD';
  String? _userId;

  /// Display names of the household roster, keyed by user id, so item rows can
  /// say who added them. Former members stay in the server roster, so an item
  /// from someone who since left still carries their name.
  Map<String, String> _memberNames = const {};

  /// Members who have not left; former ones stay in [_memberNames] so their
  /// items keep a name.
  int _activeMemberCount = 0;
  int _suggestGeneration = 0;

  /// Bumped instead of [notifyListeners] when only the composer suggestions
  /// change, so a keystroke rebuilds the suggestion cards without rebuilding
  /// the item list. The screen wraps the composer in a [ValueListenableBuilder]
  /// on this; the body keeps listening to the controller itself.
  final ValueNotifier<int> suggestionsRevision = ValueNotifier<int>(0);

  // Cached sorted sections — recomputed only when items or settle-state change.
  List<ListItem> _openItems = const [];
  List<ListItem> _doneItems = const [];
  bool _sectionsDirty = true;

  /// Checked items briefly held in the open section so the strike animation
  /// plays in place before the row collapses away into "Checked off".
  final Set<String> _settling = {};
  final Set<String> _collapsing = {};

  /// Lines that settled into Checked off one at a time this visit: their
  /// places among the open lines stay held, empty, so the lines below keep
  /// their index. The reorderable list keys each line by its index, so a
  /// shifted line would be built from nothing (plan 072, law 7). Dropped
  /// once no line is open.
  final Set<String> _held = {};
  List<ListItem> _slots = const [];
  List<int> _slotOpenIndex = const [];
  final Map<String, Timer> _settleTimers = {};

  /// Ticked lines whose mark has been seen: they fold away together as soon
  /// as nobody is about to touch the list ([_foldReady]).
  final Set<String> _ready = {};
  int _fingers = 0;
  Timer? _quiet;

  /// Told right before lines begin to fold away, while every line still
  /// stands where the person last saw it.
  VoidCallback? onFold;

  /// How long a freshly checked row rests in place before collapsing: the
  /// pen draws the tick and the strike (plan 072), then the line settles.
  /// A run of ticks plays faster (tempo), and so settles sooner.
  static Duration _settleHoldAt(double speed) => Duration(
      microseconds:
          (MitlistAnimations.inkSettleHold.inMicroseconds / speed).round());

  // ---- Ink (plan 072) --------------------------------------------------------

  /// Lines this visit ticked here: their marks are this person's.
  final Set<String> _ownMarks = {};

  /// The tempo each fresh mark plays at.
  final Map<String, double> _markSpeed = {};

  /// Marks that land without motion: a burst (Check all, many housemates'
  /// ticks arriving together).
  final Set<String> _stillMarks = {};

  /// Housemates' ticks arriving while the list is open, by item, with who.
  final Map<String, String> _arrivals = {};
  final Map<String, Timer> _arrivalTimers = {};

  /// Who ticked [itemId]: this person for their own ticks this visit, else
  /// what the server said; null when not known.
  String? makerOf(String itemId) =>
      tickedHere(itemId) ? _userId : InkMakers.instance.of(itemId);

  /// Whether [itemId]'s tick was made on this screen this visit. One since
  /// unticked and ticked again by a housemate is theirs.
  bool tickedHere(String itemId) =>
      _ownMarks.contains(itemId) &&
      (InkMakers.instance.of(itemId) ?? _userId) == _userId;

  /// The tempo [itemId]'s fresh mark plays at.
  double markSpeed(String itemId) => _markSpeed[itemId] ?? 1;

  /// Whether [itemId]'s mark lands without motion.
  bool markIsStill(String itemId) => _stillMarks.contains(itemId);

  /// The housemate whose tick on [itemId] is arriving now, or null.
  String? arrivingFrom(String itemId) => _arrivals[itemId];

  /// The household's member ids, for each person's ink colour.
  Iterable<String> get rosterIds => _memberNames.keys;

  /// Who no longer lives there: their ticks keep their ink, faded.
  Set<String> get formerIds => _formerIds;
  Set<String> _formerIds = const {};

  /// Notices housemates' ticks in a fresh read of the list: a line that was
  /// open and is now ticked, not by this device. A few arrive in their ink
  /// with their name, holding their place like a tick made here; more at
  /// once land without motion (plan 072, law 7).
  void _noticeArrivals(List<ListItem> before, List<ListItem> after) {
    if (before.isEmpty || _isLoading) return;
    final wasOpen = {
      for (final item in before)
        if (!item.checked) item.id,
    };
    final ticked = [
      for (final item in after)
        if (item.checked &&
            wasOpen.contains(item.id) &&
            !tickedHere(item.id) &&
            !_settling.contains(item.id))
          item.id,
    ];
    if (ticked.isEmpty) return;
    final director = ref.read(momentDirectorProvider);
    if (!director.arrivalsMove(ticked.length)) {
      _stillMarks.addAll(ticked);
      return;
    }
    for (final id in ticked) {
      final maker = InkMakers.instance.of(id);
      _stillMarks.remove(id);
      if (maker == null || maker == _userId) continue;
      director.play(HousemateTicked(id, maker));
      _arrivals[id] = maker;
      // Their line holds its place while their stroke draws and their name
      // is read, then settles like one ticked here.
      _settleTimers.remove(id)?.cancel();
      _settling.add(id);
      _settleTimers[id] = Timer(MitlistAnimations.inkArrivalName, () {
        _ready.add(currentItemId(id));
        _foldReady();
      });
      _arrivalTimers.remove(id)?.cancel();
      _arrivalTimers[id] = Timer(MitlistAnimations.inkArrivalName, () {
        _arrivals.remove(id);
        _arrivalTimers.remove(id);
      });
    }
  }

  // ---- Reactive getters -----------------------------------------------------

  bool get isLoading => _isLoading;
  bool get hasError => _hasError;

  /// The server has no such list (any more): deleted, or not this person's.
  bool get isGone => _gone;
  String get listName => _listName;
  List<ListItem> get items => List.unmodifiable(_items);
  bool get dirty => _dirty;
  bool get doneSectionExpanded => _doneSectionExpanded;
  String? get groupId => _groupId;
  String? get listType => _listType;

  /// Scheduled household reminder for this list, if any (server truth; not
  /// cached locally, so it appears once the detail fetch lands).
  DateTime? get remindAt => _remindAt;

  /// True while a reminder is scheduled and has not been delivered yet.
  bool get hasPendingReminder => _remindAt != null && _reminderSentAt == null;
  String? get userId => _userId;
  String get groupCurrency => _groupCurrency;

  /// Display name for [userId], or null when the roster has not loaded or
  /// does not know them.
  String? memberName(String? userId) =>
      userId == null ? null : _memberNames[userId];
  List<HouseholdSuggestion> get suggestions => _suggestionEngine.suggestions;

  /// The category of [item]: its linked thing's, else what its words say; ''
  /// until known.
  String categoryFor(ListItem item) => _listType != 'shopping'
      ? ''
      : _categoryByCanonicalId[item.canonicalItemId] ??
          Words.shipped.kindOf(item.name, lang: groceryDisplayLang);

  List<ListItemPhoto>? photosFor(String itemId) => _photosByItemId[itemId];

  /// A photo picked for [itemId] that is still on its way to the server
  /// (failed, when it needs a retry), shown from the device meanwhile.
  PendingPhoto? pendingPhotoFor(String itemId) =>
      _uploads?.of(currentItemId(itemId)).lastOrNull;

  /// The bytes [itemId]'s photo paints from: the one on its way, else the
  /// one this visit attached; null for a photo to show from the server.
  Uint8List? photoBytesFor(String itemId) {
    final pending = pendingPhotoFor(itemId);
    if (pending != null) return pending.bytes;
    final shown = _photosByItemId[itemId]?.firstOrNull;
    return shown == null ? null : _sentPhotoBytes[shown.attachmentId];
  }

  void retryPhoto(PendingPhoto photo) => _uploads?.retry(photo);

  BackgroundUploads _watchUploads() {
    final existing = _uploads;
    if (existing != null) return existing;
    final uploads = ref.read(backgroundUploadsProvider)..addListener(_notify);
    _uploads = uploads;
    return uploads;
  }

  bool isCollapsing(String itemId) => _collapsing.contains(itemId);

  /// A key that stays the same for one row on screen while its id moves from
  /// pending to local to the server's, so the row keeps its place and its
  /// motion instead of being rebuilt.
  String rowKeyFor(String itemId) => _rowKeys[itemId] ?? itemId;

  /// The reader's "Notify me" for this list, once the server has answered the
  /// open (plans/067); null offline, on an older server or before then.
  ListFollow? get follow => _follow;
  ListFollow? _follow;

  /// Tells the server the reader opened the list (in a household of more than
  /// eight that follows it for list notifications) and keeps their setting.
  Future<void> _noteOpened(ListService service) async {
    if (ListRepository.isLocalListId(listId)) return;
    try {
      final follow = await service.listOpened(listId);
      if (_disposed || follow == null) return;
      _follow = follow;
      _notify();
    } catch (_) {
      // Best-effort: without an answer the menu simply has no switch.
    }
  }

  /// Turns the reader's "Notify me" for this list on or off; puts it back and
  /// rethrows when the server refuses.
  Future<void> setNotify(bool notify) async {
    final service = _service;
    final before = _follow;
    if (service == null || before == null) return;
    _follow = ListFollow(notify: notify, bigHousehold: before.bigHousehold);
    _notify();
    try {
      final after = await service.setListNotify(listId, notify);
      if (_disposed) return;
      _follow = after;
      _notify();
    } catch (_) {
      if (_disposed) rethrow;
      _follow = before;
      _notify();
      rethrow;
    }
  }

  /// True once the initial load has resolved the list service — guards actions
  /// (cost summary) that should no-op silently before the list is ready.
  bool get isReady => _service != null;

  @override
  void dispose() {
    _disposed = true;
    for (final timer in _arrivalTimers.values) {
      timer.cancel();
    }
    if (_itemsAddedThisSession && !ListRepository.isLocalListId(listId)) {
      // Leaving the list ends the adding session: release the notification
      // digest now. Best-effort — the service logs and swallows failures, and
      // the server's idle window still delivers if this never arrives (also
      // the path for a list that has not reached the server yet).
      unawaited(_service?.flushListNotifications(listId));
    }
    unawaited(_listIdSub?.cancel());
    unawaited(_deletedSub?.cancel());
    unawaited(_itemIdSub?.cancel());
    unawaited(_peopleSub?.cancel());
    _uploads?.removeListener(_notify);
    undoStack.dispose();
    for (final timer in _settleTimers.values) {
      timer.cancel();
    }
    _quiet?.cancel();
    _suggestDebounce?.cancel();
    _itemsSub?.cancel();
    _groceryRepo?.detachSse();
    suggestionsRevision.dispose();
    super.dispose();
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  void _bumpSuggestions() {
    if (_disposed) return;
    suggestionsRevision.value++;
  }

  // ---- Load & live data -----------------------------------------------------

  Future<void> load() {
    final active = _loadFuture;
    if (active != null) return active;

    late final Future<void> operation;
    operation = _performLoad().whenComplete(() {
      if (identical(_loadFuture, operation)) _loadFuture = null;
    });
    _loadFuture = operation;
    return operation;
  }

  Future<void> _performLoad() async {
    // Photos still on their way from an earlier visit show on their lines.
    _watchUploads();
    // A refresh must never blank a usable local snapshot. The refresh
    // indicator already communicates activity when content is on screen.
    _isLoading = !_hasLocalSnapshot && _items.isEmpty;
    _hasError = false;
    _gone = false;
    _refreshFailed = false;
    _notify();

    // Composer suggestions match against the on-device canonical grocery/alias
    // tables, which only get populated by this seed load. `lists_screen` and
    // `scanner_screen` trigger it too, but a list opened without visiting
    // those first (deep link, hub shortcut) would otherwise never seed it and
    // suggestions would silently stay empty forever. Idempotent + no-op once
    // seeded, so firing it unconditionally here is cheap.
    unawaited(ref.read(grocerySeedProvider.future).catchError((Object _) {}));

    try {
      final service = await ref.read(listServiceProviderAsync.future);
      _service = service;
      unawaited(_noteOpened(service));
      final repo = await ref.read(listRepositoryProvider.future);

      _followListId(repo);
      _followItemIds(repo);
      await _watchItems(repo);

      // The cached list and its rows in one read, beside the reminder still
      // queued here: the rows show a frame into the push.
      final (cached, queuedReminder) = await (
        repo.getListWithItemsOnce(listId),
        _queuedReminder(repo),
      ).wait;
      if (_disposed) return;
      final cachedList = cached.list;
      final shownBefore = _hasLocalSnapshot;
      _hasLocalSnapshot = shownBefore || cachedList != null;
      _sectionsDirty = true;
      _items
        ..clear()
        ..addAll(cached.items);
      // A list this device has not read yet (just joined, a new phone) is
      // loading, not empty: only a count of 0 says there is nothing on it.
      _isLoading =
          cached.items.isEmpty && !shownBefore && cachedList?.itemCount != 0;
      _listType = cachedList?.type;
      if (cachedList != null) {
        if (cachedList.name.isNotEmpty) _listName = cachedList.name;
        _groupId = cachedList.groupId;
      }
      _applyQueuedReminder(queuedReminder);
      _notify();
      if (_listType == 'shopping') {
        unawaited(_ensureGroceryCategories());
      }
      // An add made before the refresh answers still records its author.
      unawaited(_adoptSavedUser());

      if (ListRepository.isLocalListId(listId)) {
        // Created on this device and not on the server yet: the cache is the
        // whole list, and there is nothing to fetch until its create syncs.
        _isLoading = false;
        // An address from another phone, or from before a sign-out: nothing
        // here has such a list, and nothing written on it could be kept.
        _gone = cachedList == null && !shownBefore;
        _hasLocalSnapshot = !_gone;
        _notify();
        final groupId = _groupId;
        if (groupId != null) await _loadHouseholdContext(repo, groupId);
        return;
      }

      // Who lives here needs nothing of the list's own answer.
      final savedGroupId = _groupId;
      if (savedGroupId != null) unawaited(_loadPeople(savedGroupId));

      // Refresh list + items in background; stream will update.
      ItemList? list;
      try {
        list = await repo.refreshListDetail(listId) ??
            await service.getList(listId);
      } catch (e) {
        _gone = isGoneError(e);
        // Offline with the list cached: keep showing the cache, quietly.
        // Anything else (or offline with nothing to show) is a real failure.
        if (!isConnectionTrouble(e) ||
            !(_hasLocalSnapshot || _items.isNotEmpty)) {
          rethrow;
        }
      }

      if (_disposed) return;
      _isLoading = false;
      _hasLocalSnapshot = true;
      if (list != null) {
        _groupId = list.groupId;
        _listName = list.name;
        _listType = list.type;
        if (!_reminderQueued) {
          _remindAt = list.remindAt;
          _reminderSentAt = list.reminderSentAt;
        }
        // The cached row carries any rename or type change still queued here,
        // which the server copy does not have yet.
        await _applyCachedListState(repo);
        if (_disposed) return;
      }
      _notify();
      final groupId = _groupId;
      if (groupId == null) return;
      unawaited(_backfillCanonicalLinks(repo, groupId));
      await _loadHouseholdContext(repo, groupId);
    } catch (e) {
      if (_disposed) return;
      _isLoading = false;
      final hasUsableContent = _hasLocalSnapshot || _items.isNotEmpty;
      _hasError = !hasUsableContent;
      _refreshFailed = hasUsableContent;
      _notify();
    }
  }

  /// Keeps [listId] pointing at the stored list when a list created offline
  /// syncs and moves to its server id. Best-effort: a repository without the
  /// hook (a test double) just keeps the id it was given.
  void _followListId(ListRepository repo) {
    if (_listIdSub != null) return;
    try {
      final now = repo.resolveListId(_listId);
      if (now != _listId) {
        _listId = now;
        onListIdAdopted?.call(now);
      }
      _listIdSub = repo.listIdChanges.listen((change) {
        if (_disposed || change.from != _listId) return;
        _moveToListId(repo, change.to);
      });
      _deletedSub = repo.listsDeletedElsewhere.listen((id) {
        if (_disposed || id != _listId) return;
        _gone = true;
        _notify();
      });
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  void _moveToListId(ListRepository repo, String to) {
    _listId = to;
    _gone = false;
    onListIdAdopted?.call(to);
    unawaited(_watchItems(repo));
    _notify();
  }

  /// Keeps the undo history pointing at items whose temporary id moved to
  /// the server's after their create synced. Best-effort like
  /// [_followListId].
  void _followItemIds(ListRepository repo) {
    if (_itemIdSub != null) return;
    try {
      _itemIdSub = repo.itemIdChanges.listen((change) {
        if (_disposed) return;
        _adoptItemId(change.from, change.to);
      });
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  void _adoptItemId(String from, String to) {
    if (_adoptedItemIds[from] == to) return;
    undoStack.remapItemId(from, to);
    _adoptedItemIds[from] = to;
    _rowKeys[to] = rowKeyFor(from);
    _moveMarks(from, to);
    final tickedAt = _tickedAt.remove(from);
    if (tickedAt != null) _tickedAt[to] = tickedAt;
    final photos = _photosByItemId.remove(from);
    if (photos != null) _photosByItemId[to] = photos;
    // Created just now: the server has no photos for it that this
    // screen did not attach itself.
    _photoLoadAttempted.add(to);
    // Before the watch stream drops the old row: the screen moves an
    // open edit over to the new id instead of closing it.
    onItemIdAdopted?.call(from, to);
  }

  /// A line ticked just now keeps its ink and its place under its new id.
  void _moveMarks(String from, String to) {
    for (final ids in [
      _ownMarks,
      _stillMarks,
      _settling,
      _ready,
      _collapsing,
      _held,
    ]) {
      if (ids.remove(from)) ids.add(to);
    }
    if (_markSpeed.remove(from) case final speed?) _markSpeed[to] = speed;
    if (_settleTimers.remove(from) case final timer?) _settleTimers[to] = timer;
  }

  /// The add shown as [pendingId] is the stored row [id]: an edit opened on it
  /// meanwhile goes with it.
  void _adoptPending(String pendingId, String id) {
    if (_adoptedItemIds[pendingId] == id) return;
    _adoptedItemIds[pendingId] = id;
    InkMakers.instance.moved(pendingId, id);
    _moveMarks(pendingId, id);
    if (!_disposed) onItemIdAdopted?.call(pendingId, currentItemId(id));
  }

  /// Follows what in [items] moved to the server's id before that was
  /// announced: a browser shows a write before it has stored it, and only
  /// then answers whoever wrote it. False when the list itself moved, and
  /// [items] are those of its old id.
  bool _followMovedRows(ListRepository repo, List<ListItem> items) {
    final here = {for (final item in items) item.id};
    final gone = [
      for (final item in _items)
        if (!here.contains(item.id) && !_pendingCreates.containsKey(item.id))
          item.id,
    ];
    if (gone.isEmpty) return true;
    final listNow = repo.resolveListId(_listId);
    if (listNow != _listId) {
      _moveToListId(repo, listNow);
      return false;
    }
    for (final id in gone) {
      final now = repo.resolveItemId(id);
      if (now != id) _adoptItemId(id, now);
    }
    return true;
  }

  Future<void> _watchItems(ListRepository repo) async {
    await _itemsSub?.cancel();
    _itemsSub = repo.watchItemsByList(listId).listen((items) {
      if (_disposed || !_followMovedRows(repo, items)) return;
      _sectionsDirty = true;
      _noticeArrivals(_items, items);
      if (items.isNotEmpty) _isLoading = false;
      _items
        ..clear()
        ..addAll(items);
      // A pending UI row stays visible until Drift publishes its local row.
      // Match on content + creation time because the repository owns the
      // durable temp id. Drift keeps whole seconds, so the stored row can
      // read as up to a second older than the pending one it replaces.
      _items.removeWhere((item) => _takenBack.contains(item.id));
      for (final pending in _pendingCreates.values) {
        final since = pending.createdAt.subtract(Duration(
            microseconds: pending.createdAt.microsecondsSinceEpoch %
                Duration.microsecondsPerSecond));
        bool isIt(ListItem item) =>
            !item.createdAt.isBefore(since) &&
            item.name == pending.name &&
            item.quantity == pending.quantity &&
            item.unit == pending.unit;
        if (_takenBack.contains(pending.id)) {
          _items.removeWhere(isIt);
        } else if (items.where(isIt).firstOrNull case final stored?) {
          _rowKeys.putIfAbsent(stored.id, () => pending.id);
          _adoptPending(pending.id, stored.id);
        } else {
          _items.add(pending);
        }
      }
      _notify();
      unawaited(_loadPhotosForItems(repo, items));
      unawaited(_ensureGroceryCategories());
    });
  }

  /// Name and type from the cached list row, and a reminder change still
  /// queued in the outbox, so a list opened offline (or from a link with no
  /// name attached) shows what this device last knew. Best-effort.
  Future<void> _applyCachedListState(ListRepository repo) async {
    try {
      final cachedList = await repo.getListOnce(listId);
      if (cachedList != null) {
        if (cachedList.name.isNotEmpty) _listName = cachedList.name;
        _listType = cachedList.type;
        _groupId ??= cachedList.groupId;
      }
      _applyQueuedReminder(await repo.queuedListReminder(listId));
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  /// The reminder change still queued here; best-effort.
  Future<({DateTime? remindAt})?> _queuedReminder(ListRepository repo) async {
    try {
      return await repo.queuedListReminder(listId);
    } catch (_) {
      return null;
    }
  }

  void _applyQueuedReminder(({DateTime? remindAt})? queued) {
    if (queued == null) return;
    _reminderQueued = true;
    _remindAt = queued.remindAt;
    _reminderSentAt = null;
  }

  /// Live updates and household context for the open list: SSE, the signed-in
  /// user, the household's currency and roster. Each read falls back to the
  /// last response the app cached, so this also works offline.
  Future<void> _loadHouseholdContext(
    ListRepository repo,
    String groupId,
  ) async {
    // Attach SSE so edits from other household members appear in real time.
    final sseService = ref.read(sseServiceProvider);
    repo.attachSse(sseService, groupId);
    // Someone who moves in while the list is open ticks and adds here at
    // once: with their own name and colour.
    _peopleSub ??= sseService.events.listen((e) {
      if (e.changesMembers && (e.isResync || e.groupId == groupId)) {
        unawaited(_loadRoster(groupId));
      }
    });
    // Grocery graph shares the same SSE stream: corrections/aisles from
    // other members invalidate the local graph live.
    Future<void> attachGrocerySse() async {
      if (_listType != 'shopping') return;
      try {
        await ref.read(grocerySeedProvider.future);
        if (_disposed) return;
        final GroceryRepository groceryRepo =
            _groceryRepo ?? await ref.read(groceryRepositoryProvider.future);
        _groceryRepo = groceryRepo;
        if (!_disposed) groceryRepo.attachSse(sseService, groupId);
      } catch (e, st) {
        reportSilentFailure(e, st);
      }
    }

    await Future.wait([attachGrocerySse(), _loadPeople(groupId)]);
    unawaited(_loadPhotosForItems(repo, _items));
  }

  StreamSubscription<SseEvent>? _peopleSub;
  Future<void>? _peopleLoad;
  String? _peopleGroupId;

  /// The signed-in user, the household's currency and its roster, side by
  /// side and once per household. Currency and roster paint the response
  /// cache's last answers, then the live ones.
  Future<void> _loadPeople(String groupId) {
    if (_peopleGroupId == groupId) return _peopleLoad!;
    _peopleGroupId = groupId;
    return _peopleLoad = Future.wait([
      _loadMe(),
      _savedThenLive(
        (service) => service.getGroup(groupId),
        (group) => _groupCurrency = group.currency,
      ),
      _loadRoster(groupId),
    ]);
  }

  Future<void> _loadRoster(String groupId) => _savedThenLive(
        (service) => service.listMembers(groupId),
        (members) {
          _memberNames = {for (final m in members) m.userId: m.displayName};
          _formerIds = {
            for (final m in members)
              if (!m.isActive) m.userId,
          };
          _activeMemberCount = members.where((m) => m.isActive).length;
        },
      );

  /// Names the signed-in user from the profile saved on this device.
  /// Who is adding: known once the load has read the saved user, else the
  /// signed-in person as the app already knows them (an add before that).
  /// Never waits.
  String? _authorNow() {
    if (_userId != null) return _userId;
    try {
      return ref.read(authServiceProviderAsync).valueOrNull?.cachedMe?.id;
    } catch (_) {
      return null;
    }
  }

  Future<void> _adoptSavedUser() async {
    try {
      final authService = await ref.read(authServiceProviderAsync.future);
      final saved = authService.cachedMe;
      if (saved != null && _userId == null && !_disposed) {
        _userId = saved.id;
        _notify();
      }
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  Future<void> _loadMe() async {
    await _adoptSavedUser();
    try {
      final authService = await ref.read(authServiceProviderAsync.future);
      final me = await authService.getMe();
      if (!_disposed) {
        _userId = me.id;
        _notify();
      }
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  Future<void> _savedThenLive<T>(
    Future<T> Function(GroupService service) load,
    void Function(T value) apply,
  ) async {
    try {
      final service = await ref.read(groupServiceProviderAsync.future);
      var live = false;
      final saved =
          ResponseCacheInterceptor.savedOnly(() => load(service)).then(
        (saved) {
          if (live || _disposed) return;
          apply(saved);
          _notify();
        },
        onError: (Object _) {},
      );
      try {
        final value = await load(service);
        live = true;
        if (!_disposed) {
          apply(value);
          _notify();
        }
      } finally {
        await saved;
      }
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  Future<void> _ensureGroceryCategories() async {
    if (_disposed || _listType != 'shopping') return;
    if (_items.isEmpty) return;
    try {
      final unread = Words.shipped.model == null;
      await ref.read(grocerySeedProvider.future);
      if (_disposed) return;
      if (unread && Words.shipped.model != null) _notify();
      if (!_items.any((item) => item.canonicalItemId != null)) return;
      _groceryRepo ??= await ref.read(groceryRepositoryProvider.future);
      if (_disposed) return;
      await _loadGroceryCategories(_items);
    } catch (_) {
      // The visual category layer must never block cached/offline list data.
    }
  }

  Future<void> _loadGroceryCategories(List<ListItem> items) async {
    final groceryRepo = _groceryRepo;
    if (groceryRepo == null || _listType != 'shopping') return;

    final ids = items
        .map((item) => item.canonicalItemId)
        .whereType<String>()
        .where((id) =>
            !_resolvedCategoryIds.contains(id) &&
            !_categoryIdsInFlight.contains(id))
        .toSet();
    if (ids.isEmpty) return;
    _categoryIdsInFlight.addAll(ids);

    try {
      final categories = await groceryRepo.getCanonicalCategories(ids);
      if (_disposed) return;
      _resolvedCategoryIds.addAll(ids);
      if (categories.isNotEmpty) {
        _categoryByCanonicalId.addAll(categories);
        _notify();
      }
    } catch (_) {
      // Category decoration is fail-soft. Leave these ids retryable after a
      // transient reference-database failure; the list itself remains usable.
    } finally {
      _categoryIdsInFlight.removeAll(ids);
    }
  }

  /// Returns and clears the fail-soft refresh signal so the screen can explain
  /// that cached content remains available without replacing it with an error.
  bool consumeRefreshFailure() {
    final failed = _refreshFailed;
    _refreshFailed = false;
    return failed;
  }

  Future<void> _loadPhotosForItems(
      ListRepository repo, List<ListItem> items) async {
    final groupId = _groupId;
    final service = _service;
    if (groupId == null || service == null) return;
    // Photos live on the server only; a list it does not have yet has none.
    if (ListRepository.isLocalListId(listId)) return;

    // An item added in this run that has not synced has nothing there yet.
    final toLoad = items
        .where((item) =>
            !_photoLoadAttempted.contains(item.id) &&
            !repo.isUnsentItem(item.id))
        .toList();
    if (toLoad.isEmpty) return;
    for (final item in toLoad) {
      _photoLoadAttempted.add(item.id);
    }

    // One batch request for the whole list. The old per-item fan-out fired N
    // requests on every list open; on browsers that saturated the per-host
    // connection pool (which SSE already holds a slot of) and visibly starved
    // unrelated calls — adds appeared to hang for seconds.
    if (_batchPhotosSupported) {
      try {
        final byItem = await service.listAllItemPhotos(
          groupId: groupId,
          listId: listId,
        );
        if (_disposed) return;
        if (byItem.isNotEmpty) {
          _photosByItemId.addAll(byItem);
          _notify();
        }
        return;
      } catch (e) {
        if (_disposed) return;
        if (isConnectionTrouble(e)) {
          // Offline: no per-item fan-out of doomed requests, and these items
          // are tried again on the next load.
          for (final item in toLoad) {
            _photoLoadAttempted.remove(item.id);
          }
          return;
        }
        // Older self-hosted backends predate the batch route; fall back to
        // per-item requests for the rest of this controller's lifetime.
        _batchPhotosSupported = false;
      }
    }

    // Fallback: bounded worker pool rather than one request per item all at
    // once — a 50-item list would otherwise fire 50 concurrent requests the
    // moment the screen opens (and offline, 50 doomed ones). Workers pull
    // from a shared cursor; the UI is notified as each photo lands so early
    // rows get their thumbnails without waiting for the whole list.
    var next = 0;
    Future<void> worker() async {
      while (!_disposed) {
        final i = next++;
        if (i >= toLoad.length) return;
        final item = toLoad[i];
        try {
          final photos = await service.listItemPhotos(
            groupId: groupId,
            itemId: item.id,
          );
          if (photos.isNotEmpty && !_disposed) {
            _photosByItemId[item.id] = photos;
            _notify();
          }
        } catch (e, st) {
          reportSilentFailure(e, st);
        }
      }
    }

    await Future.wait([
      for (var w = 0; w < _photoLoadConcurrency && w < toLoad.length; w++)
        worker(),
    ]);
  }

  // ---- Sections -------------------------------------------------------------

  /// Settling rows count as open so they stay in place during the hold.
  bool _displaysAsOpen(ListItem item) =>
      !item.checked || _settling.contains(item.id);

  void _ensureSectionsUpToDate() {
    if (!_sectionsDirty) return;
    _openItems = _items.where(_displaysAsOpen).toList()
      ..sort((a, b) => a.position.compareTo(b.position));
    _doneItems = _items.where((i) => !_displaysAsOpen(i)).toList()
      ..sort((a, b) => a.position.compareTo(b.position));
    if (_openItems.isEmpty) _held.clear();
    if (_held.isNotEmpty) {
      final done = {for (final i in _doneItems) i.id};
      _held.removeWhere((id) => !done.contains(id));
    }
    if (_held.isEmpty) {
      _slots = _openItems;
      _slotOpenIndex = [for (var i = 0; i < _openItems.length; i++) i];
    } else {
      _slots = _items
          .where((i) => _displaysAsOpen(i) || _held.contains(i.id))
          .toList()
        ..sort((a, b) => a.position.compareTo(b.position));
      var open = 0;
      _slotOpenIndex = [
        for (final item in _slots) holdsPlace(item) ? -1 : open++,
      ];
    }
    _sectionsDirty = false;
  }

  /// The open list's places: the open lines, and the empty places held for
  /// lines ticked off this visit ([holdsPlace]), in list order.
  List<ListItem> get openSlots {
    _ensureSectionsUpToDate();
    return _slots;
  }

  /// [item]'s line is in Checked off: its place in [openSlots] is held.
  bool holdsPlace(ListItem item) =>
      _held.contains(item.id) && !_displaysAsOpen(item);

  /// The open line at [slot] of [openSlots], as an index of
  /// [openItemsSorted]; -1 for a held place.
  int openIndexOfSlot(int slot) {
    _ensureSectionsUpToDate();
    return _slotOpenIndex[slot];
  }

  /// A line dragged from place [from] to place [to] of [openSlots] (the
  /// place it ends at, counted without it).
  Future<void> reorderSlots(int from, int to) {
    final slots = openSlots;
    final moved = slots[from];
    final rest = List<ListItem>.of(slots)..removeAt(from);
    var openTo = 0;
    for (var k = 0; k < to && k < rest.length; k++) {
      if (!holdsPlace(rest[k])) openTo++;
    }
    final openFrom = openItemsSorted.indexWhere((i) => i.id == moved.id);
    if (openFrom < 0) return Future.value();
    return reorderOpen(openFrom, openTo);
  }

  /// [itemId]'s open line one place up ([by] -1) or down (1).
  Future<void> moveOpen(String itemId, int by) {
    final open = openItemsSorted;
    final from = open.indexWhere((i) => i.id == itemId);
    final to = from + by;
    if (from < 0 || to < 0 || to >= open.length) return Future.value();
    return reorderOpen(from, to);
  }

  List<ListItem> get openItemsSorted {
    _ensureSectionsUpToDate();
    return _openItems;
  }

  List<ListItem> get doneItemsSorted {
    _ensureSectionsUpToDate();
    return _doneItems;
  }

  void toggleDoneSection() {
    _doneSectionExpanded = !_doneSectionExpanded;
    _notify();
  }

  void setListName(String name) {
    _listName = name;
    _notify();
  }

  // ---- Settle / collapse ----------------------------------------------------

  /// A finger came down on the list: until it has been left alone for
  /// [MitlistAnimations.inkFoldQuiet], no line folds away under the next one.
  void touchBegan() {
    _fingers++;
    _quiet?.cancel();
    _quiet = null;
  }

  void touchEnded() {
    if (_fingers > 0) _fingers--;
    if (_fingers > 0 || _disposed) return;
    _quiet?.cancel();
    _quiet = Timer(MitlistAnimations.inkFoldQuiet, () {
      _quiet = null;
      _foldReady();
    });
  }

  void _foldReady() {
    if (_disposed || _ready.isEmpty) return;
    // With no line left to tick there is nothing to aim at: the last one
    // folds at once and the closing line comes.
    final touched = _fingers > 0 || _quiet != null;
    if (touched && openItemsSorted.any((i) => !i.checked)) return;
    onFold?.call();
    _sectionsDirty = true;
    _collapsing.addAll(_ready);
    _ready.clear();
    _notify();
  }

  void _cancelSettle(String id) {
    _settleTimers.remove(id)?.cancel();
    _ready.remove(id);
    if (_held.remove(id)) _sectionsDirty = true;
    if (_settling.contains(id) || _collapsing.contains(id)) {
      _sectionsDirty = true;
      _settling.remove(id);
      _collapsing.remove(id);
      _notify();
    }
  }

  /// Called when a settled row finishes its collapse animation; the item then
  /// re-sections into "Checked off" with no visible jump.
  void finishSettle(String id) {
    _settleTimers.remove(id)?.cancel();
    if (_disposed) return;
    _sectionsDirty = true;
    _held.add(id);
    _settling.remove(id);
    _collapsing.remove(id);
    _notify();
  }

  // ---- Mutations (throw on failure) -----------------------------------------

  /// Runs [write], which returns the undo step it made. The step has its place
  /// in the history from the start ([ChangeUnderwayStep]). Returns it too.
  Future<ListUndoStep?> _change(Future<ListUndoStep?> Function() write) async {
    final underway = ChangeUnderwayStep();
    _record(underway);
    ListUndoStep? step;
    try {
      return step = await write();
    } finally {
      undoStack.settle(underway, _disposed ? null : step);
    }
  }

  /// [item] once its add is on the device, under the id it has there: until
  /// then there is no row to change.
  Future<ListItem> _onceStored(ListItem item) async {
    await _storing[item.id]?.future;
    return listItemWithId(item, currentItemId(item.id));
  }

  Future<ListUndoStep?> toggleItem(
    ListItem item,
    bool value, {
    required bool disableAnimations,
    double speed = 1,
  }) =>
      _change(() => _toggleItem(item, value, disableAnimations, speed));

  Future<ListUndoStep?> _toggleItem(
      ListItem item, bool value, bool disableAnimations, double speed) async {
    // The mark is this person's, in their hand (plan 072).
    if (value) {
      _ownMarks.add(item.id);
      _markSpeed[item.id] = speed;
      _stillMarks.remove(item.id);
      InkMakers.instance.note(item.id, _userId);
    } else {
      _arrivals.remove(item.id);
      InkMakers.instance.note(item.id, null);
    }
    // Like an add, a tick needs only the device: it works from the first
    // frame, before the list's load has answered.
    if (value && !disableAnimations) {
      // Hold the row in place while the strike draws, then collapse it away
      // into the done section instead of jump-cutting on the next rebuild.
      _settleTimers.remove(item.id)?.cancel();
      _sectionsDirty = true;
      _settling.add(item.id);
      _notify();
      _ready.remove(item.id);
      _settleTimers[item.id] = Timer(_settleHoldAt(speed), () {
        _ready.add(currentItemId(item.id));
        _foldReady();
      });
    } else {
      _cancelSettle(item.id);
      // Without the settle (reduced motion) the line leaves at once; its
      // place is held all the same.
      if (value) {
        _held.add(item.id);
        _sectionsDirty = true;
      }
    }
    // The box ticks on this frame; the write and its re-emit follow.
    final edit = UpdateListItemRequest(checked: value);
    var undoShown = _showPatched(item.id, edit);

    try {
      final repo = await ref.read(listRepositoryProvider.future);
      if (_storing.containsKey(item.id)) {
        item = await _onceStored(item);
        undoShown = _showPatched(item.id, edit);
      }
      final at = clock.now();
      await repo.updateItemOfflineFirst(
        listId,
        item.id,
        edit,
      );
      final id = currentItemId(item.id);
      final takenBack =
          value ? const <String>[] : await _takeBackTicks(repo, [id]);
      if (value && item.checked != value) _noteTicked([id], at);
      _dirty = true;
      if (item.checked == value) return null;
      return ItemsCheckedStep(
        itemIds: [id],
        checked: value,
        at: at,
        purchasesTakenBack: takenBack,
      );
    } catch (e) {
      if (_disposed) return null;
      _cancelSettle(currentItemId(item.id));
      undoShown?.call();
      rethrow;
    }
  }

  /// Shows [edit] on the row of [itemId] now, before the write that stores
  /// it: the stream re-emits the stored row a few frames later. Returns what
  /// puts the row back after a failed write (unless the stream has replaced
  /// it since), or null when the row is not shown.
  void Function()? _showPatched(String itemId, UpdateListItemRequest edit) {
    final index = _items.indexWhere((i) => i.id == itemId);
    if (index < 0) return null;
    final before = _items[index];
    final after = edit.applyTo(before, at: before.updatedAt);
    _items[index] = after;
    _sectionsDirty = true;
    _notify();
    return () {
      final now = _items.indexWhere((i) => identical(i, after));
      if (now < 0 || _disposed) return;
      _items[now] = before;
      _sectionsDirty = true;
      _notify();
    };
  }

  Future<void> completeAll() => _change(() => _setAllChecked(true));

  Future<ListUndoStep?> _setAllChecked(bool checked) async {
    // One write, one moment: the ticks land without a stroke each, in this
    // person's ink.
    if (checked) {
      for (final item in openItemsSorted) {
        _ownMarks.add(item.id);
        _stillMarks.add(item.id);
        InkMakers.instance.note(item.id, _userId);
      }
    }
    final repo = await ref.read(listRepositoryProvider.future);
    final at = clock.now();
    final changed = await repo.setAllCheckedOfflineFirst(
      listId,
      checked: checked,
    );
    _dirty = true;
    if (changed.isEmpty) return null;
    final takenBack =
        checked ? const <String>[] : await _takeBackTicks(repo, changed);
    if (checked) _noteTicked(changed, at);
    return ItemsCheckedStep(
      itemIds: changed,
      checked: checked,
      at: at,
      purchasesTakenBack: takenBack,
    );
  }

  void _noteTicked(Iterable<String> itemIds, DateTime at) {
    for (final id in itemIds) {
      _tickedAt[id] = at;
    }
  }

  /// An untick says the thing was not bought after all: takes back the
  /// purchases this visit's ticks of [itemIds] recorded. One already sent
  /// stays, as with undo. Returns the items whose purchase it took back.
  Future<List<String>> _takeBackTicks(
    ListRepository repo,
    Iterable<String> itemIds,
  ) async {
    final takenBack = <String>[];
    for (final id in itemIds) {
      final at = _tickedAt.remove(id);
      if (at == null) continue;
      if (await repo.withdrawQueuedPurchases([id], since: at) > 0) {
        takenBack.add(id);
      }
    }
    return takenBack;
  }

  /// Adds an item parsed from the composer text. A bare name takes the plain
  /// offline-first create path; a quantity/unit ("2 milk", "1.5 kg flour")
  /// takes the additive offline-first amount path.
  ///
  /// Re-adding a name the list already carries never duplicates the row: a
  /// checked-off match is restored to the open section (and moved to the
  /// bottom, where a fresh add would land), and an open match is left alone.
  /// The quantity path keeps its additive behaviour — it merges into the same
  /// row inside the repository — so only the outcome reported back differs.
  /// Adds [text] to the list. [pickedFromQuery] is what the person had typed
  /// when they picked the suggestion that supplied [canonicalItemId]; the add
  /// then also teaches the resolver that word (see [_learnFromPick]).
  Future<AddItemOutcome> addItem(
    String text, {
    String? canonicalItemId,
    String? pickedFromQuery,
  }) async {
    // No wait for the list's load: an add is written on the device first, so
    // a line typed on the first frame (the cold start handing over, a quick
    // add from a widget) lands like any other.
    final parsed = parseAddLine(text);
    final bareAdd = parsed.quantity == 1 && parsed.unit.isEmpty;
    final match = matchingLineFor(parsed);
    if (bareAdd && match != null) {
      if (!match.checked) return AddItemOutcome.alreadyOnList;
      await _restoreCheckedItem(match);
      return AddItemOutcome.restored;
    }
    final now = clock.now();
    final pending = ListItem(
      id: const Uuid().v4(),
      listId: listId,
      name: parsed.name,
      quantity: parsed.quantity,
      unit: parsed.unit,
      note: parsed.note,
      checked: false,
      position: _items.fold(
              -1, (max, item) => item.position > max ? item.position : max) +
          1,
      canonicalItemId: canonicalItemId,
      addedBy: _userId,
      createdAt: now,
      updatedAt: now,
    );
    _pendingCreates[pending.id] = pending;
    _items.add(pending);
    _sectionsDirty = true;
    _dirty = true;
    final stored = _storing[pending.id] = Completer<ListUndoStep?>();
    var added = false;
    // Learned once the add is on the device, and never from one that failed.
    final taught = canonicalItemId != null && pickedFromQuery != null
        ? Taught(stored.future.then((_) => added
            ? _learnFromPick(pickedFromQuery, canonicalItemId, parsed.name)
            : null))
        : null;
    // On screen is when it can be taken back, however long storing it takes.
    _record(ItemAddedStep(item: pending, taught: taught));
    _notify();

    try {
      final repo = await ref.read(listRepositoryProvider.future);
      final author = _authorNow();
      final shouldResolve = canonicalItemId == null && _groupId != null;
      ListItem created;
      if (bareAdd) {
        created = await repo.createItemOfflineFirst(
          listId,
          CreateListItemRequest(
            name: parsed.name,
            note: parsed.note,
            canonicalItemId: canonicalItemId,
          ),
          deferImmediateSync: shouldResolve,
          addedBy: author,
        );
      } else {
        created = await repo.addItemAmountOfflineFirst(
          listId,
          // The row the composer matched, under its own spelling.
          name: match?.name ?? parsed.name,
          amount: parsed.quantity,
          unit: parsed.unit,
          note: parsed.note,
          canonicalItemId: canonicalItemId,
          deferImmediateSync: shouldResolve,
          addedBy: author,
        );
      }
      _itemsAddedThisSession = true;
      // What the repository did: topped up the matched line, or made one.
      String idNow(String id) => repo.resolveItemId(currentItemId(id));
      final merged = match == null || idNow(created.id) != idNow(match.id)
          ? null
          : created.id == match.id
              ? match
              // The line was not stored yet: the row it became, before this.
              : UpdateListItemRequest(quantity: match.quantity)
                  .applyTo(created, at: created.updatedAt);
      added = true;
      stored.complete(
          _showStored(pending, created, merged: merged, taught: taught));
      if (shouldResolve) {
        try {
          final resolvedId = await _resolveHighConfidence(parsed.name);
          if (resolvedId != null) {
            // Recognising it can outlast its sync: the line may have the
            // server's id by now. Undone meanwhile, there is no line.
            created = await repo.setCanonicalItemIdLocal(
              listId,
              currentItemId(created.id),
              resolvedId,
            );
            _showRecognised(created, merged: merged != null);
          }
        } catch (_) {
          // Enrichment is fail-soft; the durable list write still succeeds.
        } finally {
          repo.triggerAutoSync();
        }
      }
      final outcome = merged == null
          ? AddItemOutcome.created
          : (merged.checked
              ? AddItemOutcome.restored
              : AddItemOutcome.increased);
      return outcome;
    } catch (_) {
      if (!stored.isCompleted) {
        _pendingCreates.remove(pending.id);
        _items.removeWhere((item) => item.id == pending.id);
        if (!_disposed) undoStack.settleAdded(pending.id, null);
        _sectionsDirty = true;
        _notify();
        stored.complete(null);
      }
      rethrow;
    } finally {
      _storing.remove(pending.id);
    }
  }

  /// [pending]'s add is on the device as [created]: the line and its undo step
  /// move over to it. [merged] is the line it topped up, if it did.
  ListUndoStep? _showStored(ListItem pending, ListItem created,
      {ListItem? merged, Taught? taught}) {
    _pendingCreates.remove(pending.id);
    // It may have the server's id already.
    final id = currentItemId(created.id);
    if (_disposed) {
      _adoptPending(pending.id, created.id);
      return null;
    }
    final row = id == created.id ? created : listItemWithId(created, id);
    final step = merged != null
        ? QuantityMergedStep(
            itemId: id,
            before: ListItemFields.of(merged),
            after: ListItemFields.of(created),
            taught: taught,
          )
        : ItemAddedStep(item: row, taught: taught);
    undoStack.settleAdded(pending.id, step);
    // A tick or a drag made on it meanwhile.
    undoStack.remapItemId(pending.id, id);
    _items.removeWhere((item) => item.id == pending.id);
    if (merged == null) _rowKeys[id] = pending.id;
    _adoptPending(pending.id, created.id);
    if (_takenBack.contains(pending.id)) {
      if (merged == null) {
        _takenBack.add(id);
        _items.removeWhere((item) => item.id == id);
      }
      return step;
    }
    final at = _items.indexWhere((item) => item.id == id);
    at >= 0 ? _items[at] = row : _items.add(row);
    _sectionsDirty = true;
    _notify();
    return step;
  }

  /// The catalog knows [item]: redoing its add brings that back too.
  void _showRecognised(ListItem item, {required bool merged}) {
    if (_disposed) return;
    if (!merged) undoStack.settleAdded(item.id, ItemAddedStep(item: item));
    final at = _items.indexWhere((it) => it.id == item.id);
    if (at < 0) return;
    _items[at] = item;
    _sectionsDirty = true;
    _notify();
  }

  /// The line an add of [parsed] lands on, as [addItem] and the repository
  /// match it: a bare name finds its line in any unit, open before ticked (a
  /// ticked one comes back); an amount finds only an open line of its unit,
  /// since a bought line never takes an amount. On a shopping list "tomato"
  /// is the line "Tomatoes"; on a to-do list only the same words are.
  ListItem? matchingLineFor(ParsedComposerItem parsed) {
    final matching = _isShoppingList ? matchingThing : matchingLine;
    if (parsed.quantity == 1 && parsed.unit.isEmpty) {
      return matching(_items, parsed.name);
    }
    return matching(
      _items.where((item) => !item.checked),
      parsed.name,
      unit: parsed.unit,
    );
  }

  /// Remembers that this household means [canonicalItemId] by [typedQuery]
  /// ("nutella" → chocolate hazelnut spread), so the next time it is typed and
  /// submitted without tapping the suggestion it still links.
  ///
  /// Only words that do not say it already are learned. A fragment ("mi"
  /// before tapping Milk) or a near-spelling of one of its names, or of
  /// [pickedName], would teach a misleading household alias.
  Future<Lesson?> _learnFromPick(
      String typedQuery, String canonicalItemId, String pickedName) async {
    final groupId = _groupId;
    final typed = normaliseText(parseComposerItem(typedQuery).name);
    if (groupId == null || typed.isEmpty) return null;
    final db = ref.read(appDatabaseProvider);
    final item =
        (await db.getCanonicalItemsByIds([canonicalItemId])).firstOrNull;
    if (item == null ||
        !LearningService.isLearnablePick(typed, [
          item.nameEn, item.nameDe, item.nameFr, item.nameEs, //
          everydayName(item.id, 'nl') ?? '',
          pickedName,
        ])) {
      return null;
    }
    return ref.read(learningServiceProvider).wordMeans(
          groupId: groupId,
          userId: _userId ?? '',
          word: typed,
          canonicalItemId: canonicalItemId,
          source: 'suggestion_pick',
        );
  }

  /// A line respelled by hand ("mlk" to "Milk") says what the old spelling
  /// means, so it links from then on.
  Future<Lesson?> _learnFromRename(
      String from, String to, String canonicalItemId) async {
    final groupId = _groupId;
    if (groupId == null || !LearningService.isRespelling(from, to)) return null;
    if (await _resolveHighConfidence(from) == canonicalItemId) return null;
    return ref.read(learningServiceProvider).wordMeans(
          groupId: groupId,
          userId: _userId ?? '',
          word: from,
          canonicalItemId: canonicalItemId,
          source: 'rename',
        );
  }

  /// Brings a checked-off row back into the open section and parks it at the
  /// bottom, where a freshly added item would have landed — otherwise the
  /// restore happens somewhere off-screen in a long list and reads as a no-op.
  Future<void> _restoreCheckedItem(ListItem item) =>
      _change(() => _uncheckAtTheEnd(item));

  Future<ListUndoStep?> _uncheckAtTheEnd(ListItem item) async {
    _cancelSettle(item.id);
    final maxPosition = _items.fold<int>(
      -1,
      (max, candidate) => candidate.position > max ? candidate.position : max,
    );
    final repo = await ref.read(listRepositoryProvider.future);
    item = await _onceStored(item);
    final restored = await repo.updateItemOfflineFirst(
      listId,
      item.id,
      UpdateListItemRequest(
        checked: false,
        position: item.position == maxPosition ? null : maxPosition + 1,
      ),
    );
    // Housemates see a restored row exactly as they see a new one, so it feeds
    // the same end-of-session item-added digest.
    _itemsAddedThisSession = true;
    _dirty = true;
    return ItemFieldsChangedStep(
      itemId: currentItemId(item.id),
      before: ListItemFields.of(item),
      after: ListItemFields.of(restored),
    );
  }

  /// Adds a restock suggestion via the same offline-first create path as
  /// [addItem]. Not a new write path — only the entry point differs. It
  /// absorbs into an existing row on the same terms as [addItem]: restock
  /// predictions only exclude names that are currently *open*, so a checked-off
  /// row is exactly the case this has to avoid duplicating.
  Future<AddItemOutcome> addRestockSuggestion(
      RestockSuggestion suggestion) async {
    final match = matchingThing(_items, suggestion.name);
    if (match != null) {
      if (!match.checked) return AddItemOutcome.alreadyOnList;
      await _restoreCheckedItem(match);
      return AddItemOutcome.restored;
    }
    await _change(() async {
      final repo = await ref.read(listRepositoryProvider.future);
      final created = await repo.createItemOfflineFirst(
        listId,
        CreateListItemRequest(
          name: suggestion.name,
          canonicalItemId: suggestion.canonicalItemId,
        ),
        addedBy: _userId,
      );
      _itemsAddedThisSession = true;
      _dirty = true;
      return ItemAddedStep(item: created);
    });
    return AddItemOutcome.created;
  }

  Future<void> clearItems({required bool onlyChecked}) =>
      _change(() => _clearItems(onlyChecked: onlyChecked));

  Future<ListUndoStep?> _clearItems({required bool onlyChecked}) async {
    final repo = await ref.read(listRepositoryProvider.future);
    final cleared = await repo.clearItemsOfflineFirst(
      listId,
      onlyChecked: onlyChecked,
    );
    _dirty = true;
    return cleared.items.isEmpty
        ? null
        : ItemsClearedStep(items: cleared.items, onlyChecked: onlyChecked);
  }

  Future<ListUndoStep?> deleteItem(ListItem item) =>
      _change(() => _deleteItem(item));

  Future<ListUndoStep?> _deleteItem(ListItem item) async {
    _cancelSettle(item.id);
    // Optimistic removal so the row disappears instantly; the offline-first
    // delete + background sync follow. On failure the screen surfaces the error
    // and the next stream emit restores the row from the unchanged DB.
    final removedIndex =
        _items.indexWhere((candidate) => candidate.id == item.id);
    final removedItem = removedIndex < 0 ? null : _items[removedIndex];
    final wasDirty = _dirty;
    _sectionsDirty = true;
    if (removedIndex >= 0) _items.removeAt(removedIndex);
    _dirty = true;
    final storing = _storing[item.id];
    if (storing != null) _takenBack.add(item.id);
    _notify();
    try {
      final repo = await ref.read(listRepositoryProvider.future);
      if (await storing?.future case final QuantityMergedStep added) {
        // It was more of a line that is there already, which stays.
        await _applyStep(repo, added, undo: true);
        undoStack.drop(added);
        return null;
      }
      final id = currentItemId(item.id);
      // Its add came to nothing: there is no line to delete.
      if (storing != null && id == item.id) return null;
      await repo.deleteItemOfflineFirst(listId, id);
      return ItemDeletedStep(
          item: listItemWithId(removedItem ?? item, currentItemId(id)));
    } catch (_) {
      if (!_disposed &&
          removedItem != null &&
          !_items.any((candidate) => candidate.id == item.id)) {
        _items.insert(removedIndex.clamp(0, _items.length), removedItem);
        _sectionsDirty = true;
        _dirty = wasDirty;
        _notify();
      }
      rethrow;
    } finally {
      if (storing != null) _showAgain(item.id);
    }
  }

  void _showAgain(String pendingId) =>
      _takenBack.removeAll([pendingId, currentItemId(pendingId)]);

  /// Patches name/quantity/unit/note/price on an item through the
  /// offline-first path, as one write. Only non-null fields
  /// are sent; a [priceCents] of 0 clears the price.
  Future<void> updateItemFields(
    ListItem item, {
    String? name,
    double? quantity,
    String? unit,
    String? note,
    int? priceCents,
  }) =>
      _change(() => _updateItemFields(
          item,
          UpdateListItemRequest(
            name: name,
            quantity: quantity,
            unit: unit,
            note: note,
            priceCents: priceCents,
          )));

  Future<ListUndoStep?> _updateItemFields(
      ListItem item, UpdateListItemRequest edit) async {
    final repo = await ref.read(listRepositoryProvider.future);
    // The row as this edit found it, for the undo step: the live copy when
    // the list shows one (the caller's may be a stale capture).
    ListItemFields fieldsNow() => ListItemFields.of(
          _items.firstWhere((i) => i.id == item.id, orElse: () => item),
        );
    var before = fieldsNow();
    // The closed line shows the new words on the frame it closes on, not the
    // old ones until the write's re-emit.
    var undoShown = _showPatched(item.id, edit);
    if (_storing.containsKey(item.id)) {
      item = await _onceStored(item);
      before = fieldsNow();
      undoShown = _showPatched(item.id, edit);
    }
    ListItem after;
    try {
      after = await repo.updateItemOfflineFirst(listId, item.id, edit);
    } catch (_) {
      undoShown?.call();
      rethrow;
    }
    Taught? taught;
    final name = edit.name;
    if (name != null &&
        name.trim().toLowerCase() != item.name.trim().toLowerCase()) {
      try {
        final canonicalId = await _resolveHighConfidence(name);
        if (canonicalId != null) {
          taught = Taught(_learnFromRename(item.name, name, canonicalId));
          after =
              await repo.setCanonicalItemIdLocal(listId, item.id, canonicalId);
        }
      } catch (_) {
        // The rename is already durable; uncertain/failed enrichment remains
        // unlinked instead of restoring the stale canonical id.
      }
    }
    _dirty = true;
    final afterFields = ListItemFields.of(after);
    if (afterFields == before) return null;
    return ItemFieldsChangedStep(
      // Its create may have synced while this was stored.
      itemId: currentItemId(item.id),
      before: before,
      after: afterFields,
      taught: taught,
    );
  }

  /// Lines written to this list before its screen opened (the first
  /// launch's, D-79): recognised like ones typed here, quietly, with no
  /// undo step (they were not added on this visit).
  Future<void> recognizeItems(Iterable<String> itemIds) async {
    if (_groupId == null) return;
    final repo = await ref.read(listRepositoryProvider.future);
    for (final id in itemIds) {
      if (_disposed) return;
      final item = _items.where((i) => i.id == id).firstOrNull;
      if (item == null || item.canonicalItemId != null) continue;
      try {
        final resolved = await _resolveHighConfidence(item.name);
        if (resolved != null && !_disposed) {
          await repo.setCanonicalItemIdLocal(listId, id, resolved);
        }
      } catch (_) {
        // Recognition is fail-soft; the line stays as typed.
      }
    }
    repo.triggerAutoSync();
  }

  Future<String?> _resolveHighConfidence(String name) async {
    final groupId = _groupId;
    if (groupId == null || name.trim().isEmpty) return null;
    await ref.read(grocerySeedProvider.future);
    return ref
        .read(canonicalLinkServiceProvider)
        .resolveHighConfidence(name, groupId);
  }

  /// Opportunistically enriches only the currently-open list and caps work so
  /// opening a large historical list never turns into an unbounded model pass.
  Future<void> _backfillCanonicalLinks(
    ListRepository repo,
    String groupId,
  ) async {
    if (_canonicalBackfillStarted) return;
    _canonicalBackfillStarted = true;
    try {
      await ref.read(grocerySeedProvider.future);
      final snapshot = await repo.getItemsByListOnce(listId);
      final unlinked = snapshot
          .where((item) => item.canonicalItemId == null)
          .take(_canonicalBackfillLimit);
      for (final item in unlinked) {
        if (_disposed) return;
        try {
          final canonicalId = await ref
              .read(canonicalLinkServiceProvider)
              .resolveHighConfidence(item.name, groupId);
          if (canonicalId == null) continue;
          await repo.setCanonicalItemIdLocal(listId, item.id, canonicalId);
        } catch (_) {
          // One malformed/ambiguous row must not stop the bounded backfill.
        }
      }
    } catch (_) {
      // Backfill is opportunistic and never blocks opening the list.
    }
  }

  /// Renames the list offline-first: the cache (and so the lists grid,
  /// whatever route the user takes back) changes at once, the server when the
  /// queued edit syncs.
  Future<void> renameList(String newName) =>
      _change(() => _renameList(newName));

  Future<ListUndoStep?> _renameList(String newName) async {
    if (_service == null) return null;
    final before = _listName;
    final repo = await ref.read(listRepositoryProvider.future);
    await repo.updateListOfflineFirst(listId, UpdateListRequest(name: newName));
    _listName = newName;
    _notify();
    return before == newName
        ? null
        : ListRenamedStep(before: before, after: newName);
  }

  /// Schedules (or clears, with null) the household reminder for this list.
  /// Queued through the outbox, so it works offline. Throws on failure so the
  /// screen can show its own message.
  Future<void> setReminder(DateTime? remindAt) =>
      _change(() => _setReminder(remindAt));

  Future<ListUndoStep?> _setReminder(DateTime? remindAt) async {
    if (_service == null) return null;
    final before = hasPendingReminder ? _remindAt : null;
    final repo = await ref.read(listRepositoryProvider.future);
    await repo.setListReminderOfflineFirst(listId, remindAt);
    _sendReminderNow(repo);
    _reminderQueued = true;
    _remindAt = remindAt;
    _reminderSentAt = null;
    _notify();
    return _sameInstant(before, remindAt)
        ? null
        : ReminderChangedStep(before: before, after: remindAt);
  }

  /// The server schedules the reminder, so it cannot wait for the person to
  /// leave the list (the outbox is held while it is open): its op goes out
  /// now, alone. Best-effort; offline it stays queued like any other op.
  void _sendReminderNow(ListRepository repo) {
    final id = listId;
    unawaited(repo
        .sendQueuedOpsNow(
            (op) => op.type == 'setListReminder' && op.entityId == id)
        .catchError((Object _) {}));
  }

  /// Returns true if the archive was performed (false if the list isn't loaded
  /// yet), so the screen only navigates away on a real archive.
  Future<bool> archiveList() async {
    if (_service == null) return false;
    final repo = await ref.read(listRepositoryProvider.future);
    await repo.archiveListOfflineFirst(listId);
    return true;
  }

  /// Returns true if the delete was performed (false if the list isn't loaded
  /// yet), so the screen only navigates away on a real delete.
  Future<bool> deleteList() async {
    if (_service == null) return false;
    final repo = await ref.read(listRepositoryProvider.future);
    await repo.deleteListOfflineFirst(listId);
    return true;
  }

  /// The server's cost summary, or the same sums worked out from the cached
  /// items when the server can't be reached (or doesn't have the list yet).
  Future<Map<String, dynamic>> getCostSummary() async {
    final service = _service;
    if (service == null) throw StateError('list not loaded');
    // The items on screen carry this visit's price edits, which the outbox
    // still holds back from the server: once the roster is known, the sums
    // from them are both current and instant.
    if (ListRepository.isLocalListId(listId) || _activeMemberCount > 0) {
      return _localCostSummary();
    }
    try {
      return await service.getCostSummary(listId);
    } catch (e) {
      if (!isConnectionTrouble(e)) rethrow;
      return _localCostSummary();
    }
  }

  /// Mirrors the backend: the total of every priced item, split evenly over
  /// the household's current members (rounded up). The roster may be unknown
  /// offline, in which case the share is the whole total.
  Map<String, dynamic> _localCostSummary() {
    final total =
        _items.fold<int>(0, (sum, item) => sum + (item.priceCents ?? 0));
    final members = _activeMemberCount == 0 ? 1 : _activeMemberCount;
    return {
      'total_cents': total,
      'equal_share_cents': (total + members - 1) ~/ members,
    };
  }

  /// Turns the priced items into an expense. Server-side only (it creates the
  /// expense and its splits there), so it needs a connection and a list the
  /// server already has. Answers the expense, its amount, and whether it was
  /// already recorded for these items (a housemate generated it first). A
  /// server that charges each item once makes a second expense of only the
  /// items added since, so the amount can be less than the list's total.
  Future<
      ({
        String id,
        String description,
        int amountCents,
        bool alreadyRecorded
      })?> generateExpense() async {
    final service = _service;
    if (service == null) return null;
    if (ListRepository.isLocalListId(listId)) {
      throw const ListNotSyncedException();
    }
    // The server sums the prices it has: send any price edits still waiting
    // in the sync session first, or the expense would miss them.
    final repo = await ref.read(listRepositoryProvider.future);
    try {
      // Past this screen's hold, so a home screen widget's add goes out too.
      // Built at app start; a test without one has no widget ops anyway.
      await ref
          .read(outboxCoordinatorProvider)
          .valueOrNull
          ?.flushSession(reason: 'generate expense');
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
    try {
      // Changes to an item the widget's add just made on the server.
      await repo.sendListOpsNow(listId);
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
    void mustBeSent(UnsentSumChanges unsent) {
      switch (unsent) {
        case UnsentSumChanges.failed:
          throw const ListChangesFailedException();
        case UnsentSumChanges.queued:
          throw const ListNotSyncedException();
        case UnsentSumChanges.none:
          break;
      }
    }

    // What the summary showed must be what the server sums.
    mustBeSent(await repo.unsentSumChanges(listId));
    // What a shopping trip's expense paid for is not charged again, which the
    // server knows only once it has that expense.
    final lines = await repo.getItemsByListOnce(listId);
    final money = await ref.read(financeRepositoryProvider.future);
    mustBeSent(await money.sendExpensesFor({for (final i in lines) i.id}));
    final answer = await service.generateExpense(listId);
    final generated = (
      id: answer['id'] as String? ?? '',
      description: answer['description'] as String? ?? '',
      amountCents: (answer['amount'] as num?)?.toInt() ?? 0,
      alreadyRecorded: answer['already_recorded'] == true,
    );
    if (generated.id.isNotEmpty) {
      try {
        await repo.markListCharged(listId, generated.id);
      } catch (e, st) {
        reportSilentFailure(e, st);
      }
    }
    // The expense was made on the server; pull it into the Money cache so it
    // shows there without waiting for the next refresh. Best-effort.
    final groupId = _groupId;
    if (groupId == null) return generated;
    // Plan 072, thread 2: Money tells this shop the next time it opens.
    if (!generated.alreadyRecorded && generated.id.isNotEmpty) {
      try {
        final me = await ref.read(currentUserIdProvider.future);
        if (me != null) {
          await ShopThreadNote.save(
            await SharedPreferences.getInstance(),
            userId: me,
            groupId: groupId,
            note: ShopThreadNote(
              expenseId: generated.id,
              listName: listName,
              at: clock.now(),
            ),
          );
        }
      } catch (_) {}
    }
    try {
      final finance = await ref.read(financeRepositoryProvider.future);
      await finance.refreshGroup(groupId);
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
    return generated;
  }

  // ---- Photos ---------------------------------------------------------------

  Future<void> addItemPhoto(ListItem item) async {
    // Photos attach to the server's copy of the item.
    if (ListRepository.isLocalListId(listId)) {
      throw const ListNotSyncedException();
    }
    final picker = ImagePicker();
    final file = await picker.pickImage(source: ImageSource.gallery);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (_disposed) return;
    await addItemPhotoBytes(item, bytes,
        filename: file.name, contentType: file.mimeType ?? '');
  }

  /// Puts [bytes] on [item]'s line at once and sends them in the background
  /// (see [BackgroundUploads]): the photo uploads, then attaches once the
  /// item has a server row (an item added this visit has its create sent
  /// first, now; undoing that add later deletes the server row instead of
  /// withdrawing the create). A failure leaves the photo on the line with a
  /// retry. Once attached it keeps painting from these bytes, whether or not
  /// the server's photo list has caught up.
  Future<void> addItemPhotoBytes(
    ListItem item,
    Uint8List bytes, {
    required String filename,
    required String contentType,
  }) async {
    final groupId = _groupId;
    if (groupId == null) return;
    if (ListRepository.isLocalListId(listId)) {
      throw const ListNotSyncedException();
    }
    // Read before the upload starts: it may outlive this screen.
    final (repo, attachmentRepo, svc) = await (
      ref.read(listRepositoryProvider.future),
      ref.read(attachmentRepositoryProvider.future),
      ref.read(listServiceProviderAsync.future),
    ).wait;
    if (_disposed) return;
    String? sentContentType;
    _watchUploads().add(
      ownerId: currentItemId(item.id),
      bytes: bytes,
      resolveOwnerId: repo.resolveItemId,
      upload: () async {
        final attachment = await attachmentRepo.uploadAttachment(
          groupId: groupId,
          purpose: 'list_item_photo',
          filename: filename,
          contentType: contentType,
          bytes: bytes,
        );
        sentContentType = attachment.contentType;
        return attachment.id;
      },
      attach: (attachmentId) async {
        var itemId = repo.resolveItemId(item.id);
        if (await repo.hasQueuedCreate(itemId)) {
          itemId = await repo.sendItemCreateNow(itemId);
          if (await repo.hasQueuedCreate(itemId)) {
            throw const ListNotSyncedException();
          }
        }
        await svc.attachItemPhoto(
          groupId: groupId,
          itemId: itemId,
          attachmentId: attachmentId,
        );
        if (_disposed) return;
        _sentPhotoBytes[attachmentId] = bytes;
        _photosByItemId[itemId] = [
          ListItemPhoto(
            attachmentId: attachmentId,
            contentType: sentContentType ?? contentType,
            byteSize: bytes.length,
            createdAt: clock.now(),
            // Painted from [_sentPhotoBytes]; the server's list brings the
            // URL for the viewer.
            url: '',
          ),
          ...?_photosByItemId[itemId]
              ?.where((p) => p.attachmentId != attachmentId),
        ];
        unawaited(_relistPhotos(svc, groupId, itemId, attachmentId));
      },
    );
  }

  /// Takes the server's photos for [itemId] (with their URLs) once they
  /// include [attachmentId]; until then, and if the read fails, the line
  /// keeps the photo it has.
  Future<void> _relistPhotos(
    ListService svc,
    String groupId,
    String itemId,
    String attachmentId,
  ) async {
    try {
      final photos = await svc.listItemPhotos(groupId: groupId, itemId: itemId);
      if (_disposed || !photos.any((p) => p.attachmentId == attachmentId)) {
        return;
      }
      _photosByItemId[itemId] = photos;
      _notify();
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  Future<void> removeItemPhoto(ListItem item) async {
    final groupId = _groupId;
    if (groupId == null) return;
    final photos = _photosByItemId[item.id];
    if (photos == null || photos.isEmpty) return;
    final attachmentId = photos.first.attachmentId;

    // The photo leaves the line at once; if the server refuses, it comes
    // back and the error is the caller's to show.
    _photosByItemId[item.id] = photos.sublist(1);
    _notify();
    try {
      final svc = await ref.read(listServiceProviderAsync.future);
      await svc.detachItemPhoto(
        groupId: groupId,
        itemId: item.id,
        attachmentId: attachmentId,
      );
    } catch (_) {
      if (!_disposed) {
        _photosByItemId[item.id] = photos;
        _notify();
      }
      rethrow;
    }

    // Best-effort cleanup, behind the change: avoid orphaned attachments.
    unawaited(() async {
      try {
        final attachSvc = await ref.read(attachmentServiceProviderAsync.future);
        await attachSvc.deleteAttachment(
          groupId: groupId,
          attachmentId: attachmentId,
        );
      } catch (e, st) {
        reportSilentFailure(e, st);
      }
    }());
  }

  // ---- Reorder --------------------------------------------------------------

  /// Moves the open item at [oldIndex] to [newIndex], counted in the list
  /// without it (what onReorderItem reports).
  Future<void> reorderOpen(int oldIndex, int newIndex) =>
      _change(() => _reorderOpen(oldIndex, newIndex));

  Future<ListUndoStep?> _reorderOpen(int oldIndex, int newIndex) async {
    // The line was let go: it lands (tier 1, plan 072).
    ref.read(momentDirectorProvider).contact();

    final open = openItemsSorted;
    final done = doneItemsSorted;
    var originalPositions = {
      for (final item in _items) item.id: item.position,
    };
    final wasDirty = _dirty;
    final reorderedOpen = List<ListItem>.from(open);
    final moved = reorderedOpen.removeAt(oldIndex);
    reorderedOpen.insert(newIndex, moved);

    var itemIdsInOrder = [
      ...reorderedOpen.map((i) => i.id),
      ...done.map((i) => i.id),
    ];

    _placeInOrder(itemIdsInOrder);
    _dirty = true;
    _notify();

    try {
      final repo = await ref.read(listRepositoryProvider.future);
      final storing = [
        for (final id in itemIdsInOrder)
          if (_storing[id] case final storing?) storing.future,
      ];
      if (storing.isNotEmpty) {
        await Future.wait(storing);
        itemIdsInOrder = {...itemIdsInOrder.map(currentItemId)}.toList();
        originalPositions = {
          for (final MapEntry(key: id, value: position)
              in originalPositions.entries)
            currentItemId(id): position,
        };
        _placeInOrder(itemIdsInOrder);
        _notify();
      }
      await repo.reorderItemsOfflineFirst(listId, itemIdsInOrder);
      final before = (originalPositions.entries.toList()
            ..sort((a, b) => a.value.compareTo(b.value)))
          .map((entry) => entry.key)
          .toList(growable: false);
      return listEquals(before, itemIdsInOrder)
          ? null
          : ItemsReorderedStep(before: before, after: itemIdsInOrder);
    } catch (_) {
      if (!_disposed) {
        for (var index = 0; index < _items.length; index++) {
          final item = _items[index];
          final originalPosition = originalPositions[item.id];
          if (originalPosition != null) {
            _items[index] = _withPosition(item, originalPosition);
          }
        }
        _sectionsDirty = true;
        _dirty = wasDirty;
        _notify();
      }
      rethrow;
    }
  }

  void _placeInOrder(List<String> itemIds) {
    var position = 0;
    for (final id in itemIds) {
      final at = _items.indexWhere((i) => i.id == id);
      if (at >= 0) _items[at] = _withPosition(_items[at], position++);
    }
    _sectionsDirty = true;
  }

  ListItem _withPosition(ListItem item, int position) => ListItem(
        id: item.id,
        listId: item.listId,
        name: item.name,
        quantity: item.quantity,
        unit: item.unit,
        note: item.note,
        checked: item.checked,
        position: position,
        priceCents: item.priceCents,
        canonicalItemId: item.canonicalItemId,
        claimedBy: item.claimedBy,
        addedBy: item.addedBy,
        forMealPlanId: item.forMealPlanId,
        forChoreId: item.forChoreId,
        tickedByExpenseId: item.tickedByExpenseId,
        generatedExpenseId: item.generatedExpenseId,
        createdAt: item.createdAt,
        updatedAt: item.updatedAt,
      );

  // ---- Undo / redo ----------------------------------------------------------

  /// Adds a change this visit made to the undo history (never one an undo or
  /// redo is replaying).
  void _record(ListUndoStep step) {
    if (_disposed) return;
    undoStack.push(step);
  }

  static bool _sameInstant(DateTime? a, DateTime? b) =>
      a == null ? b == null : (b != null && a.isAtSameMomentAs(b));

  /// Undoes the newest change of this visit. A change a housemate has since
  /// changed or removed is left alone and dropped
  /// ([ListUndoOutcome.changedElsewhere]). Throws when the write fails; the
  /// step then stays on the history to try again.
  Future<ListUndoResult> undo() => _replay(undo: true);

  /// Re-applies the newest undone change. Same rules as [undo].
  Future<ListUndoResult> redo() => _replay(undo: false);

  Future<ListUndoResult> _replay({required bool undo}) async {
    if (_replaying) return ListUndoResult.nothing;
    _replaying = true;
    final step = undo ? undoStack.takeUndo() : undoStack.takeRedo();
    try {
      return await _replayStep(
          switch (step) {
            ChangeUnderwayStep() => await step.done,
            ItemAddedStep() when undo => await _addStored(step),
            _ => step,
          },
          undo: undo);
    } finally {
      if (step is ItemAddedStep) _showAgain(step.item.id);
      _replaying = false;
    }
  }

  /// [step] once its add is on the device: its line leaves the screen now, and
  /// the add is taken back when there is one. Null when it came to nothing.
  Future<ListUndoStep?> _addStored(ItemAddedStep step) async {
    final id = step.item.id;
    final storing = _storing[id];
    if (storing == null || storing.isCompleted) return step;
    _takenBack.add(id);
    _items.removeWhere((item) => item.id == id);
    _sectionsDirty = true;
    _notify();
    return storing.future;
  }

  Future<ListUndoResult> _replayStep(ListUndoStep? step,
      {required bool undo}) async {
    if (step == null) return ListUndoResult.nothing;
    try {
      final repo = await ref.read(listRepositoryProvider.future);
      final applied = await _applyStep(repo, step, undo: undo);
      if (applied == null) {
        // Someone else moved the target on: this step can no longer be
        // undone or redone without losing their change.
        _notify();
        return ListUndoResult.changedElsewhere;
      }
      if (undo) {
        undoStack.pushRedo(_withIdsNow(repo, applied.step));
      } else {
        undoStack.pushUndo(_withIdsNow(repo, applied.step));
      }
      if (!_disposed) {
        _dirty = true;
        _notify();
      }
      return ListUndoResult(
        ListUndoOutcome.applied,
        restoredCount: applied.restored,
      );
    } catch (_) {
      if (undo) {
        undoStack.returnUndo(step);
      } else {
        undoStack.returnRedo(step);
      }
      rethrow;
    }
  }

  /// [step] naming its lines by the ids they have now: off the history, it
  /// does not hear of a line that syncs.
  ListUndoStep _withIdsNow(ListRepository repo, ListUndoStep step) {
    for (final id in step.itemIds.toList()) {
      final now = repo.resolveItemId(currentItemId(id));
      if (now != id) step = step.remapItemId(id, now);
    }
    return step;
  }

  /// Applies [step] backwards ([undo]) or forwards, through the same
  /// offline-first paths as the original change. Returns the step to keep on
  /// the other history (narrowed to what was applied, or re-captured with
  /// the row as it is now), or null when the target no longer holds what this
  /// visit left it with.
  Future<({ListUndoStep step, int restored})?> _applyStep(
    ListRepository repo,
    ListUndoStep step, {
    required bool undo,
  }) async {
    final rows = await repo.getItemsByListOnce(listId);
    final byId = {for (final row in rows) row.id: row};
    final startedAt = clock.now();
    step = _withIdsNow(repo, step);

    switch (step) {
      case ChangeUnderwayStep():
        return null;
      case ItemFieldsChangedStep(
          :final itemId,
          :final before,
          :final after,
          :final taught,
        ):
      case QuantityMergedStep(
          :final itemId,
          :final before,
          :final after,
          :final taught,
        ):
        final from = undo ? after : before;
        final to = undo ? before : after;
        final current = byId[itemId];
        if (current == null || !_holdsFields(current, from, to)) return null;
        _cancelSettle(itemId);
        await _writeFields(repo, current, from, to);
        await _taughtBy(taught, undo: undo);
        if (to.checked && !current.checked) {
          // Going back to ticked is not a new purchase.
          await repo.withdrawQueuedPurchases([itemId], since: startedAt);
        }
        return (step: step, restored: 0);

      case ItemsCheckedStep(
          :final itemIds,
          :final checked,
          :final at,
          :final purchasesTakenBack,
        ):
        final target = undo ? !checked : checked;
        final eligible = [
          for (final id in itemIds)
            if (byId[id]?.checked == !target) id,
        ];
        if (eligible.isEmpty) return null;
        eligible.forEach(_cancelSettle);
        await repo.setItemsCheckedOfflineFirst(
          listId,
          eligible,
          checked: target,
        );
        var takenBack = purchasesTakenBack;
        if (undo && checked) {
          // An undone tick was not a purchase.
          await repo.withdrawQueuedPurchases(eligible, since: at);
          eligible.forEach(_tickedAt.remove);
        } else if (undo) {
          // Re-ticking an undone untick is a purchase only when the untick
          // took this visit's purchase back.
          final bought = eligible.where(purchasesTakenBack.contains).toList();
          final counted = [
            for (final id in eligible)
              if (!bought.contains(id)) id,
          ];
          if (counted.isNotEmpty) {
            await repo.withdrawQueuedPurchases(counted, since: startedAt);
          }
          _noteTicked(bought, startedAt);
        } else if (checked) {
          // A redone tick records its purchase again.
          _noteTicked(eligible, startedAt);
        } else {
          takenBack = await _takeBackTicks(repo, eligible);
        }
        return (
          step: ItemsCheckedStep(
            itemIds: eligible,
            checked: checked,
            at: undo ? at : startedAt,
            purchasesTakenBack: takenBack,
          ),
          restored: 0,
        );

      case ItemAddedStep(:final item, :final taught):
        if (undo) {
          final current = byId[item.id];
          if (current == null ||
              !ListItemFields.of(current)
                  .sameContentAs(ListItemFields.of(item))) {
            return null;
          }
          _cancelSettle(item.id);
          await repo.deleteItemOfflineFirst(listId, item.id);
          await _taughtBy(taught, undo: true);
          return (
            step: ItemAddedStep(item: current, taught: taught),
            restored: 0
          );
        }
        if (byId.containsKey(item.id)) return null;
        await repo.restoreItemOfflineFirst(_onThisList(item));
        await _taughtBy(taught, undo: false);
        return (step: step, restored: 0);

      case ItemDeletedStep(:final item):
        if (undo) {
          if (byId.containsKey(item.id)) return null;
          await repo.restoreItemOfflineFirst(_onThisList(item));
          return (step: step, restored: 1);
        }
        final current = byId[item.id];
        if (current == null ||
            !ListItemFields.of(current)
                .sameContentAs(ListItemFields.of(item))) {
          return null;
        }
        _cancelSettle(item.id);
        await repo.deleteItemOfflineFirst(listId, item.id);
        return (step: ItemDeletedStep(item: current), restored: 0);

      case ItemsClearedStep(:final items, :final onlyChecked):
        if (undo) {
          final missing = [
            for (final item in items)
              if (!byId.containsKey(item.id)) _onThisList(item),
          ];
          if (missing.isEmpty) return null;
          await repo.restoreItemsOfflineFirst(listId, missing);
          return (
            step: ItemsClearedStep(items: missing, onlyChecked: onlyChecked),
            restored: missing.length,
          );
        }
        final present = [
          for (final item in items)
            if (byId[item.id] case final current?
                when ListItemFields.of(current)
                    .sameContentAs(ListItemFields.of(item)))
              current,
        ];
        if (present.isEmpty) return null;
        present.map((item) => item.id).forEach(_cancelSettle);
        await repo.deleteItemsOfflineFirst(
          listId,
          present.map((item) => item.id),
        );
        return (
          step: ItemsClearedStep(items: present, onlyChecked: onlyChecked),
          restored: 0,
        );

      case ItemsReorderedStep(:final before, :final after):
        final from = undo ? after : before;
        final to = undo ? before : after;
        final currentOrder = (rows.toList()
              ..sort((a, b) => a.position.compareTo(b.position)))
            .map((row) => row.id)
            .toList(growable: false);
        final fromIds = from.toSet();
        final stillThere = currentOrder.toSet();
        // The rows this drag moved must still sit in the order it left them;
        // a housemate's reorder since wins.
        if (!listEquals(
          currentOrder.where(fromIds.contains).toList(),
          from.where(stillThere.contains).toList(),
        )) {
          return null;
        }
        final toIds = to.toSet();
        final order = [
          ...to.where(stillThere.contains),
          ...currentOrder.where((id) => !toIds.contains(id)),
        ];
        await repo.reorderItemsOfflineFirst(listId, order);
        return (step: step, restored: 0);

      case ListRenamedStep(:final before, :final after):
        final from = undo ? after : before;
        final to = undo ? before : after;
        if (_listName != from) return null;
        await repo.updateListOfflineFirst(listId, UpdateListRequest(name: to));
        if (!_disposed) _listName = to;
        return (step: step, restored: 0);

      case ReminderChangedStep(:final before, :final after):
        final from = undo ? after : before;
        var to = undo ? before : after;
        final current = hasPendingReminder ? _remindAt : null;
        if (!_sameInstant(current, from)) return null;
        // A time that has passed since cannot be scheduled again.
        if (to != null && !to.isAfter(clock.now())) to = null;
        await repo.setListReminderOfflineFirst(listId, to);
        _sendReminderNow(repo);
        if (!_disposed) {
          _reminderQueued = true;
          _remindAt = to;
          _reminderSentAt = null;
        }
        return (step: step, restored: 0);
    }
  }

  /// [item] on this list's current id (a list created offline may have moved
  /// to its server id since the step was recorded).
  ListItem _onThisList(ListItem item) => item.listId == listId
      ? item
      : ListItem(
          id: item.id,
          listId: listId,
          name: item.name,
          quantity: item.quantity,
          unit: item.unit,
          note: item.note,
          priceCents: item.priceCents,
          canonicalItemId: item.canonicalItemId,
          checked: item.checked,
          position: item.position,
          claimedBy: item.claimedBy,
          addedBy: item.addedBy,
          forMealPlanId: item.forMealPlanId,
          forChoreId: item.forChoreId,
          tickedByExpenseId: item.tickedByExpenseId,
          generatedExpenseId: item.generatedExpenseId,
          createdAt: item.createdAt,
          updatedAt: item.updatedAt,
        );

  /// True when every field the step changed (from [from] to [to]) still
  /// holds [from] on [current]. Fields the step did not touch may have moved
  /// on (a housemate's own edit) without blocking it.
  static bool _holdsFields(
    ListItem current,
    ListItemFields from,
    ListItemFields to,
  ) {
    final now = ListItemFields.of(current);
    if (from.name != to.name && now.name != from.name) return false;
    if (from.quantity != to.quantity && now.quantity != from.quantity) {
      return false;
    }
    if (from.unit != to.unit && now.unit != from.unit) return false;
    if (from.note != to.note && now.note != from.note) return false;
    if ((from.priceCents ?? 0) != (to.priceCents ?? 0) &&
        (now.priceCents ?? 0) != (from.priceCents ?? 0)) {
      return false;
    }
    if (from.checked != to.checked && now.checked != from.checked) {
      return false;
    }
    return true;
  }

  /// An undone change was a slip, and a slip teaches nothing.
  Future<void> _taughtBy(Taught? taught, {required bool undo}) async {
    if (taught == null) return;
    try {
      final learning = ref.read(learningServiceProvider);
      await (undo ? taught.undo(learning) : taught.redo(learning));
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  /// Writes the fields the step changed back to [to], as one edit, and puts
  /// back the canonical link a rename dropped.
  Future<void> _writeFields(
    ListRepository repo,
    ListItem current,
    ListItemFields from,
    ListItemFields to,
  ) async {
    bool changed<T>(T a, T b, T now) => a != b && now != b;
    final fromPrice = from.priceCents ?? 0;
    final toPrice = to.priceCents ?? 0;
    final request = UpdateListItemRequest(
      name: changed(from.name, to.name, current.name) ? to.name : null,
      quantity: changed(from.quantity, to.quantity, current.quantity)
          ? to.quantity
          : null,
      unit: changed(from.unit, to.unit, current.unit) ? to.unit : null,
      note: changed(from.note, to.note, current.note) ? to.note : null,
      priceCents:
          changed(fromPrice, toPrice, current.priceCents ?? 0) ? toPrice : null,
      checked: changed(from.checked, to.checked, current.checked)
          ? to.checked
          : null,
      position: changed(from.position, to.position, current.position)
          ? to.position
          : null,
    );
    if (request.toJson().isNotEmpty) {
      await repo.updateItemOfflineFirst(listId, current.id, request);
    }
    if (request.name != null || from.canonicalItemId != to.canonicalItemId) {
      await repo.setCanonicalItemIdLocal(
        listId,
        current.id,
        to.canonicalItemId,
      );
    }
  }

  // ---- Scan helper ----------------------------------------------------------

  /// Resolves the current user id, fetching it once if the initial load hasn't
  /// populated it yet (needed before launching a scan).
  Future<String?> ensureUserId() async {
    if (_userId != null) return _userId;
    try {
      final authService = await ref.read(authServiceProviderAsync.future);
      final saved = authService.cachedMe;
      if (saved != null) {
        _userId = saved.id;
        return saved.id;
      }
      final me = await authService.getMe();
      if (!_disposed) {
        _userId = me.id;
        _notify();
      }
      return me.id;
    } catch (_) {
      return null;
    }
  }

  // ---- Suggestions ----------------------------------------------------------

  void refreshSuggestionsDebounced(String query) {
    _suggestDebounce?.cancel();
    // Invalidate already-running work immediately. Waiting until the debounce
    // fires leaves a window where results for the previous text can repaint.
    final generation = ++_suggestGeneration;
    // The everyday words and the list's own lines answer with the keystroke.
    _answerAtOnce(composerQuery(query));
    // The rest query the database; wait out a quick burst of keys, no longer
    // than a person notices.
    _suggestDebounce = Timer(const Duration(milliseconds: 100),
        () => _refreshSuggestions(query, generation));
  }

  /// Refreshes both suggestion sources for the given composer text: the
  /// household's things with the word list, and the backend product history. A
  /// generation counter ensures stale results from a prior keystroke are
  /// silently discarded if a newer query has already started.
  Future<void> refreshSuggestions([String? query]) async {
    _suggestDebounce?.cancel();
    return _refreshSuggestions(query, ++_suggestGeneration);
  }

  /// What is known without asking anything: nothing to wait for, so the lines
  /// under the add line change in the frame of the keystroke.
  void _answerAtOnce(String q) {
    if (_disposed) return;
    _suggestionEngine.beginQuery(q);
    _setListItemSuggestions(q);
    if (_isShoppingList) {
      _suggestionEngine
          .setEveryday(everydayGroceries(q, lang: groceryDisplayLang));
      final repertoire = _repertoire;
      if (repertoire != null) {
        _suggestionEngine.setHousehold(repertoire.matching(q));
      }
    }
    _bumpSuggestions();
  }

  /// What this household buys, read between two adds so that it is there with
  /// the first letter of the next.
  HouseholdRepertoire? _repertoire;

  Future<void> _readRepertoire(String groupId) async {
    try {
      final read = await ref
          .read(grocerySuggestionServiceProvider)
          .repertoire(groupId, listContextIds: _openCanonicalContextIds);
      if (!_disposed && groupId == _groupId) _repertoire = read;
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  Future<void> _refreshSuggestions(String? query, int generation) async {
    if (_disposed || _suggestGeneration != generation) return;
    // "2 mil" asks for "mil".
    final q = composerQuery(query ?? '');
    if (_isShoppingList && (q.isEmpty || _repertoire == null)) {
      if (_groupId case final groupId?) unawaited(_readRepertoire(groupId));
    }
    final gen = generation;

    _answerAtOnce(q);

    // These sources are independent. In particular, product history and
    // restock predictions must not wait for the word files.
    final groupId = _groupId;
    if (groupId == null) return;
    await Future.wait([
      _refreshGrocerySuggestions(q, groupId, gen),
      _refreshProductSuggestions(q, groupId, gen),
      if (q.isEmpty && _isShoppingList)
        _refreshRestockSuggestions(groupId, gen)
      else if (q.isEmpty)
        _clearRestockSuggestions(gen),
    ]);
  }

  Future<void> _refreshGrocerySuggestions(
    String query,
    String groupId,
    int generation,
  ) async {
    // What is known already answers first; the rarer names join in once they
    // are read, in the first moments after a launch.
    final seedDone = !ref.read(grocerySeedProvider).isLoading;
    await _queryGrocerySuggestions(query, groupId, generation);
    if (seedDone || _disposed || _suggestGeneration != generation) return;
    try {
      await ref.read(grocerySeedProvider.future);
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
    if (_disposed || _suggestGeneration != generation) return;
    await _queryGrocerySuggestions(query, groupId, generation);
  }

  Future<void> _queryGrocerySuggestions(
    String query,
    String groupId,
    int generation,
  ) async {
    try {
      final grocery = await ref.read(grocerySuggestionServiceProvider).suggest(
            query,
            groupId,
            suggestionContext: _isShoppingList
                ? GrocerySuggestionContext.shoppingList
                : GrocerySuggestionContext.nonShoppingList,
            listContextIds: _openCanonicalContextIds,
          );
      if (_disposed || _suggestGeneration != generation) return;
      _suggestionEngine.setGrocerySuggestions(
        HouseholdSuggestionSource.catalog,
        grocery,
      );
      _bumpSuggestions();
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  Future<void> _refreshProductSuggestions(
    String query,
    String groupId,
    int generation,
  ) async {
    try {
      final products = await _loadProductCatalog(groupId);
      if (_disposed || _suggestGeneration != generation) return;
      final normalizedQuery = normaliseText(query);
      final matches = normalizedQuery.isEmpty
          ? products
          : products
              .where((product) =>
                  normaliseText(product.name).contains(normalizedQuery))
              .toList();
      _suggestionEngine.setProducts(matches.take(8).toList());
      _bumpSuggestions();
    } catch (_) {
      if (!_disposed && _suggestGeneration == generation) {
        _suggestionEngine.setProducts(const []);
        _bumpSuggestions();
      }
    }
  }

  Future<List<Product>> _loadProductCatalog(String groupId) {
    return _productCatalogFuture ??= () async {
      try {
        final service = await ref.read(listServiceProviderAsync.future);
        return await service.listProducts(groupId);
      } catch (_) {
        _productCatalogFuture = null;
        rethrow;
      }
    }();
  }

  Future<void> _refreshRestockSuggestions(
    String groupId,
    int generation,
  ) async {
    try {
      final currentNames = _items
          .where((it) => !it.checked)
          .map((it) => it.name.toLowerCase())
          .toSet();
      final restock = await ref.read(restockServiceProvider).next(
            groupId: groupId,
            currentItemNames: currentNames,
            currentCanonicalIds: _openCanonicalContextIds.toSet(),
            listContextIds: _openCanonicalContextIds,
            limit: 5,
          );
      if (_disposed || _suggestGeneration != generation) return;
      _suggestionEngine.setRestockSuggestions(restock);
      _bumpSuggestions();
    } catch (_) {
      if (!_disposed && _suggestGeneration == generation) {
        _suggestionEngine.setRestockSuggestions(const []);
        _bumpSuggestions();
      }
    }
  }

  /// Offers rows already on this list back to the composer, so a checked-off
  /// item can be re-added by name instead of being retyped into a duplicate.
  /// Checked rows come first — an open row is already visible above the
  /// composer, so its card only exists to head off the duplicate.
  void _setListItemSuggestions(String query) {
    _suggestionEngine.setListItemSuggestions(
      linesLike(_items, query)
          .take(_listItemSuggestionLimit)
          .toList(growable: false),
    );
  }

  bool get _isShoppingList => _listType == 'shopping';

  List<String> get _openCanonicalContextIds => _items
      .where((item) => !item.checked && item.canonicalItemId != null)
      .map((item) => item.canonicalItemId!)
      .toSet()
      .toList(growable: false);

  Future<void> _clearRestockSuggestions(int generation) async {
    if (_disposed || _suggestGeneration != generation) return;
    _suggestionEngine.setRestockSuggestions(const []);
    _bumpSuggestions();
  }
}
