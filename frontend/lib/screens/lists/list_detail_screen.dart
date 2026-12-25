import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import '../../models/list_item_photo_models.dart';
import '../../models/list_models.dart';
import '../../providers/list_provider.dart' show syncSchedulerProvider;
import '../../repositories/outbox_error_classifier.dart';
import '../../services/sync_scheduler.dart';
import '../../services/restock_service.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../utils/format_currency.dart';
import '../../moments/line_ink.dart';
import '../../moments/moment.dart';
import '../../moments/moment_director.dart';
import '../../utils/friendly_error.dart';
import '../../utils/reminder_picker.dart';
import '../../widgets/app_button.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/app_dialog.dart';
import '../../models/section_models.dart';
import '../../providers/presence_provider.dart' show onlineMemberIdsProvider;
import '../../providers/section_provider.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_input.dart';
import '../../widgets/app_tap.dart';
import '../../widgets/page_keys.dart';
import '../../widgets/app_toast.dart';
import '../../sheets/cost_summary_sheet.dart';
import '../../widgets/list/list_all_done_panel.dart';
import '../../widgets/list/list_composer_bar.dart';
import '../../widgets/list/list_guest_doors.dart';
import '../../widgets/list/list_title_line.dart';
import '../../widgets/list/list_detail_skeleton.dart';
import '../../widgets/list/shopping_now_line.dart';
import '../../utils/list_composer_parser.dart';
import '../../utils/list_item_edit.dart';
import '../../widgets/list/list_detail_states.dart';
import '../../widgets/list/list_done_section_header.dart';
import '../../widgets/list/list_group_banner.dart';
import '../../widgets/list/list_item_edit_accessory.dart';
import '../../widgets/list/list_item_photo_viewer.dart';
import '../../widgets/list/list_item_line.dart';
import '../../widgets/list/list_line_motion.dart';
import '../../widgets/list/list_scan_launcher.dart';
import '../../widgets/list/list_settle_collapse.dart';
import '../../widgets/list/running_low_lines.dart';
import '../../l10n/app_localizations.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/household_tab_title.dart'
    show householdNameUnderTitleProvider;
import '../../providers/auth_provider.dart'
    show authServiceProviderAsync, authStateProvider, isGuestProvider;
import '../../providers/group_provider.dart'
    show cachedGroupsProvider, householdMemberCountProvider;
import '../../providers/oauth_provider.dart' show serverFeaturesProvider;
import '../../utils/list_share.dart' show shareList;
import '../../services/first_home.dart';
import '../../sheets/join_household_sheet.dart';
import '../../widgets/list/list_household_lines.dart';
import '../../widgets/hub/widget_promo_sheet.dart'
    show noteListVisitAndMaybeOfferWidgets;
import '../../widgets/list/staple_chips.dart';
import '../scanner/unfinished_scan.dart';
import 'list_detail_controller.dart';
import 'list_undo_stack.dart' show ListUndoStep, listItemWithId;
import '../../utils/silent_failure.dart';
import '../../moments/re_ink_host.dart';
import '../../utils/ripples.dart';

/// Optional [GoRouter] `extra` when opening a list from the hub (title shows immediately).
class ListDetailRouteArgs {
  const ListDetailRouteArgs({
    this.listName,
    this.autoFocusTitle = false,
    this.autoFocusComposer = false,
  });
  final String? listName;
  final bool autoFocusTitle;

  /// Land with the item composer focused — the "add an item to this list"
  /// entry point from a list card.
  final bool autoFocusComposer;
}

class ListDetailScreen extends ConsumerStatefulWidget {
  final String listId;
  final String? initialListName;
  final bool autoFocusTitle;
  final bool autoFocusComposer;

  const ListDetailScreen({
    super.key,
    required this.listId,
    this.initialListName,
    this.autoFocusTitle = false,
    this.autoFocusComposer = false,
  });

  @override
  ConsumerState<ListDetailScreen> createState() => _ListDetailScreenState();
}

class _ListDetailScreenState extends ConsumerState<ListDetailScreen> {
  late ListDetailController _controller;

  /// The outbox hold of this visit: while the list is the visible route its
  /// writes stay queued on the device, so undo stays exact, and they go out
  /// in one flush when the person leaves it (see AGENTS.md, Offline outbox).
  /// Released when the router moves elsewhere and on dispose, whatever the
  /// reason; taken again if the router comes back to this list.
  SyncHold? _outboxHold;

  /// Taken instead of the hold while someone else has the household open:
  /// what this visit adds goes out within moments, so they see it.
  SyncHold? _liveHandle;

  /// Someone else in the household has the app open right now (presence).
  bool _housematesHere = false;
  String? _presenceGroupId;
  SyncScheduler? _scheduler;
  GoRouter? _router;

  /// The router path this screen was opened at, read when it first built.
  String? _ownPath;
  Timer? _addressTimer;

  /// The line being edited moved to its server id: its fields stay open
  /// while the row rebuilds under the new key, instead of the lost focus
  /// committing (and closing) the edit.
  bool _editRekeying = false;

  /// The item whose words are being edited in place, if any. One at a time,
  /// with its own controller so live updates to the list never overwrite
  /// what is being typed.
  String? _editingItemId;

  /// The typed-suggestion lines under the add line, kept scrolled into view
  /// above the keyboard as they arrive.

  /// Words are on the add line and it has the keyboard: typed suggestions
  /// show, and the "you might also need" lines step aside for them.
  final ValueNotifier<bool> _typing = ValueNotifier(false);

  /// The add line and the suggestions under it are one tap region: a tap on
  /// a suggestion is not a tap outside the field.
  Object get _composerTapGroup => _handedLine.tapGroup;
  bool _pointerOnSuggestions = false;
  bool _hideSuggestionsAfterPointer = false;

  /// Each line as last built and what it was built from. A line whose item
  /// and surroundings are unchanged is handed back as the same widget, so a
  /// tick, an add or an undo redraws the lines it changed, not every line on
  /// screen.
  final Map<
      String,
      ({
        ({
          ListItem item,
          bool reorderable,
          bool left,
          bool collapsing,
          bool enters,
          LineInk ink,
          ListItemPhoto? photo,
          Uint8List? photoBytes,
          bool photoSending,
          bool photoFailed,
          String currency,
          String category,
          bool pictures,
        }) inputs,
        Widget line,
      })> _lineCache = {};

  /// The theme the cached lines were built in.
  ThemeData? _lineTheme;

  /// The add line as last built, with what it was built from: it changes
  /// with its hint and the pictures switch, not with each change to the
  /// list's lines, so a tick does not build it again.
  ({bool pictures, String? hint, Widget line})? _addLine;

  /// The items list's scroll, so an add or a jump can bring its line into
  /// view.
  final ScrollController _itemsScroll = ScrollController();

  /// Each built line's context, for scrolling it into view.
  final Map<String, BuildContext> _lineContexts = {};

  /// Lines that grow open where they land: just added from the add line, or
  /// just ticked into an open Checked off section.
  final Set<String> _entering = {};

  /// The line a tap in the add line pointed at, washed for a moment. A
  /// notifier, so the wash rebuilds that line and not the screen.
  final ValueNotifier<String?> _flash = ValueNotifier(null);
  Timer? _flashTimer;

  /// Where an entering line comes from (plan 072): the add line for an add,
  /// its old place for a tick settling into Checked off.
  final Map<String, Offset> _enterFrom = {};

  /// The add line, whose place a new line flies from.
  /// The cold start's add line when it handed one over, else one of ours.
  HandedAddLine _handedLine = HandedAddLine();
  GlobalKey get _addLineKey => _handedLine.key;

  /// The tempo an entering line settles at.
  final Map<String, double> _enterSpeed = {};

  /// Entering lines whose landing is the add's contact (its haptic).
  final Set<String> _landsWithContact = {};

  /// Where the add line's words start, globally: a new line's words fly
  /// from there.
  Offset? _addLineOrigin() {
    if (!MitlistAnimations.enabled(context)) return null;
    final box = _addLineKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached) return null;
    return box.localToGlobal(Offset.zero);
  }

  /// How a line's tick and strike are drawn: in the hand and ink of whoever
  /// ticked it (this person for an open line, whose tick would be theirs),
  /// with the housemate's name while their tick arrives (plan 072).
  LineInk _lineInkFor(ListItem item) {
    final c = _controller;
    final mine = !item.checked || c.tickedHere(item.id);
    final maker = mine ? c.userId : c.makerOf(item.id);
    final arriving = item.checked ? c.arrivingFrom(item.id) : null;
    String? name;
    String? announcement;
    if (arriving != null) {
      final full = c.memberName(arriving)?.trim() ?? '';
      if (full.isNotEmpty) {
        name = full.split(RegExp(r'\s+')).first;
        announcement =
            AppLocalizations.of(context)!.momentTickedBy(item.name, name);
      }
    }
    return LineInk.of(
      makerId: maker,
      meId: c.userId,
      roster: c.rosterIds,
      theme: Theme.of(context),
      animate: !c.markIsStill(item.id),
      speed: c.markSpeed(item.id),
      arrivalName: name,
      announcement: announcement,
      own: mine,
      former: c.formerIds,
    );
  }

  /// Notices the last open line being ticked while the list is open, and
  /// decides its Closed line once (plan 072): an ink line under the list in
  /// the last ticker's hand, and words when the director lets it speak. A
  /// last line deleted finishes nothing, and one a housemate ticked never
  /// buzzes (D-84).
  void _noticeFinished() {
    if (_controller.isLoading || !_controller.isReady) return;
    final open = {
      for (final item in _controller.openItemsSorted)
        _controller.rowKeyFor(item.id),
    };
    final done = _controller.doneItemsSorted;
    final last = _lastOpen;
    _lastOpen = open;
    if (open.isNotEmpty) {
      _closing = null;
      return;
    }
    if (last == null || last.isEmpty || _closing != null) return;
    final finished = [
      for (final item in done)
        if (last.contains(_controller.rowKeyFor(item.id))) item.id,
    ];
    if (finished.isEmpty) return;
    final own = finished.any(_controller.tickedHere);
    final play = MomentDirector.of(context).play(
      ListFinished(_controller.listId),
      reduceMotion: !MitlistAnimations.enabled(context),
      own: own,
    );
    final me = _controller.userId;
    final makers = <String>{
      for (final item in done)
        if (_controller.makerOf(item.id) case final m?) m,
    };
    final others = makers.where((m) => m != me).toList();
    String? words;
    if (play.words) {
      final l10n = AppLocalizations.of(context)!;
      final count = done.length;
      // "Between you and" only with a tick of the reader's among them.
      if (others.isEmpty || !makers.contains(me)) {
        words = l10n.momentListFinished(count);
      } else if (others.length == 1) {
        final full = _controller.memberName(others.single)?.trim() ?? '';
        words = full.isEmpty
            ? l10n.momentListFinished(count)
            : l10n.momentListFinishedWith(
                count, full.split(RegExp(r'\s+')).first);
      } else {
        words = l10n.momentListFinishedTogether(count);
      }
    }
    _closing = (
      play: true,
      words: words,
      maker: own ? me : _controller.makerOf(finished.first),
    );
  }

  /// The open lines ([ListDetailController.rowKeyFor]) at the last build of
  /// the list, to notice the moment the last of them is ticked.
  Set<String>? _lastOpen;

  /// The finished list's Closed line, decided once when the last open line
  /// is ticked during this visit (plan 072): whether its ink line draws now,
  /// and its words when the director let it speak.
  ({bool play, String? words, String? maker})? _closing;

  /// The line to bring into view again once it has finished growing open.
  String? _revealAfterEnter;

  /// Shopping lines show each item's picture; to-do lines are words only.
  bool get _shoppingList => _controller.listType == 'shopping';

  /// Whether the list was empty when this visit's first load finished; null
  /// until then. An empty shopping list offers three staples under the add
  /// line (D-79), and keeps offering the rest while its first lines go on.
  bool? _startedEmpty;

  /// Members who joined while the list was open: their badges grow into the
  /// people line.
  Set<String> _arrivedMembers = const {};

  bool get _offerStaples =>
      _shoppingList &&
      // Handed over by the cold start: offered from the first frame, as
      // they were there.
      (_startedEmpty ?? _fromColdStart) &&
      !_typingAnItem &&
      _controller.openItemsSorted.length < 3;

  bool get _typingAnItem =>
      _showProductSuggestions &&
      _newItemController.text.trim().isNotEmpty &&
      !_newItemController.text.contains('\n');

  /// The one ask under the list right now ([ListHouseholdLines.askFor]).
  HouseholdAsk? _householdAsk;

  /// "Start shopping" sits at the foot of a shopping list with something
  /// left to buy, where the eye lands once the list is written; it steps
  /// aside while the person is writing or editing.
  bool get _offerTrip =>
      _shoppingList &&
      _controller.openItemsSorted.isNotEmpty &&
      !_showProductSuggestions &&
      !_editingTitle &&
      _editingItemId == null;
  // The line being edited: its name, note, amount, unit and price, each in
  // a field of its own, all read once when the edit is committed.
  final TextEditingController _editController = TextEditingController();
  final FocusNode _editFocusNode = FocusNode();

  /// The line whose edit Escape ended: the keyboard goes back to it.
  final FocusNode _leftLineFocusNode = FocusNode();
  String? _leftLineId;
  final TextEditingController _editNoteController = TextEditingController();
  final FocusNode _editNoteFocusNode = FocusNode();
  final TextEditingController _editQuantityController = TextEditingController();
  final FocusNode _editQuantityFocusNode = FocusNode();
  final TextEditingController _editUnitController = TextEditingController();
  final FocusNode _editUnitFocusNode = FocusNode();
  final TextEditingController _editPriceController = TextEditingController();
  final FocusNode _editPriceFocusNode = FocusNode();

  /// The item as it was when its edit began: a commit sends only what the
  /// person changed from this, so a live update to another field is never
  /// overwritten with what was on screen.
  ListItem? _editOriginal;

  /// The note field is open under the name.
  bool _editNoteOpen = false;

  /// A photo is being picked or viewed: the edit stays open while the
  /// keyboard is away.
  bool _editPaused = false;
  bool _editFocusCheckScheduled = false;

  /// The line being edited and the controls above the keyboard: a tap in
  /// either is inside the edit, a tap anywhere else commits it.
  final Object _editTapGroup = Object();
  Offset? _editTapDownAt;
  String? _editTapDownItem;

  /// Commits whose write is still running. The edit itself closes at once,
  /// so the undo arrow waits on these: a tap on it ends the edit through
  /// "tap outside" before the arrow's own handler runs, and the undo must
  /// take back that edit, not the change before it.
  final Set<Future<void>> _commitsInFlight = {};

  List<FocusNode> get _editFocusNodes => [
        _editFocusNode,
        _editNoteFocusNode,
        _editQuantityFocusNode,
        _editUnitFocusNode,
        _editPriceFocusNode,
      ];
  TextEditingController get _newItemController => _handedLine.text;
  final TextEditingController _titleController = TextEditingController();
  final FocusNode _titleFocusNode = FocusNode();
  FocusNode get _composerFocusNode => _handedLine.focus;
  bool _editingTitle = false;
  bool _showProductSuggestions = false;
  String? _pendingCanonicalId;

  /// What was typed when a suggestion was picked, so the pick can teach the
  /// resolver that word.
  String? _pendingTypedQuery;

  /// Operation-scoped re-entrancy guards. Unrelated work (for example adding
  /// an item while another row's photo uploads) must not silently block the
  /// entire screen.
  final Set<String> _activeOperations = {};
  int _operationGeneration = 0;

  /// Guards the one-shot early composer focus for the quick-add entry so it
  /// fires once, as soon as the composer exists.
  bool _autoFocusDone = false;

  String _operationKey(String key) => '$_operationGeneration:$key';

  bool _beginOperation(String key) => _activeOperations.add(key);

  void _finishOperation(String key) => _activeOperations.remove(key);

  bool _isOperationActive(String key) => _activeOperations.contains(key);

  @override
  void initState() {
    super.initState();
    final handoff = ref.read(coldStartHandoffProvider);
    _fromColdStart = handoff?.listId == widget.listId;
    _controller = ListDetailController(
      ref: ref,
      listId: widget.listId,
      initialListName: widget.initialListName,
      initialList: _fromColdStart ? handoff?.list : null,
      initialItems: _fromColdStart ? handoff!.items : const [],
      initialSuggestions: _fromColdStart ? handoff!.suggestions : null,
    )
      ..addListener(_onControllerChanged)
      ..onItemIdAdopted = _onItemIdAdopted
      ..onFold = _rememberPlaces
      ..onListIdAdopted = _onListIdAdopted;
    // The add line as the cold start left it, from the first frame: the very
    // field, so letters typed during the swap arrive.
    final handed = _fromColdStart ? handoff!.addLine : null;
    if (handed != null && handed.take()) {
      _handedLine.dispose();
      _handedLine = handed;
      _showProductSuggestions = handed.focus.hasFocus;
      _typing.value = _typingAnItem;
    }
    final carried = _fromColdStart ? handoff!.composerText : '';
    if (carried.isNotEmpty && _newItemController.text.isEmpty) {
      _newItemController.value = TextEditingValue(
        text: carried,
        selection: TextSelection.collapsed(offset: carried.length),
      );
      // Its suggestions too, not only once the line has its focus back.
      _showProductSuggestions = true;
      _typing.value = _typingAnItem;
    }
    _scheduler = ref.read(syncSchedulerProvider);
    _composerFocusNode.addListener(_onComposerFocusChanged);
    _newItemController.addListener(_onComposerTextChanged);
    _titleFocusNode.addListener(_onTitleFocusChanged);
    for (final node in _editFocusNodes) {
      node.addListener(_onEditFocusChanged);
    }
    if (widget.autoFocusTitle) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startEditingTitle());
    }
    _runLoad();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A cached line holds this screen's theme colours (its swipe background).
    // Other dependencies (the keyboard's insets, the animations switch)
    // change nothing a cached line shows.
    final theme = Theme.of(context);
    if (!identical(theme, _lineTheme)) {
      _lineTheme = theme;
      _lineCache.clear();
    }
    final router = GoRouter.maybeOf(context);
    if (!identical(router, _router)) {
      _router?.routerDelegate.removeListener(_syncOutboxHold);
      _router = router;
      router?.routerDelegate.addListener(_syncOutboxHold);
      _ownPath ??= _currentRouterPath();
    }
    _syncOutboxHold();
  }

  String? _currentRouterPath() {
    try {
      return _router?.routerDelegate.currentConfiguration.uri.path;
    } catch (_) {
      return null;
    }
  }

  /// Holds the outbox while this list is what the router shows (a sheet,
  /// dialog or the scanner pushed over it keep the location, so they keep
  /// the hold), and lets go as soon as it is not. While someone else in the
  /// household has the app open the list does not hold: its writes go out
  /// within moments ([SyncScheduler.live]), so they see each add.
  void _syncOutboxHold() {
    final ownPath = _ownPath;
    final visible = mounted &&
        (_router == null || ownPath == null || _currentRouterPath() == ownPath);
    if (visible && _housematesHere) {
      _liveHandle ??= _scheduler?.live('list ${widget.listId}');
      // Letting go flushes what was held until now.
      _releaseOutboxHold(keepLive: true);
    } else if (visible) {
      _outboxHold ??= _scheduler?.hold('list ${widget.listId}');
      _liveHandle?.release();
      _liveHandle = null;
    } else {
      // Left without a tap here (the browser's back, a notification): the
      // line being edited is saved like by any other way out.
      if (mounted && _editingItemId != null) unawaited(_commitEdit());
      _releaseOutboxHold();
    }
  }

  /// Gives the hold back, which flushes what the visit queued.
  void _releaseOutboxHold({bool keepLive = false}) {
    if (!keepLive) {
      _liveHandle?.release();
      _liveHandle = null;
    }
    final hold = _outboxHold;
    _outboxHold = null;
    hold?.release();
  }

  /// Follows who has the household open, once the list's household is
  /// known: someone else arriving ends the hold, leaving takes it again.
  void _followPresence() {
    final groupId = _controller.groupId;
    if (groupId == null) return;
    void update(Set<String>? online) {
      final me = _controller.userId;
      final here = (online ?? const <String>{}).any((id) => id != me);
      if (here == _housematesHere) return;
      _housematesHere = here;
      _syncOutboxHold();
    }

    ref.listen<AsyncValue<Set<String>>>(onlineMemberIdsProvider(groupId),
        (_, next) => update(next.valueOrNull));
    if (_presenceGroupId != groupId) {
      _presenceGroupId = groupId;
      // Already known from elsewhere in the app: no event will repeat it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _controller.groupId != groupId) return;
        update(ref.read(onlineMemberIdsProvider(groupId)).valueOrNull);
      });
    }
  }

  /// The page's address names the list by the id it opened with. Once the
  /// server has given it one the address does too, so a reload finds it and
  /// a copied link means something to someone else. Only the browser's own
  /// address: the router stays where it is.
  void _onListIdAdopted(String listId) {
    if (!kIsWeb) return;
    // The router writes its own address just after it opens a page, which can
    // be as late as this: the new one goes in after that.
    _addressTimer?.cancel();
    _addressTimer = Timer(const Duration(milliseconds: 500), () {
      if (!mounted || _currentRouterPath() != _ownPath) return;
      unawaited(SystemNavigator.routeInformationUpdated(
        uri: Uri(path: '/lists/$listId'),
        replace: true,
      ));
    });
  }

  /// The line being edited was created on this device and its create has
  /// just synced: follow it to the server id, keeping what was typed.
  void _onItemIdAdopted(String from, String to) {
    if (!mounted || _editingItemId != from) return;
    final original = _editOriginal;
    if (original != null) _editOriginal = listItemWithId(original, to);
    if (_editTapDownItem == from) _editTapDownItem = to;
    final focused = _editFocusNodes.where((node) => node.hasFocus).firstOrNull;
    _editRekeying = true;
    setState(() => _editingItemId = to);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editingItemId == to) {
        (focused ?? _editFocusNode).requestFocus();
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _editRekeying = false;
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    });
  }

  /// Row keys of the lines already shown; null until the list has loaded.
  Set<String>? _shownRows;

  /// A line a housemate added while the list is open grows in where it
  /// lands, the way one's own does, so the eye catches it arriving.
  void _noticeHousemateAdds() {
    if (_controller.isLoading) return;
    final shown = _shownRows;
    final me = _controller.userId;
    final rows = <String>{};
    for (final item in _controller.items) {
      final key = _controller.rowKeyFor(item.id);
      rows.add(key);
      if (shown == null || shown.contains(key)) continue;
      final by = item.addedBy;
      if (by != null && by != me) _entering.add(key);
    }
    _shownRows = rows;
  }

  void _onControllerChanged() {
    if (!mounted) return;
    _noticeHousemateAdds();
    if (_startedEmpty == null &&
        !_controller.isLoading &&
        !_controller.hasError &&
        _controller.isReady) {
      // The first launch's lines are already on it: it still started empty.
      _startedEmpty = _controller.items.isEmpty || _fromColdStart;
      _takeColdStartHandoff();
      // A visit counts toward the widget offer (the third list visit of a
      // week, D-79); it waits a moment so the list is read first.
      Future<void>.delayed(const Duration(milliseconds: 900), () async {
        if (!mounted || await _offerUnfinishedScan() || !mounted) return;
        unawaited(noteListVisitAndMaybeOfferWidgets(context, ref));
      });
    }
    // The row being edited is gone (a housemate removed it, or an undo took
    // back its add): close the edit instead of leaving its fields and focus
    // pointing at nothing. What was typed has nowhere to go.
    if (_editingItemId != null &&
        !_controller.isLoading &&
        _editingItem == null) {
      _endEditSession();
      _dropEditFocus();
      return;
    }
    _noticeFinished();
    setState(() {});
    // Quick-add (autoFocusComposer) should let you type the moment the composer
    // appears — i.e. right after the cached items load — not after the whole
    // detail finishes its network refresh + SSE + grocery seed. `_runLoad`'s
    // post-load focus below stays as a fallback for the uncached case.
    if (widget.autoFocusComposer &&
        !_autoFocusDone &&
        !_controller.isLoading &&
        !_controller.hasError) {
      _autoFocusDone = true;
      // The cold start's add line came with its focus and its keyboard.
      if (_composerFocusNode.hasFocus) {
        // The page asks for the focus as it is built; asked for again in the
        // same frame, the line never loses it, nor its keyboard connection.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _composerFocusNode.requestFocus();
        });
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusComposer();
      });
    }
  }

  /// The first launch handed this list what was typed before it existed
  /// (D-79): the lines it wrote are recognised like ones added here (with
  /// no undo step: they were not added on this visit), any it could not
  /// write go in through the list's own add path, and the add line keeps
  /// what was still in it.
  void _takeColdStartHandoff() {
    final handoff = ref.read(coldStartHandoffProvider);
    if (handoff == null || handoff.listId != widget.listId) return;
    ref.read(coldStartHandoffProvider.notifier).state = null;
    if (handoff.composerText.isNotEmpty && _newItemController.text.isEmpty) {
      _newItemController.value = TextEditingValue(
        text: handoff.composerText,
        selection: TextSelection.collapsed(offset: handoff.composerText.length),
      );
    }
    if (handoff.itemIds.isNotEmpty) {
      unawaited(_controller.recognizeItems(handoff.itemIds));
    }
    if (handoff.editItemId case final id?) {
      // By its words when it has the server's id already.
      final name =
          handoff.items.where((i) => i.id == id).map((i) => i.name).firstOrNull;
      if (_itemNow(id) ??
              _controller.items.where((i) => i.name == name).firstOrNull
          case final item?) {
        // The keyboard goes to this line, not to the add line.
        _autoFocusDone = true;
        _startEdit(item);
      }
    }
    unawaited(() async {
      for (final line in handoff.lines) {
        if (!mounted) return;
        try {
          await _controller.addItem(line);
        } catch (_) {
          // Kept for the person to type again; nothing else to do here.
        }
      }
    }());
  }

  /// Adds a staple from the chips under the add line.
  Future<void> _addStaple(String word) async {
    try {
      final outcome = await _controller.addItem(word);
      if (!mounted) return;
      // One haptic for the tap (the add's contact, plan 072); a toast about
      // the add stands in for it.
      if (outcome == AddItemOutcome.created ||
          outcome == AddItemOutcome.increased) {
        MomentDirector.of(context).contact();
      }
      _reportAddOutcome(outcome, word);
    } catch (_) {
      if (mounted) {
        AppToast.error(
            context, AppLocalizations.of(context)!.listItemFailedSave);
      }
    }
  }

  /// Share this list from the menu: always here, so someone who said "Just
  /// me" to the list's share line, or put it away, can still share it.
  Future<void> _shareThisList() async {
    final groupId = _controller.groupId;
    if (groupId == null) return;
    final l10n = AppLocalizations.of(context)!;
    final householdName = ref
            .read(cachedGroupsProvider)
            .valueOrNull
            ?.where((g) => g.id == groupId)
            .firstOrNull
            ?.name ??
        l10n.coldStartHouseholdName;
    await shareList(
      context,
      ref,
      groupId: groupId,
      householdName: householdName,
      listName: _controller.listName,
      openItems: [
        for (final i in _controller.items)
          if (!i.checked) i
      ],
      currency: _controller.groupCurrency,
      spokenInvites:
          ref.read(serverFeaturesProvider).valueOrNull?.spokenInvites ?? false,
    );
  }

  /// "I have an invite" from a guest's first list: the code sheet, which
  /// joins and opens the household's list.
  Future<void> _haveInvite() => JoinHouseholdSheet.show(context);

  /// "Sign in" from a guest's first list: what the guest holds stays behind,
  /// so it asks first when there is something to leave.
  Future<void> _signInInstead() async {
    final l10n = AppLocalizations.of(context)!;
    if (_controller.items.isNotEmpty) {
      final ok = await showAppDialog<bool>(
        context: context,
        title: l10n.listSignInInsteadTitle,
        body: Text(l10n.listSignInInsteadBody),
        actions: [
          AppButton(
            text: l10n.commonCancel,
            variant: AppButtonVariant.outline,
            color: AppButtonColor.neutral,
            onPressed: () => Navigator.of(context).pop(false),
          ),
          AppButton(
            text: l10n.coldStartSignIn,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      );
      if (ok != true || !mounted) return;
    }
    final router = GoRouter.of(context);
    try {
      final auth = await ref.read(authServiceProviderAsync.future);
      await auth.logout();
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
    ref.read(isGuestProvider.notifier).state = false;
    ref.read(authStateProvider.notifier).state = false;
    router.go('/login');
  }

  /// Focuses the item composer and brings up the keyboard. Opened from
  /// outside the app (a home screen widget's "+", an app icon shortcut), the
  /// route is built before the app is back in the foreground, and Android
  /// drops a keyboard request made before its window has input focus; the
  /// keyboard is asked for again once the app has resumed.
  void _focusComposer() {
    _requestComposerFocus();
    // A browser has no such window to wait for, and there hiding the
    // keyboard takes the field's focus, with what is typed at that moment.
    if (kIsWeb) return;
    void show() {
      if (mounted &&
          _composerFocusNode.hasFocus &&
          MediaQuery.viewInsetsOf(context).bottom == 0) {
        // Hide first: Android can still think the keyboard is requested
        // from before the app went to the background, and then ignores a
        // plain show.
        SystemChannels.textInput.invokeMethod<void>('TextInput.hide').then(
            (_) =>
                SystemChannels.textInput.invokeMethod<void>('TextInput.show'));
      }
    }

    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      late final AppLifecycleListener listener;
      listener = AppLifecycleListener(onResume: () {
        listener.dispose();
        Future<void>.delayed(const Duration(milliseconds: 250), show);
      });
    }
    Future<void>.delayed(const Duration(milliseconds: 600), show);
  }

  /// Focuses the add line, and again on the next frames while nothing else
  /// has the focus: a page that has just come in (the first launch's list
  /// taking over, D-79) focuses its own scope as it is pushed, which would
  /// otherwise take the add line's focus straight back.
  bool _isOnThisPage(FocusNode node) {
    final at = node.context;
    if (at == null || !at.mounted) return false;
    return ModalRoute.of(at) == ModalRoute.of(context);
  }

  void _requestComposerFocus([int frames = 0]) {
    if (!_composerFocusNode.hasFocus && _composerFocusNode.context != null) {
      FocusScope.of(context).requestFocus(_composerFocusNode);
    }
    if (frames >= 10) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final focused = FocusManager.instance.primaryFocus;
      // Someone chose another field on this page: theirs. A field still
      // focused on the page this one replaced (the cold start's add line,
      // on the frame of the swap) is not a choice, and neither is the page
      // taking focus for itself as its push completes: the add line takes it
      // back, so it never drops the keyboard.
      if (!_composerFocusNode.hasFocus &&
          focused != null &&
          focused is! FocusScopeNode &&
          _isOnThisPage(focused)) {
        return;
      }
      _requestComposerFocus(frames + 1);
    });
  }

  /// Runs the controller load, then pops the keyboard only for an empty list
  /// (the next step is clearly typing). On a populated list it would cover the
  /// items people came to read.
  Future<void> _runLoad() async {
    final controller = _controller;
    await controller.load();
    if (!mounted || !identical(_controller, controller)) return;
    if (controller.consumeRefreshFailure() && !controller.isGone) {
      final l10n = AppLocalizations.of(context)!;
      AppToast.error(context, l10n.listDetailCouldNotLoad);
    }
    // A populated cached list can expose the composer before the remote list
    // metadata (and therefore group id) has arrived. If the user focused the
    // field in that window, the first suggestion request was intentionally a
    // no-op; retry it now that load has resolved the metadata.
    if (_composerFocusNode.hasFocus) {
      unawaited(_controller.refreshSuggestions(_newItemController.text));
    }
    if (!_controller.hasError &&
        !_autoFocusDone &&
        (_controller.items.isEmpty || widget.autoFocusComposer)) {
      _autoFocusDone = true;
      _focusComposer();
    }
  }

  void _onComposerFocusChanged() {
    if (_composerFocusNode.hasFocus) {
      _hideSuggestionsAfterPointer = false;
      _controller.refreshSuggestions(_newItemController.text);
      setState(() => _showProductSuggestions = true);
    } else if (_pointerOnSuggestions) {
      // A finger is on a suggestion. The web build's field loses focus as the
      // finger lands; hiding the suggestions now would take the line away
      // before the finger lifts, and the pick would never happen.
      _hideSuggestionsAfterPointer = true;
      return;
    } else {
      setState(() => _showProductSuggestions = false);
    }
    _typing.value = _typingAnItem;
  }

  void _releaseSuggestionPointer() {
    _pointerOnSuggestions = false;
    if (!_hideSuggestionsAfterPointer) return;
    _hideSuggestionsAfterPointer = false;
    // After the tap this pointer ends has run: a pick puts focus back on the
    // add line, and then nothing is hidden.
    unawaited(Future<void>.microtask(() {
      if (!mounted || _composerFocusNode.hasFocus) return;
      setState(() => _showProductSuggestions = false);
      _typing.value = _typingAnItem;
    }));
  }

  void _onComposerTextChanged() {
    // Any edit invalidates a previously tapped suggestion's canonical link.
    // A chip tap sets the text first (running this) and the id after, so the
    // suggestion flow itself is unaffected.
    _pendingCanonicalId = null;
    _pendingTypedQuery = null;
    // The first letter swaps "you might also need" for typed suggestions,
    // and clearing the line swaps them back.
    // Only what depends on it listens: the items need not redraw for a key.
    _typing.value = _typingAnItem;
    if (!_composerFocusNode.hasFocus) return;
    _controller.refreshSuggestionsDebounced(_newItemController.text);
  }

  void _startEditingTitle() {
    final name = _controller.listName;
    _titleController.text = name;
    _titleController.selection =
        TextSelection(baseOffset: 0, extentOffset: name.length);
    setState(() => _editingTitle = true);
    _titleFocusNode.requestFocus();
  }

  void _onTitleFocusChanged() {
    if (!_titleFocusNode.hasFocus && _editingTitle) {
      _submitTitleEdit();
    }
  }

  Future<void> _submitTitleEdit() async {
    final newName = _titleController.text.trim();
    setState(() => _editingTitle = false);
    if (newName.isEmpty || newName == _controller.listName) return;
    try {
      await _controller.renameList(newName);
    } catch (_) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      AppToast.error(context, l10n.listCouldNotRename);
    }
  }

  @override
  void didUpdateWidget(covariant ListDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.listId != widget.listId) {
      // Cancel every transient interaction before swapping controllers. The
      // State object may be reused by the router, but none of the old list's
      // draft, focus, or operation state may follow it to the new list.
      _editingTitle = false;
      _showProductSuggestions = false;
      _pendingCanonicalId = null;
      _pendingTypedQuery = null;
      _autoFocusDone = false;
      _operationGeneration++;
      _activeOperations.clear();
      _titleFocusNode.unfocus();
      _composerFocusNode.unfocus();
      _newItemController.clear();
      _titleController.clear();
      _controller
        ..removeListener(_onControllerChanged)
        ..onItemIdAdopted = null
        ..onFold = null
        ..onListIdAdopted = null
        ..dispose();
      _addressTimer?.cancel();
      // A new list is a new visit: the old one's writes go out now.
      _releaseOutboxHold();
      _ownPath = _currentRouterPath();
      _syncOutboxHold();
      _controller = ListDetailController(
        ref: ref,
        listId: widget.listId,
        initialListName: widget.initialListName,
      )
        ..addListener(_onControllerChanged)
        ..onItemIdAdopted = _onItemIdAdopted
        ..onFold = _rememberPlaces
        ..onListIdAdopted = _onListIdAdopted;
      if (widget.autoFocusTitle) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _startEditingTitle();
        });
      }
      _runLoad();
      return;
    }
    if (widget.initialListName != null &&
        widget.initialListName!.isNotEmpty &&
        widget.initialListName != oldWidget.initialListName) {
      _controller.setListName(widget.initialListName!);
    }
  }

  @override
  void dispose() {
    _addressTimer?.cancel();
    // First, so nothing below can keep the visit's writes from going out.
    _router?.routerDelegate.removeListener(_syncOutboxHold);
    _releaseOutboxHold();
    _composerFocusNode.removeListener(_onComposerFocusChanged);
    _newItemController.removeListener(_onComposerTextChanged);
    _titleFocusNode.removeListener(_onTitleFocusChanged);
    for (final node in _editFocusNodes) {
      node.removeListener(_onEditFocusChanged);
    }
    _controller
      ..removeListener(_onControllerChanged)
      ..onItemIdAdopted = null
      ..onFold = null
      ..onListIdAdopted = null
      ..dispose();
    _flashTimer?.cancel();
    _flash.dispose();
    _stoodUntil?.cancel();
    _itemsScroll.dispose();
    _typing.dispose();
    _titleController.dispose();
    _handedLine.dispose();
    _titleFocusNode.dispose();
    for (final node in _editFocusNodes) {
      node.dispose();
    }
    _leftLineFocusNode.dispose();
    for (final c in [
      _editController,
      _editNoteController,
      _editQuantityController,
      _editUnitController,
      _editPriceController,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// True for failures that only a connection fixes: the request never
  /// reached the server, or the list has not synced to it yet.
  static bool _needsConnection(Object error) =>
      error is ListNotSyncedException ||
      classifyOutboxError(error) == OutboxErrorDisposition.unreachable;

  Future<void> _addItemPhoto(ListItem item) async {
    final operation = _operationKey('item:${item.id}');
    if (!_beginOperation(operation)) return;
    try {
      await _controller.addItemPhoto(item);
    } catch (e) {
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        AppToast.error(
            context,
            _needsConnection(e)
                ? l10n.commonCheckConnection
                : l10n.listDetailCouldNotAddPhoto);
      }
    } finally {
      _finishOperation(operation);
    }
  }

  Future<void> _removeItemPhoto(ListItem item) async {
    final operation = _operationKey('item:${item.id}');
    if (!_beginOperation(operation)) return;
    try {
      await _controller.removeItemPhoto(item);
    } catch (e) {
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        AppToast.error(
            context,
            _needsConnection(e)
                ? l10n.commonCheckConnection
                : l10n.listDetailCouldNotRemovePhoto);
      }
    } finally {
      _finishOperation(operation);
    }
  }

  /// Where the lines stood as some began to fold away. Nobody sees a move and
  /// answers it faster than this lasts, so a tap that lands within it was
  /// aimed at the line that was there ([_aimedAt]).
  static const _aimHolds = Duration(milliseconds: 250);
  final List<({double top, double bottom, String id})> _stood = [];
  Timer? _stoodUntil;
  String? _aimedAt;

  void _rememberPlaces() {
    _stood.clear();
    for (final item in _controller.items) {
      final box =
          _lineContexts[_controller.rowKeyFor(item.id)]?.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) continue;
      final top = box.localToGlobal(Offset.zero).dy;
      _stood.add((top: top, bottom: top + box.size.height, id: item.id));
    }
    _stoodUntil?.cancel();
    _stoodUntil = Timer(_aimHolds, _stood.clear);
  }

  void _onListTouched(PointerDownEvent event) {
    _controller.touchBegan();
    final y = event.position.dy;
    _aimedAt = null;
    for (final line in _stood) {
      if (y >= line.top && y < line.bottom) _aimedAt = line.id;
    }
  }

  void _onListLeft(PointerEvent _) {
    _controller.touchEnded();
    // After the tap this may have been; a screen reader's comes without one.
    scheduleMicrotask(() => _aimedAt = null);
  }

  /// A tick on [item]'s line, or on the one that stood there as the finger
  /// set out.
  void _tickLine(ListItem item, bool value) {
    final aimedAt = _aimedAt;
    if (aimedAt != null) {
      final meant = _controller.currentItemId(aimedAt);
      for (final line in _controller.items) {
        if (line.id != meant || line.id == item.id) continue;
        unawaited(_toggleItem(line, !line.checked));
        return;
      }
    }
    unawaited(_toggleItem(item, value));
  }

  Future<void> _toggleItem(ListItem item, bool value) async {
    if (_editingItemId != null) unawaited(_commitEdit());
    final operation = _operationKey('toggle:${item.id}');
    if (!_beginOperation(operation)) return;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    // A tick into a folded Done section leaves the view: its toast offers
    // Undo. In view, unticking is the undo.
    final offerUndo = value && !_controller.doneSectionExpanded;
    final director = MomentDirector.of(context);
    // A tick is drawn in the person's hand (plan 072): its haptic plays as
    // the pen lifts, so the toast adds none. An untick is a touch.
    final speed = value
        ? director
            .play(ItemTicked(item.id), reduceMotion: disableAnimations)
            .speed
        : 1.0;
    if (!value) director.touch();
    try {
      final step = await _controller.toggleItem(item, value,
          disableAnimations: disableAnimations, speed: speed);
      if (offerUndo && mounted) {
        _offerUndo(
          step,
          AppLocalizations.of(context)!.listItemCheckedToast(item.name),
          haptic: false,
        );
      }
    } catch (e) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      AppToast.error(context, l10n.listDetailCouldNotUpdate);
    } finally {
      _finishOperation(operation);
    }
  }

  Future<void> _completeAll() async {
    final operation = _operationKey('bulk');
    if (!_beginOperation(operation)) return;
    try {
      await _controller.completeAll();
    } catch (_) {
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        AppToast.error(context, l10n.listDetailCouldNotUpdate);
      }
    } finally {
      _finishOperation(operation);
    }
  }

  Future<void> _addItem() async {
    final operation = _operationKey('composer');
    if (!_beginOperation(operation)) return;
    final text = _newItemController.text.trim();
    if (text.isEmpty) {
      _finishOperation(operation);
      return;
    }
    final several = splitComposerItems(text);
    if (several.length > 1) {
      try {
        await _addSeveral(several, lastIs: _pendingCanonicalId);
      } finally {
        _finishOperation(operation);
      }
      return;
    }
    // "- milk" is milk.
    final line = several.isEmpty ? text : several.single;
    final canonicalId = _pendingCanonicalId;
    final typedQuery = _pendingTypedQuery;
    _pendingCanonicalId = null;
    _pendingTypedQuery = null;
    final flight = _addLineOrigin();
    final before = {for (final item in _controller.items) item.id};
    // addItem publishes a pending row synchronously before its first database
    // await, so by the time this returns the future the row is already visible.
    // Clear only after that publish, so there is never a frame where the value
    // is visible in neither place.
    final addFuture = _controller.addItem(
      line,
      canonicalItemId: canonicalId,
      pickedFromQuery: canonicalId == null ? null : typedQuery,
    );
    if (_newItemController.text.trim() == text) {
      _newItemController.clear();
    }
    // A new line grows open where it lands, and the list brings it into view
    // when that is below the fold.
    final added = _controller.items
        .where((item) => !before.contains(item.id))
        .map((item) => item.id)
        .toList();
    if (added.isNotEmpty) {
      // The new line flies from the add line to its place (plan 072); its
      // haptic plays as it lands.
      final speed = MomentDirector.of(context)
          .play(ItemAdded(added.last),
              reduceMotion: !MitlistAnimations.enabled(context))
          .speed;
      for (final id in added) {
        final key = _controller.rowKeyFor(id);
        _entering.add(key);
        if (flight != null) _enterFrom[key] = flight;
        _enterSpeed[key] = speed;
        _landsWithContact.add(key);
      }
      _reveal(added.last);
    } else {
      MomentDirector.of(context).touch();
    }
    if (mounted) _composerFocusNode.requestFocus();
    // Release the submit guard now — the row is on screen and the field is
    // clear, so the user can immediately queue the next item. We deliberately
    // do NOT hold it across `addFuture`: the local persistence can take many
    // seconds when a large background write (e.g. the first-run grocery seed's
    // FTS rebuild) is holding the shared DB connection, and blocking the
    // composer on it is what made adds feel serialized. The row is optimistic
    // and the write is durable via the outbox, so nothing is lost by letting it
    // settle in the background.
    _finishOperation(operation);
    try {
      final outcome = await addFuture;
      if (!mounted) return;
      final parsed = parseAddLine(line);
      // The words named a line the list already has: point at it.
      final match = outcome == AddItemOutcome.created
          ? null
          : _controller.matchingLineFor(parsed);
      if (match != null) _reveal(match.id, flash: true);
      _reportAddOutcome(outcome, match?.name ?? parsed.name);
    } catch (e) {
      if (!mounted) return;
      // Only restore if the field is still empty — the user may have already
      // typed the next item into the cleared composer.
      if (_newItemController.text.trim().isEmpty) {
        _newItemController.text = text;
        _newItemController.selection =
            TextSelection.collapsed(offset: text.length);
        _pendingCanonicalId = canonicalId;
        _pendingTypedQuery = typedQuery;
      }
      final l10n = AppLocalizations.of(context)!;
      AppToast.error(context, l10n.listDetailCouldNotAddItem);
    }
  }

  /// A pasted or dictated list: every item lands at once, each through the
  /// same add as a typed one (so "2 kg flour" keeps its amount and a line
  /// already on the list is not doubled), and one toast counts them.
  /// [lastIs] is the item a suggestion picked for the last of them named.
  Future<void> _addSeveral(List<String> names, {String? lastIs}) async {
    _pendingCanonicalId = null;
    _pendingTypedQuery = null;
    final before = {for (final item in _controller.items) item.id};
    final adds = [
      for (final (i, name) in names.indexed)
        _controller.addItem(name,
            canonicalItemId: i == names.length - 1 ? lastIs : null),
    ];
    _newItemController.clear();
    final added = _controller.items
        .where((item) => !before.contains(item.id))
        .map((item) => item.id)
        .toList();
    if (added.isNotEmpty) {
      // One moment for the block (plan 072, law 4): the lines grow in where
      // they land, one haptic as the last one lands. No toast: the lines
      // are on screen.
      MomentDirector.of(context).play(ItemsAdded(added.length),
          reduceMotion: !MitlistAnimations.enabled(context));
      _entering.addAll(added.map(_controller.rowKeyFor));
      _landsWithContact.add(_controller.rowKeyFor(added.last));
      _reveal(added.last);
    }
    if (mounted) _composerFocusNode.requestFocus();
    try {
      await Future.wait(adds);
    } catch (_) {
      if (!mounted) return;
      AppToast.error(
          context, AppLocalizations.of(context)!.listDetailCouldNotAddItem);
    }
  }

  static const Duration _flashHold = Duration(milliseconds: 900);

  /// Brings [itemId]'s line into view (only when it is not already), and with
  /// [flash] washes it for a moment so the eye lands on it.
  void _reveal(String itemId, {bool flash = false}) {
    final key = _controller.rowKeyFor(itemId);
    if (flash) {
      _flashTimer?.cancel();
      _flash.value = key;
      _flashTimer = Timer(_flashHold, () {
        if (mounted) _flash.value = null;
      });
    }
    if (_entering.contains(key)) _revealAfterEnter = key;
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollTo(key, 3));
  }

  /// [key] is a row key ([ListDetailController.rowKeyFor]).
  void _scrollTo(String key, int attempts) {
    if (!mounted || !_itemsScroll.hasClients) return;
    final position = _itemsScroll.position;
    final box = _lineContexts[key]?.findRenderObject();
    if (box is RenderBox && box.attached) {
      final viewport = RenderAbstractViewport.maybeOf(box);
      if (viewport == null) return;
      final top = viewport.getOffsetToReveal(box, 0).offset;
      final bottom = viewport.getOffsetToReveal(box, 1).offset;
      final double target;
      if (position.pixels > top) {
        target = top;
      } else if (position.pixels < bottom) {
        target = bottom;
      } else {
        return;
      }
      final clamped =
          target.clamp(position.minScrollExtent, position.maxScrollExtent);
      if (MediaQuery.disableAnimationsOf(context)) {
        position.jumpTo(clamped);
      } else {
        // The list glides there on the settle spring (plan 072).
        unawaited(position.animateTo(
          clamped,
          duration: SpringCurve.settleTime(MitlistSprings.settle),
          curve: const SpringCurve(MitlistSprings.settle),
        ));
      }
      return;
    }
    if (attempts <= 0) return;
    // A long list builds its lines lazily: jump near the line by its place
    // among the open lines, then aim exactly once it is built.
    final index = _controller.openItemsSorted
        .indexWhere((item) => _controller.rowKeyFor(item.id) == key);
    final far = index < 0 ? null : _farJump(key, position);
    final estimate = far?.offset ??
        (index < 0 ? position.maxScrollExtent : index * _averageLineHeight());
    if (far != null && far.to - far.from >= _passFrom) {
      _passing = (from: far.from, to: far.to, height: far.height);
      // The frame that ends the passing comes even when the jump moves nothing.
      WidgetsBinding.instance.ensureVisualUpdate();
    }
    position.jumpTo(
        estimate.clamp(position.minScrollExtent, position.maxScrollExtent));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _endPassing();
      _scrollTo(key, attempts - 1);
    });
  }

  /// A jump over fewer lines than this builds them as before.
  static const _passFrom = 20;

  /// The open lines a far jump only passes ([_scrollTo]): the slots from
  /// [from] up to [to] keep an average line's room in the jump's one layout
  /// and are not built. A list lays out every line between where it is and
  /// where it jumps to, and a line takes about a millisecond: jumping to the
  /// end of a 500-line list was a frame of half a second.
  ({int from, int to, double height})? _passing;

  /// The places still standing in for a line. None once the jump's layout is
  /// over, as the list drops what lies behind it.
  final _passed = _Standing();

  void _endPassing() {
    if (_passing == null) return;
    _passing = null;
    // One that is still there gets its line.
    if (_passed.count > 0 && mounted) setState(() {});
  }

  /// Where a jump to the open line [key], which is not built, lands, measured
  /// from the nearest line that is; and the slots it passes on the way, each
  /// taken as [height] high. So many lines round the landing are built that
  /// none of the passed ones is near the screen: the room between the last
  /// built line and the landing is exactly theirs. Null with no line built
  /// to measure from.
  ({double offset, int from, int to, double height})? _farJump(
      String key, ScrollPosition position) {
    final slots = _controller.openSlots;
    var target = -1, lo = -1, hi = -1;
    RenderBox? loBox, hiBox;
    final open = List<bool>.filled(slots.length, false);
    for (var s = 0; s < slots.length; s++) {
      if (_controller.holdsPlace(slots[s])) continue;
      open[s] = true;
      final rowKey = _controller.rowKeyFor(slots[s].id);
      if (rowKey == key) target = s;
      final box = _lineContexts[rowKey]?.findRenderObject();
      if (box is RenderBox && box.attached && box.hasSize) {
        if (lo < 0) {
          lo = s;
          loBox = box;
        }
        hi = s;
        hiBox = box;
      }
    }
    if (target < 0 || loBox == null || hiBox == null) return null;
    if (target >= lo && target <= hi) return null;
    final viewport = RenderAbstractViewport.maybeOf(hiBox);
    final height = _averageLineHeight();
    if (viewport == null || height <= 0) return null;
    int openBetween(int from, int to) {
      var n = 0;
      for (var s = from; s < to; s++) {
        if (open[s]) n++;
      }
      return n;
    }

    const kept = RenderAbstractViewport.defaultCacheExtent;
    if (target > hi) {
      // Down: the target's top, were every line between of average height.
      final offset = viewport.getOffsetToReveal(hiBox, 0).offset +
          hiBox.size.height +
          openBetween(hi + 1, target) * height;
      final short = math.max(0.0, offset - position.maxScrollExtent);
      // Lines above the landing the list keeps built.
      var before = ((kept + short) / height).ceil() + 2;
      var to = target;
      while (to > hi + 1 && before > 0) {
        to--;
        if (open[to]) before--;
      }
      return (offset: offset, from: hi + 1, to: to, height: height);
    }
    // Up: the lines between the target and the first built one.
    final offset = viewport.getOffsetToReveal(loBox, 0).offset -
        openBetween(target, lo) * height;
    final short = math.max(0.0, position.minScrollExtent - offset);
    // Lines from the landing down that fill the screen and what the list
    // keeps built below it.
    var after =
        ((position.viewportDimension + kept + short) / height).ceil() + 2;
    var from = target;
    while (from < lo && after > 0) {
      if (open[from]) after--;
      from++;
    }
    return (offset: offset, from: from, to: lo, height: height);
  }

  double _averageLineHeight() {
    var total = 0.0;
    var count = 0;
    for (final context in _lineContexts.values) {
      final box = context.findRenderObject();
      if (box is RenderBox && box.hasSize) {
        total += box.size.height;
        count++;
      }
    }
    return count == 0 ? MitlistSpacing.space11 : total / count;
  }

  /// Surfaces the adds that landed on a row the list already had — silence
  /// there reads as a dropped add, since no new row appears. A line already
  /// open needs no words when it was just pointed at on screen.
  void _reportAddOutcome(AddItemOutcome outcome, String name) {
    final l10n = AppLocalizations.of(context)!;
    final message = switch (outcome) {
      AddItemOutcome.restored => l10n.listDetailItemRestored(name),
      AddItemOutcome.alreadyOnList =>
        _flash.value == null ? l10n.listDetailItemAlreadyOnList(name) : null,
      AddItemOutcome.created || AddItemOutcome.increased => null,
    };
    if (message == null) return;
    AppToast.info(context, message);
  }

  Future<void> _addRestockSuggestion(RestockSuggestion suggestion) async {
    final operation = _operationKey('restock:${suggestion.canonicalItemId}');
    if (!_beginOperation(operation)) return;
    final before = {for (final item in _controller.items) item.id};
    try {
      final outcome = await _controller.addRestockSuggestion(suggestion);
      if (!mounted) return;
      final added = _controller.items
          .where((item) => !before.contains(item.id))
          .map((item) => item.id)
          .toList();
      if (added.isNotEmpty) {
        final key = _controller.rowKeyFor(added.last);
        setState(() {
          _entering.addAll(added.map(_controller.rowKeyFor));
          _landsWithContact.add(key);
        });
        _reveal(added.last);
      } else if (outcome != AddItemOutcome.alreadyOnList) {
        MomentDirector.of(context).touch();
      }
      _reportAddOutcome(outcome, suggestion.name);
    } catch (_) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      AppToast.error(context, l10n.listDetailCouldNotAddItem);
    } finally {
      _finishOperation(operation);
    }
  }

  Future<void> _clearItems({required bool onlyChecked}) async {
    final operation = _operationKey('bulk');
    if (!_beginOperation(operation)) return;
    if (!onlyChecked) {
      final count = _controller.items.length;
      final l10n = AppLocalizations.of(context)!;
      final confirmed = await showAppDialog<bool>(
        context: context,
        title: l10n.listDetailClearTitle,
        body: Text(
          l10n.listDetailClearBody(count),
        ),
        actions: [
          AppButton(
            text: l10n.commonCancel,
            variant: AppButtonVariant.outline,
            onPressed: () =>
                Navigator.of(context, rootNavigator: true).pop(false),
          ),
          const SizedBox(width: MitlistSpacing.sm),
          AppButton(
            text: l10n.listDetailClearConfirm,
            color: AppButtonColor.error,
            onPressed: () =>
                Navigator.of(context, rootNavigator: true).pop(true),
          ),
        ],
      );
      if (confirmed != true || !mounted) {
        _finishOperation(operation);
        return;
      }
    }
    try {
      await _controller.clearItems(onlyChecked: onlyChecked);
      // The ticked lines are gone: one light contact, no words (plan 072).
      if (mounted && onlyChecked) {
        final director = MomentDirector.of(context);
        director.play(TickedCleared(_controller.listId));
        director.contact();
      }
    } catch (e) {
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        AppToast.error(context, l10n.listDetailCouldNotClear);
      }
    } finally {
      _finishOperation(operation);
    }
  }

  Future<void> _deleteItem(ListItem item) async {
    final operation = _operationKey('item:${item.id}');
    if (!_beginOperation(operation)) return;
    try {
      final step = await _controller.deleteItem(item);
      // A swipe sits right beside tap-to-edit: every removal says so and
      // can be taken back (with its id, position and photos).
      if (mounted) {
        _offerUndo(step,
            AppLocalizations.of(context)!.listItemRemovedToast(item.name));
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

  /// A toast for the change just made, whose Undo takes back exactly that
  /// change: nothing, when something newer has been recorded since.
  void _offerUndo(ListUndoStep? step, String message, {bool haptic = true}) {
    if (step == null) return;
    AppToast.undo(
      context,
      message: message,
      haptic: haptic,
      onUndo: () {
        if (!mounted || !_controller.undoStack.isNext(step)) return;
        unawaited(_undoOrRedo(undo: true));
      },
    );
  }

  /// The app bar's undo / redo arrows. An open line or title edit is
  /// committed first, so it becomes the step the arrow takes back.
  Future<void> _undoOrRedo({required bool undo}) async {
    final operation = _operationKey('undo');
    if (!_beginOperation(operation)) return;
    final l10n = AppLocalizations.of(context)!;
    final director = MomentDirector.of(context);
    try {
      if (_editingItemId != null) {
        final commit = _commitEdit();
        _dropEditFocus();
        await commit;
      }
      // The edit is closed (here, or by the tap on the arrow landing outside
      // it): its keyboard goes too, rather than falling back to whichever
      // field had focus before it.
      _dropEditFocus();
      if (_commitsInFlight.isNotEmpty) {
        await Future.wait(_commitsInFlight.toList());
      }
      if (_editingTitle) await _submitTitleEdit();
      final result = undo ? await _controller.undo() : await _controller.redo();
      if (!mounted) return;
      switch (result.outcome) {
        case ListUndoOutcome.changedElsewhere:
          AppToast.info(
            context,
            undo
                ? l10n.listUndoChangedElsewhere
                : l10n.listUndoRedoChangedElsewhere,
          );
        case ListUndoOutcome.applied when result.restoredCount > 1:
          // The toast plays the haptic.
          AppToast.success(
              context, l10n.listUndoRestoredItems(result.restoredCount));
        case ListUndoOutcome.applied:
          // The step plays backwards on its line (plan 072, law 4).
          director.play(const Undone());
          director.contact();
        case ListUndoOutcome.nothing:
          director.touch();
      }
    } catch (_) {
      if (!mounted) return;
      AppToast.error(
        context,
        undo ? l10n.listUndoCouldNotUndo : l10n.listUndoCouldNotRedo,
      );
    } finally {
      _finishOperation(operation);
    }
  }

  /// The undo arrow, shown from the visit's first change on and disabled
  /// once its history is empty. It takes back edits and older steps; a tick
  /// that leaves the view and every removal also offer Undo in their toast.
  /// There is no redo arrow: a grey arrow beside it cost the list name its
  /// room and was rarely the thing anyone wanted.
  Widget _buildUndoAction(AppLocalizations l10n) {
    return ListenableBuilder(
      listenable: _controller.undoStack,
      builder: (context, _) {
        final history = _controller.undoStack;
        if (!history.hasHistory) return const SizedBox.shrink();
        final disabled =
            Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.38);
        return IconButton(
          key: const ValueKey('list-undo'),
          icon: AppIcon(
            name: 'arrowUturnLeft',
            color: history.canUndo ? null : disabled,
          ),
          tooltip: l10n.listUndoUndoTooltip,
          onPressed: history.canUndo ? () => _undoOrRedo(undo: true) : null,
        );
      },
    );
  }

  /// The household's sections (plans/064); none for most households.
  List<HouseholdSection> _sectionsHere() {
    final groupId = _controller.groupId;
    if (groupId == null) return const [];
    return watchSectionsOfBigHousehold(ref, groupId);
  }

  /// Puts this list in one section, or back with the whole household.
  Future<void> _pickSection() async {
    final groupId = _controller.groupId;
    if (groupId == null) return;
    final l10n = AppLocalizations.of(context)!;
    final sections =
        ref.read(householdSectionsProvider(groupId)).valueOrNull ?? const [];
    final listId = _controller.listId;
    final current =
        sections.where((s) => s.listIds.contains(listId)).firstOrNull?.id;
    Widget option(String label, String? id) => AppTap(
          ink: true,
          selected: id == current,
          onTap: () => Navigator.of(context).pop((id: id)),
          child: ConstrainedBox(
            constraints:
                const BoxConstraints(minHeight: MitlistSpacing.space11),
            child: Row(
              children: [
                Expanded(
                  child:
                      Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                if (id == current) const AppIcon(name: 'check', size: 18),
              ],
            ),
          ),
        );
    final picked = await showAppDialog<({String? id})>(
      context: context,
      title: l10n.listSectionPickTitle,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          option(l10n.listSectionWholeHousehold, null),
          for (final s in sections) option(s.name, s.id),
        ],
      ),
    );
    if (picked == null || picked.id == current || !mounted) return;
    try {
      final service = await ref.read(sectionServiceProvider.future);
      await service.placeList(listId, picked.id);
    } catch (_) {
      if (mounted) AppToast.error(context, l10n.commonSomethingWentWrong);
    }
    ref.invalidate(householdSectionsProvider(groupId));
  }

  /// Records the list's priced items as one expense, split equally (the
  /// cost summary's button and the "Split this shop?" line when the last
  /// priced item is ticked). A housemate who recorded it first is shown
  /// instead of a second charge, and with the list's [totalCents] known, a
  /// charge of only what was new since an earlier expense says so.
  Future<void> _generateExpense({int? totalCents}) async {
    final l10n = AppLocalizations.of(context)!;
    final operation = _operationKey('generate-expense');
    if (!_beginOperation(operation)) return;
    try {
      final generated = await _controller.generateExpense();
      if (!mounted) return;
      if (generated != null && generated.alreadyRecorded) {
        // A housemate generated it first: show theirs, not a
        // second charge.
        AppToast.success(
          context,
          l10n.listDetailExpenseAlreadyRecorded(generated.description),
          actionLabel: l10n.notificationsOpenMoney,
          onAction: () => context.goNamed('money', queryParameters: {
            'tab': 'timeline',
            if (generated.id.isNotEmpty) 'item': generated.id,
          }),
        );
      } else if (generated != null &&
          totalCents != null &&
          generated.amountCents > 0 &&
          generated.amountCents < totalCents) {
        // Part of the list was already in an earlier expense: only the rest
        // was charged.
        AppToast.success(
            context,
            l10n.listDetailExpenseGeneratedNewOnly(formatCurrency(
                generated.amountCents, _controller.groupCurrency)));
      } else {
        AppToast.success(context, l10n.listDetailExpenseGenerated);
      }
    } catch (e) {
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        AppToast.error(
            context,
            e is ListChangesFailedException
                ? l10n.listItemFailedSave
                : _needsConnection(e)
                    ? l10n.commonCheckConnection
                    : friendlyErrorMessage(e, l10n));
      }
    } finally {
      _finishOperation(operation);
    }
  }

  /// "Split this shop?": everything is ticked, something carried a price,
  /// and there is someone to split with.
  bool get _offerSplitShop {
    final groupId = _controller.groupId;
    if (groupId == null) return false;
    // What an expense already covers is not offered again.
    if (!_controller.items.any((i) => i.unpaidCents > 0)) return false;
    final count = ref.read(householdMemberCountProvider(groupId));
    return count != null && count >= 2;
  }

  bool get _guestAlone {
    final groupId = _controller.groupId;
    if (groupId == null || !ref.watch(isGuestProvider)) return false;
    final count = ref.watch(householdMemberCountProvider(groupId));
    // Just made by the first launch: alone, even before the household cache
    // has caught up with the sign-in, so its buttons never blink.
    if (count == null) return _fromColdStart;
    return count <= 1;
  }

  /// This list was opened by the first launch's hand-over (D-79): it goes
  /// on looking as the first launch did (the add line's words, the staples).
  late final bool _fromColdStart;

  void _onMenuSelected(String value) {
    switch (value) {
      case 'complete_all':
        _completeAll();
        break;
      case 'clear_all':
        _clearItems(onlyChecked: false);
        break;
      case 'have_invite':
        unawaited(_haveInvite());
        break;
      case 'share':
        unawaited(_shareThisList());
        break;
      case 'sign_in':
        unawaited(_signInInstead());
        break;
      case 'cost_summary':
        _showCostSummary();
        break;
      case 'reminder':
        _pickReminder();
        break;
      case 'clear_reminder':
        _clearReminder();
        break;
      case 'notify':
        _toggleNotify();
        break;
      case 'archive':
        _archiveList();
        break;
      case 'section':
        _pickSection();
        break;
      case 'delete':
        _deleteList();
        break;
    }
  }

  String _formatReminder(DateTime at) {
    final locale = Localizations.localeOf(context).toString();
    return DateFormat.MMMEd(locale).add_jm().format(at);
  }

  /// Schedules (or reschedules) the household reminder for this list. The
  /// date/time pickers enforce a future time locally, so the only failure the
  /// user can hit here is the network, which gets the generic reminder toast.
  Future<void> _pickReminder() async {
    final operation = _operationKey('list-reminder');
    if (!_beginOperation(operation)) return;
    final l10n = AppLocalizations.of(context)!;
    try {
      final picked = await pickReminderDateTime(
        context,
        initial: _controller.remindAt,
      );
      if (!mounted || picked == null) return;
      await _controller.setReminder(picked);
      if (!mounted) return;
      AppToast.success(
          context, l10n.listReminderSaved(_formatReminder(picked)));
    } catch (_) {
      if (!mounted) return;
      AppToast.error(context, l10n.listReminderCouldNotSave);
    } finally {
      _finishOperation(operation);
    }
  }

  /// A big household's "Notify me" (plans/067): whether this reader hears
  /// when someone adds to the list.
  Future<void> _toggleNotify() async {
    final follow = _controller.follow;
    if (follow == null) return;
    final l10n = AppLocalizations.of(context)!;
    final notify = !follow.notify;
    try {
      await _controller.setNotify(notify);
      if (!mounted) return;
      AppToast.info(
          context,
          notify
              ? l10n.listNotifyMeOn(_controller.listName)
              : l10n.listNotifyMeOff(_controller.listName));
    } catch (_) {
      if (!mounted) return;
      AppToast.error(context, l10n.listNotifyMeFailed);
    }
  }

  Future<void> _clearReminder() async {
    final operation = _operationKey('list-reminder');
    if (!_beginOperation(operation)) return;
    final l10n = AppLocalizations.of(context)!;
    try {
      MomentDirector.of(context).touch();
      await _controller.setReminder(null);
      if (!mounted) return;
      AppToast.info(context, l10n.listReminderCleared);
    } catch (_) {
      if (!mounted) return;
      AppToast.error(context, l10n.listReminderCouldNotSave);
    } finally {
      _finishOperation(operation);
    }
  }

  Future<void> _archiveList() async {
    final operation = _operationKey('list-lifecycle');
    if (!_beginOperation(operation)) return;
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showAppDialog<bool>(
      context: context,
      title: l10n.listDetailArchiveTitle,
      body: Text(l10n.listDetailArchiveBody),
      actions: [
        AppButton(
          text: l10n.commonCancel,
          variant: AppButtonVariant.outline,
          onPressed: () =>
              Navigator.of(context, rootNavigator: true).pop(false),
        ),
        const SizedBox(width: MitlistSpacing.sm),
        AppButton(
          text: l10n.commonArchive,
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
        ),
      ],
    );
    if (confirmed != true || !mounted) {
      _finishOperation(operation);
      return;
    }
    try {
      final ok = await _controller.archiveList();
      if (!mounted) return;
      if (ok) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        AppToast.error(context, l10n.listDetailFailedArchive);
      }
    } finally {
      _finishOperation(operation);
    }
  }

  Future<void> _deleteList() async {
    final operation = _operationKey('list-lifecycle');
    if (!_beginOperation(operation)) return;
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showAppDialog<bool>(
      context: context,
      title: l10n.listDetailDeleteTitle,
      body: Text(l10n.listDetailDeleteBody),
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
    if (confirmed != true || !mounted) {
      _finishOperation(operation);
      return;
    }
    try {
      final ok = await _controller.deleteList();
      if (!mounted) return;
      if (ok) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        AppToast.error(context, l10n.listDetailCouldNotDelete);
      }
    } finally {
      _finishOperation(operation);
    }
  }

  Future<void> _showCostSummary() async {
    if (!_controller.isReady) return;
    final l10n = AppLocalizations.of(context)!;
    try {
      final summary = await _controller.getCostSummary();
      final totalCents = summary['total_cents'] as int? ?? 0;
      final equalShareCents = summary['equal_share_cents'] as int? ?? 0;
      final pricedItems =
          _controller.items.where((i) => i.priceCents != null).length;

      if (!mounted) return;
      await CostSummarySheet.show(
        context,
        listName: _controller.listName,
        totalCents: totalCents,
        equalShareCents: equalShareCents,
        itemCount: pricedItems,
        currencyCode: _controller.groupCurrency,
        onGenerateExpense: totalCents > 0
            ? () => _generateExpense(totalCents: totalCents)
            : null,
      );
    } catch (e) {
      if (mounted) {
        AppToast.error(context, l10n.listDetailCouldNotLoadCostSummary);
      }
    }
  }

  /// A line dragged from [from] to [to] among the open list's places (see
  /// [ListDetailController.openSlots]).
  Future<void> _onReorderSlots(int from, int to) =>
      _onReorder(() => _controller.reorderSlots(from, to));

  /// [itemId]'s line one place up ([by] -1) or down (1).
  Future<void> _moveLine(String itemId, int by) =>
      _onReorder(() => _controller.moveOpen(itemId, by));

  Future<void> _onReorder(Future<void> Function() reorder) async {
    try {
      await reorder();
    } catch (e) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      AppToast.error(context, l10n.listDetailCouldNotReorder);
    }
  }

  /// A scan the app was closed in the middle of.
  Future<bool> _offerUnfinishedScan() async {
    final groupId = _controller.groupId, userId = _controller.userId;
    if (groupId == null || userId == null) return false;
    return UnfinishedScan.offer(
      context,
      userId: userId,
      groupId: groupId,
      listId: _controller.listId,
      listName: _controller.listName.isNotEmpty ? _controller.listName : null,
    );
  }

  Future<void> _launchScan({ImageSource? source}) async {
    final groupId = _controller.groupId;
    final userId = await _controller.ensureUserId();
    if (groupId == null || userId == null) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      AppToast.error(context, l10n.listDetailCouldNotStartScan);
      return;
    }
    if (!mounted) return;
    await launchListScan(
      context,
      ref,
      groupId: groupId,
      userId: userId,
      listId: _controller.listId,
      listName: _controller.listName.isNotEmpty ? _controller.listName : null,
      source: source,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return PopScope(
      // System back closes transient editing states (search, title edit)
      // before it may leave the screen, matching the in-app back arrow.
      canPop: !_editingTitle && _editingItemId == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeEditing();
      },
      child: PageKeys(
        onEscape:
            _editingTitle || _editingItemId != null ? _closeEditing : null,
        onUndo: () => _undoOrRedo(undo: true),
        onRedo: () => _undoOrRedo(undo: false),
        // "That was me" re-inks the guest's ticks here once (plan 072).
        child: ReInkHost(
          groupId: _controller.groupId,
          feature: RippleFeature.lists,
          ready: _controller.isReady && !_controller.isLoading,
          child: _buildScaffold(l10n),
        ),
      ),
    );
  }

  /// Back and Escape while a line (saved) or the title (dropped) is edited.
  void _closeEditing() {
    if (_editingItemId != null) {
      _leftLineId = _editingItemId;
      _editFocusNode.unfocus();
      unawaited(_commitEdit());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _editingItemId == null) {
          _leftLineFocusNode.requestFocus();
        }
      });
    } else if (_editingTitle) {
      // Drop editing state before unfocusing so the blur listener doesn't
      // treat this cancel as a submit.
      setState(() => _editingTitle = false);
      _titleFocusNode.unfocus();
    }
  }

  /// Someone deleted the list while it was open here, or the link was to one
  /// that is not there: said once, with the way out, and nothing to type into.
  Widget _buildGone(AppLocalizations l10n) {
    return Scaffold(
      appBar: MitlistAppBar(
        showStandardActions: false,
        leading: IconButton(
          icon: const AppIcon(name: 'arrowLeft'),
          tooltip: l10n.commonBack,
          onPressed: () => context.go('/lists'),
        ),
        title: Text(
          _controller.listName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: Center(
        child: AppEmptyState(
          title: l10n.listDetailGone,
          description: l10n.listDetailGoneDesc,
          action: AppButton(
            text: l10n.navLists,
            variant: AppButtonVariant.outline,
            onPressed: () => context.go('/lists'),
          ),
        ),
      ),
    );
  }

  Widget _buildScaffold(AppLocalizations l10n) {
    if (_controller.isGone) return _buildGone(l10n);
    _followPresence();
    final hasSections = _sectionsHere().isNotEmpty;
    // A guest alone keeps the first launch's two doors, in the bar where
    // it has room (as the first launch decides, ListGuestDoors.fit).
    final guestDoors = !_guestAlone
        ? _GuestDoors.none
        : ListGuestDoors.fit(context,
                title: _controller.listName, otherActions: 0)
            ? _GuestDoors.inBar
            : _GuestDoors.inMenu;
    final roomWithUndo = guestDoors != _GuestDoors.inBar ||
        ListGuestDoors.fit(context,
            title: _controller.listName, otherActions: 1);
    bool inviteInMenu() =>
        guestDoors == _GuestDoors.inMenu ||
        !roomWithUndo && _controller.undoStack.hasHistory;
    return Scaffold(
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(kToolbarHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MitlistAppBar(
              showStandardActions: false,
              // The title's room: a lone guest's bar also holds two doors.
              leadingWidth: ListGuestDoors.leadingWidth,
              titleSpacing: 0,
              leading: IconButton(
                icon: const AppIcon(name: 'arrowLeft'),
                tooltip: l10n.commonBack,
                onPressed: () => Navigator.of(context).pop(_controller.dirty),
              ),
              title: _editingTitle
                  ? FieldName(
                      name: l10n.commonListName,
                      controller: _titleController,
                      child: TextField(
                        controller: _titleController,
                        focusNode: _titleFocusNode,
                        autofocus: true,
                        textInputAction: TextInputAction.done,
                        inputFormatters: const [
                          RuneLimitFormatter(kMaxListNameRunes),
                        ],
                        style: Theme.of(context).textTheme.titleMedium,
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                        ),
                        onSubmitted: (_) => _submitTitleEdit(),
                      ))
                  // How far along and when the house is reminded sit on the
                  // title line, not as bars of their own above the first item.
                  : _buildTitleLine(l10n),
              actions: [
                // A guest on their own: the first screen's two doors (D-79),
                // where the first screen had them.
                if (guestDoors == _GuestDoors.inBar)
                  ...ListGuestDoors.buttons(
                    l10n,
                    keyPrefix: 'list',
                    onInvite: () => unawaited(_haveInvite()),
                    onSignIn: () => unawaited(_signInInstead()),
                    changes: _controller.undoStack,
                    inviteGivesWay: inviteInMenu,
                  ),
                _buildUndoAction(l10n),
                PopupMenuButton<String>(
                  icon: const AppIcon(name: 'ellipsisVertical'),
                  tooltip: l10n.listOptionsTooltip,
                  onSelected: _onMenuSelected,
                  itemBuilder: (context) => [
                    // Where the bar has no room for them (narrow, long
                    // words, large text).
                    if (inviteInMenu())
                      PopupMenuItem(
                        value: 'have_invite',
                        child: Text(l10n.coldStartHaveInvite),
                      ),
                    if (guestDoors == _GuestDoors.inMenu)
                      PopupMenuItem(
                        value: 'sign_in',
                        child: Text(l10n.coldStartSignIn),
                      ),
                    if (inviteInMenu()) const PopupMenuDivider(),
                    if (_controller.groupId != null)
                      PopupMenuItem(
                        value: 'share',
                        child: Text(l10n.listShareAction),
                      ),
                    PopupMenuItem(
                      value: 'reminder',
                      child: Text(
                        _controller.hasPendingReminder
                            ? l10n.listReminderMenuChange
                            : l10n.listReminderMenuSet,
                      ),
                    ),
                    if (_controller.hasPendingReminder)
                      PopupMenuItem(
                        value: 'clear_reminder',
                        child: Text(l10n.listReminderMenuClear),
                      ),
                    // Only a big household tells followers alone.
                    if (_controller.follow case final follow?
                        when follow.bigHousehold)
                      CheckedPopupMenuItem(
                        value: 'notify',
                        checked: follow.notify,
                        child: Text(l10n.listNotifyMe),
                      ),
                    // What the items cost is only a question once they
                    // carry prices.
                    if (_controller.items.any((i) => i.priceCents != null))
                      PopupMenuItem(
                        value: 'cost_summary',
                        child: Text(l10n.listDetailCostSummary),
                      ),
                    // A big household's sections (plans/064).
                    if (hasSections)
                      PopupMenuItem(
                        value: 'section',
                        child: Text(l10n.listSectionMenu),
                      ),
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'complete_all',
                      child: Text(l10n.listDetailCheckAll),
                    ),
                    PopupMenuItem(
                      value: 'archive',
                      child: Text(l10n.commonArchive),
                    ),
                    // What empties or removes the list stands apart, in red.
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'clear_all',
                      child: Text(
                        l10n.listDetailClearTitle,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: Theme.of(context).colorScheme.error,
                            ),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Text(
                        l10n.commonDelete,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: Theme.of(context).colorScheme.error,
                            ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
      // Here and not at the end of the body, so a toast sits above it.
      bottomNavigationBar: !_offerTrip
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: MitlistSpacing.md,
                  vertical: MitlistSpacing.sm,
                ),
                child: AppButton(
                  key: const ValueKey('list-start-shopping'),
                  text: l10n.listDetailStartShopping,
                  icon: const AppIcon(name: 'shoppingCartOutline'),
                  // One solid button on the screen: the share line's, while
                  // it is up.
                  variant: _householdAsk == HouseholdAsk.share
                      ? AppButtonVariant.outline
                      : AppButtonVariant.solid,
                  onPressed: () => context.pushNamed('shoppingTrip'),
                ),
              ),
            ),
      body: LayoutBuilder(
        builder: (context, room) => Column(
          children: [
            if (_controller.groupId != null)
              ListGroupBanner(groupId: _controller.groupId!),
            if (_controller.groupId case final groupId?)
              ShoppingNowLine(groupId: groupId, listId: _controller.listId),
            Expanded(child: _buildBody()),
            // The body ends at the keyboard, so this sits right on top of it.
            if (_editingItem case final item?)
              if (_showsEditDetails(room.maxHeight)) _buildEditAccessory(item),
          ],
        ),
      ),
    );
  }

  /// The list's name, its household and progress, and the reminder's bell
  /// ([ListTitleLine]).
  Widget _buildTitleLine(AppLocalizations l10n) {
    final remindAt = _controller.remindAt;
    return ListTitleLine(
      name: _controller.listName,
      // A new household's name (or, among several, which one) under the
      // list's: the first list says whose it is without a line of its own.
      household:
          ref.watch(householdNameUnderTitleProvider(_controller.groupId)),
      done: _controller.items.where((i) => i.checked).length,
      total: _controller.items.length,
      onEditName: _startEditingTitle,
      reminderTooltip: remindAt == null
          ? null
          : l10n.pinwallReminderLabel(_formatReminder(remindAt)),
      onReminder: _pickReminder,
    );
  }

  Widget _buildBody() {
    return RefreshIndicator(
      color: Theme.of(context).colorScheme.primary,
      onRefresh: _runLoad,
      child: _buildBodyContent(),
    );
  }

  Widget _wrapForRefresh(Widget child) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: child,
          ),
        );
      },
    );
  }

  Widget _buildBodyContent() {
    if (_controller.isLoading) {
      // Rows this device holds arrive a frame or two into the push: the
      // skeleton fades in only once a load has run long enough to notice,
      // instead of flashing before them.
      return _wrapForRefresh(TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: MitlistAnimations.skeletonReveal,
        // Under reduced motion it still waits, then appears without a fade.
        curve: MitlistAnimations.enabled(context)
            ? const Interval(0.6, 1)
            : const Threshold(0.6),
        builder: (context, opacity, skeleton) =>
            Opacity(opacity: opacity, child: skeleton),
        child: const ListDetailSkeleton(),
      ));
    }
    if (_controller.hasError) {
      return _wrapForRefresh(ListDetailErrorView(
        message: AppLocalizations.of(context)!.listDetailCouldNotLoad,
        onRetry: _runLoad,
        // With no usable local snapshot, dismissing into an empty composer
        // produces a screen whose actions cannot succeed. Leave the detail
        // instead; cached lists never enter this full-screen error state.
        onDismiss: () => Navigator.of(context).maybePop(),
      ));
    }

    final open = _controller.openItemsSorted;
    final slots = _controller.openSlots;
    final done = _controller.doneItemsSorted;

    final items = CustomScrollView(
      controller: _itemsScroll,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        // Keyed slivers: the reorderable list and the running-low lines come
        // and go between them, and an unkeyed line would lose its state
        // (who just arrived, an ask already claimed) as the slots shift.
        if (_controller.groupId case final groupId?)
          SliverToBoxAdapter(
            key: const ValueKey('people-line-sliver'),
            child: ListPeopleLine(
              groupId: groupId,
              items: _controller.items,
              meId: _controller.userId,
              arrived: _arrivedMembers,
              pictures: _shoppingList,
            ),
          ),
        if (open.isNotEmpty)
          SliverReorderableList(
            itemCount: slots.length,
            onReorderItem: (from, to) => unawaited(_onReorderSlots(from, to)),
            itemBuilder: (context, slot) {
              final item = slots[slot];
              // A line ticked this visit keeps its place, empty, so the
              // lines below keep theirs (the list keys each by its index).
              if (_controller.holdsPlace(item)) {
                return SizedBox.shrink(
                    key: ValueKey('held-${_controller.rowKeyFor(item.id)}'));
              }
              if (_passing case final passing?
                  when slot >= passing.from && slot < passing.to) {
                return _PassedLine(
                  key: ValueKey('passed-${_controller.rowKeyFor(item.id)}'),
                  height: passing.height,
                  standing: _passed,
                );
              }
              final at = _controller.openIndexOfSlot(slot);
              return LinePlace(
                key: ValueKey(_controller.rowKeyFor(item.id)),
                slot: slot,
                first: at == 0,
                last: at == open.length - 1,
                child: _buildDismissibleItemRow(item, reorderable: true),
              );
            },
          ),
        if (_controller.groupId != null && _controller.listType == 'shopping')
          ValueListenableBuilder<bool>(
            valueListenable: _typing,
            builder: (context, _, __) => SliverToBoxAdapter(
              child: _typingAnItem
                  ? const SizedBox.shrink()
                  : RunningLowLines(
                      groupId: _controller.groupId!,
                      currentItemNames: _controller.items
                          .where((it) => !it.checked)
                          .map((it) => it.name.toLowerCase())
                          .toSet(),
                      currentCanonicalIds: _controller.items
                          .where((it) => !it.checked)
                          .map((it) => it.canonicalItemId)
                          .whereType<String>()
                          .toSet(),
                      onAdd: _addRestockSuggestion,
                    ),
            ),
          ),
        if (_controller.groupId case final groupId?)
          SliverToBoxAdapter(
            key: const ValueKey('household-lines-sliver'),
            child: ListHouseholdLines(
              groupId: groupId,
              listName: _controller.listName,
              items: _controller.items,
              meId: _controller.userId,
              currency: _controller.groupCurrency,
              pictures: _shoppingList,
              onArrived: (ids) => setState(() => _arrivedMembers = ids),
              onAsk: (ask) => setState(() => _householdAsk = ask),
            ),
          ),
        if (open.isEmpty && done.isNotEmpty)
          SliverToBoxAdapter(
            key: const ValueKey('all-done-sliver'),
            child: ListAllDonePanel(
              onClearChecked: () => _clearItems(onlyChecked: true),
              // The last priced line is ticked: the shop is done, and a
              // household of two or more can split it in one tap (D-79).
              onSplitShop: _offerSplitShop ? _generateExpense : null,
              pictures: _shoppingList,
              closing: _closing?.words,
              drawNow: _closing?.play ?? false,
              ink: LineInk.of(
                makerId:
                    _closing == null ? _controller.userId : _closing!.maker,
                meId: _controller.userId,
                roster: _controller.rosterIds,
                theme: Theme.of(context),
              ),
            ),
          ),
        if (done.isNotEmpty)
          SliverToBoxAdapter(
            child: ListDoneSectionHeader(
              doneCount: done.length,
              expanded: _controller.doneSectionExpanded,
              onToggle: _controller.toggleDoneSection,
            ),
          ),
        if (done.isNotEmpty && _controller.doneSectionExpanded)
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) => _buildDismissibleItemRow(done[index]),
              childCount: done.length,
            ),
          ),
        // Room to scroll the last lines up from the bottom edge.
        const SliverToBoxAdapter(
          child: SizedBox(height: MitlistSpacing.xxl * 2),
        ),
      ],
    );
    final scheme = Theme.of(context).colorScheme;
    // The add line stays at the top whatever the scroll, and what matches
    // the words being typed opens right under it, over the items: the list
    // does not move with every letter.
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: math.max(
                0,
                constraints.maxHeight - MitlistSpacing.space11,
              ),
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildAddLine(),
                  // Out of the way of the suggestions with the first letter.
                  ValueListenableBuilder(
                    valueListenable: _typing,
                    builder: (context, _, __) => _offerStaples &&
                            constraints.maxHeight >= kStapleChipsRoom
                        ? StapleChips(
                            onList: {
                              for (final i in _controller.items)
                                i.name.toLowerCase(),
                            },
                            onAdd: (word) => unawaited(_addStaple(word)),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ),
          Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
          Expanded(
            child: SuggestionsOverList(
              list: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: _onListTouched,
                onPointerUp: _onListLeft,
                onPointerCancel: _onListLeft,
                child: items,
              ),
              suggestions: ListenableBuilder(
                listenable: Listenable.merge(
                    [_controller.suggestionsRevision, _typing]),
                builder: (context, _) => _typingAnItem
                    ? TapRegion(
                        groupId: _composerTapGroup,
                        child: Listener(
                          onPointerDown: (_) => _pointerOnSuggestions = true,
                          onPointerUp: (_) => _releaseSuggestionPointer(),
                          onPointerCancel: (_) => _releaseSuggestionPointer(),
                          child: ListComposerSuggestions(
                            controller: _newItemController,
                            onAdd: _addItem,
                            suggestions: _controller.suggestions,
                            pictures: _shoppingList,
                            picker: _handedLine.picker,
                            onSuggestionSelected: (s, typedQuery) {
                              _pendingCanonicalId = s.canonicalItemId;
                              _pendingTypedQuery = typedQuery;
                            },
                          ),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAddLine() {
    final hint = _shoppingList && (_controller.items.isEmpty || _fromColdStart)
        ? AppLocalizations.of(context)!.coldStartComposerHint
        : null;
    final cached = _addLine;
    if (cached != null &&
        cached.pictures == _shoppingList &&
        cached.hint == hint) {
      return cached.line;
    }
    final line = ListAddLine(
      key: _addLineKey,
      pictures: _shoppingList,
      controller: _newItemController,
      focusNode: _composerFocusNode,
      tapRegionGroupId: _composerTapGroup,
      picker: _handedLine.picker,
      onAdd: _addItem,
      // Photos are read on the device, which a browser cannot do.
      onScan: _launchScan,
      hint: hint,
    );
    _addLine = (pictures: _shoppingList, hint: hint, line: line);
    return line;
  }

  Widget _buildDismissibleItemRow(ListItem item, {bool reorderable = false}) {
    // The line being edited holds live fields: always built fresh.
    if (_editingItemId == item.id) {
      _lineCache.remove(item.id);
      return _buildLine(item, reorderable: reorderable);
    }
    final photos = _controller.photosFor(item.id);
    final pending = _controller.pendingPhotoFor(item.id);
    final inputs = (
      item: item,
      reorderable: reorderable,
      left: _leftLineId == item.id,
      collapsing: _controller.isCollapsing(item.id),
      enters: _entering.contains(_controller.rowKeyFor(item.id)),
      ink: _lineInkFor(item),
      photo: (photos != null && photos.isNotEmpty) ? photos.first : null,
      photoBytes: _controller.photoBytesFor(item.id),
      photoSending: pending != null && !pending.failed,
      photoFailed: pending?.failed ?? false,
      currency: _controller.groupCurrency,
      category: _controller.categoryFor(item),
      pictures: _shoppingList,
    );
    final cached = _lineCache[item.id];
    if (cached != null && cached.inputs == inputs) return cached.line;
    final line = _buildLine(item, reorderable: reorderable);
    _lineCache[item.id] = (inputs: inputs, line: line);
    return line;
  }

  Widget _buildLine(ListItem item, {bool reorderable = false}) {
    final rowKey = _controller.rowKeyFor(item.id);
    return SettleCollapse(
      key: ValueKey(rowKey),
      collapsed: _controller.isCollapsing(item.id),
      onCollapsed: () {
        // It folds away here and grows open in Checked off, its words
        // gliding there from where they were, so the eye can follow it.
        if (_controller.doneSectionExpanded) {
          _entering.add(rowKey);
          final box = _lineContexts[rowKey]?.findRenderObject();
          if (box is RenderBox && box.attached) {
            _enterFrom[rowKey] = box.localToGlobal(Offset.zero);
          }
          _enterSpeed[rowKey] = _controller.markSpeed(item.id);
        }
        _controller.finishSettle(item.id);
      },
      child: ListLineMotion(
        itemId: rowKey,
        enters: _entering.contains(rowKey),
        from: _entering.contains(rowKey) ? _enterFrom[rowKey] : null,
        speed: _enterSpeed[rowKey] ?? 1,
        flash: _flash,
        onAttach: (id, context) => _lineContexts[id] = context,
        onDetach: (id, context) {
          if (identical(_lineContexts[id], context)) _lineContexts.remove(id);
        },
        onEntered: () {
          _entering.remove(rowKey);
          _enterFrom.remove(rowKey);
          _enterSpeed.remove(rowKey);
          // The add's contact: the line has landed.
          if (_landsWithContact.remove(rowKey) &&
              MitlistAnimations.enabled(context)) {
            MomentDirector.of(context).contact();
          }
          if (_revealAfterEnter == rowKey) {
            _revealAfterEnter = null;
            _scrollTo(rowKey, 0);
          }
        },
        child: _buildDismissibleCore(item, reorderable: reorderable),
      ),
    );
  }

  Widget _buildDismissibleCore(ListItem item, {bool reorderable = false}) {
    final editing = _editingItemId == item.id;
    return Dismissible(
      // The same row when its id becomes the server's: a field being typed in
      // stays the same field.
      key: ValueKey('dismiss-${_controller.rowKeyFor(item.id)}'),
      // A line being typed in does not swipe away under the thumb.
      direction: editing ? DismissDirection.none : DismissDirection.endToStart,
      // If another gesture holds the save lock, refuse the dismissal instead
      // of letting the row disappear while _deleteItem no-ops — that mismatch
      // crashes with "a dismissed Dismissible is still part of the tree".
      confirmDismiss: (_) async =>
          !_isOperationActive(_operationKey('item:${item.id}')),
      background: Container(
        color: Theme.of(context).colorScheme.error,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(
          horizontal: MitlistSpacing.md,
        ),
        child: AppIcon(
          name: 'trash',
          color: Theme.of(context).colorScheme.onError,
        ),
      ),
      // The removal's toast plays the haptic.
      onDismissed: (_) => _deleteItem(item),
      child: _buildItemRow(item, reorderable: reorderable),
    );
  }

  Widget _buildItemRow(ListItem item, {bool reorderable = false}) {
    final photos = _controller.photosFor(item.id);
    final photo = (photos != null && photos.isNotEmpty) ? photos.first : null;
    final pending = _controller.pendingPhotoFor(item.id);
    final editing = _editingItemId == item.id;

    final line = ListItemLine(
      item: item,
      editing: editing,
      fieldKey: _controller.rowKeyFor(item.id),
      editController: editing ? _editController : null,
      editFocusNode: editing ? _editFocusNode : null,
      noteController: editing ? _editNoteController : null,
      noteFocusNode: editing ? _editNoteFocusNode : null,
      showNoteField: editing && _editNoteOpen,
      editTapRegionGroupId: editing ? _editTapGroup : null,
      onToggle: (val) => _tickLine(item, val),
      onEdit: () => _startEdit(item),
      onEditAt: (offset) => _startEdit(item, caret: offset),
      onSubmitEdit: () => _commitEdit(thenAddNext: true),
      onSubmitNote: _commitEdit,
      photo: photo,
      photoBytes: _controller.photoBytesFor(item.id),
      photoSending: pending != null && !pending.failed,
      photoFailed: pending?.failed ?? false,
      onPhotoTap: pending != null && pending.failed
          ? () => _controller.retryPhoto(pending)
          : photo != null
              ? () => _viewEditPhoto(item)
              : null,
      currency: _controller.groupCurrency,
      claimed: item.claimedBy != null,
      showPicture: _shoppingList,
      category: _controller.categoryFor(item),
      ink: _lineInkFor(item),
      // Up or down a place, for a screen reader: by the line's id, so the
      // line need not be built again when its place changes.
      onMove: reorderable ? (by) => unawaited(_moveLine(item.id, by)) : null,
      focusNode: _leftLineId == item.id ? _leftLineFocusNode : null,
      onDelete: () {
        if (!_isOperationActive(_operationKey('item:${item.id}'))) {
          unawaited(_deleteItem(item));
        }
      },
    );
    if (!editing) return line;
    return TapRegion(
      groupId: _editTapGroup,
      onTapOutside: _onTapOutsideEdit,
      onTapUpOutside: _onTapUpOutsideEdit,
      child: line,
    );
  }

  /// The item being edited, as the list has it now.
  ListItem? get _editingItem {
    final id = _editingItemId;
    if (id == null) return null;
    return _itemNow(id);
  }

  /// [id]'s row on the list now. Just after its create synced the list may
  /// still show it under the id it had before: that row, under [id].
  ListItem? _itemNow(String id) {
    final items = _controller.items;
    final exact = items.where((i) => i.id == id).firstOrNull;
    if (exact != null) return exact;
    final before = items
        .where((i) => i.id != id && _controller.currentItemId(i.id) == id)
        .firstOrNull;
    return before == null ? null : listItemWithId(before, id);
  }

  /// A phone on its side with the keyboard up leaves room for the add line
  /// and one more: the line being edited, not its details over it. They are
  /// back when the keyboard goes or the phone is turned. One being typed in
  /// stays.
  bool _showsEditDetails(double height) =>
      height >= 160 ||
      _editQuantityFocusNode.hasFocus ||
      _editUnitFocusNode.hasFocus ||
      _editPriceFocusNode.hasFocus;

  /// The amount, unit, price, note, photo and delete controls of the line
  /// being edited, pinned above the keyboard.
  Widget _buildEditAccessory(ListItem item) {
    final photos = _controller.photosFor(item.id);
    final hasPhoto = photos != null && photos.isNotEmpty;
    return ListItemEditAccessory(
      // Not made anew when the line's id becomes the server's: the price
      // field would go from under the fingers.
      key: ValueKey('list-edit-accessory-${_controller.rowKeyFor(item.id)}'),
      itemName: item.name,
      quantityController: _editQuantityController,
      quantityFocusNode: _editQuantityFocusNode,
      unitController: _editUnitController,
      unitFocusNode: _editUnitFocusNode,
      priceController: _editPriceController,
      priceFocusNode: _editPriceFocusNode,
      noteController: _editNoteController,
      currency: _controller.groupCurrency,
      tapRegionGroupId: _editTapGroup,
      onInteract: _absorbAmountFromName,
      onReturnFocus: _editFocusNode.requestFocus,
      onNote: _openEditNote,
      onDone: _commitEdit,
      onDelete: () => _removeEditedItem(item),
      hasPhoto: hasPhoto,
      onAddPhoto: () => _whileEditPaused(item, () => _addItemPhoto(item)),
      onViewPhoto: () => _viewEditPhoto(item),
      onRemovePhoto: () => _removeItemPhoto(item),
      addedByName: _addedByName(item),
    );
  }

  /// Starts editing [item] in place, finishing any other line first. The
  /// caret goes to [caret] (where the name was tapped), else to the end.
  void _startEdit(ListItem item, {int? caret}) {
    if (_editingItemId == item.id) return;
    // An undo or redo in flight may still change this row; fields filled
    // from it now would show (and later diff against) what it is replacing.
    if (_isOperationActive(_operationKey('undo'))) return;
    if (_editingItemId != null) unawaited(_commitEdit());
    _editOriginal = item;
    _editController.text = item.name;
    _editController.selection = TextSelection.collapsed(
      offset: (caret ?? item.name.length).clamp(0, item.name.length),
    );
    _editNoteController.text = item.note;
    _editQuantityController.text = formatItemAmount(item.quantity);
    _editUnitController.text = item.unit;
    _editPriceController.text = formatPriceInput(
      item.priceCents,
      currency: _controller.groupCurrency,
    );
    setState(() {
      _editingItemId = item.id;
      _editNoteOpen = item.note.isNotEmpty;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editingItemId == item.id) {
        _editFocusNode.requestFocus();
      }
    });
  }

  /// Focus moved. Within the edit (name to price, price to note) nothing
  /// happens; once no field of the edit has it, the edit is committed. The
  /// check waits a frame because a field that is opening takes focus as it
  /// attaches, after the one it replaces let go.
  void _onEditFocusChanged() {
    if (_editingItemId == null) return;
    if (!_editFocusNode.hasFocus) _absorbAmountFromName();
    if (_editFocusCheckScheduled) return;
    _editFocusCheckScheduled = true;
    final session = _editingItemId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduleMicrotask(() {
        _editFocusCheckScheduled = false;
        if (!mounted ||
            _editingItemId != session ||
            _editPaused ||
            _editRekeying) {
          return;
        }
        if (_editFocusNodes.any((node) => node.hasFocus)) return;
        unawaited(_commitEdit());
      });
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _onTapOutsideEdit(PointerDownEvent event) {
    // A screen reader's activation elsewhere arrives as one synthetic down
    // with no up to follow: it is a tap, so commit now.
    if (event.pointer == 0 && event.timeStamp == Duration.zero) {
      unawaited(_commitEdit());
      return;
    }
    _editTapDownAt = event.position;
    _editTapDownItem = _editingItemId;
  }

  /// A tap (not a scroll) outside the line and its controls commits it.
  void _onTapUpOutsideEdit(PointerUpEvent event) {
    final downAt = _editTapDownAt;
    final downItem = _editTapDownItem;
    _editTapDownAt = null;
    _editTapDownItem = null;
    if (downAt == null || downItem == null || downItem != _editingItemId) {
      return;
    }
    if ((event.position - downAt).distance > kTouchSlop) return;
    unawaited(_commitEdit());
    // On a phone a touch outside does not unfocus the field, and once the
    // closed line's field detaches it would hand the keyboard back to the
    // add line if that had it earlier. A tap elsewhere ends the typing.
    _dropEditFocus();
  }

  /// "2 kg flour" typed into the name becomes the name "flour" with an
  /// amount of 2 kg, the way the add line reads it. Only a name the person
  /// changed is read, so an item called "7 Up" keeps its name.
  void _absorbAmountFromName() {
    final original = _editOriginal;
    if (original == null || _editingItemId == null) return;
    final text = _editController.text.trim();
    if (text == original.name.trim()) return;
    final parsed = parseComposerItem(text);
    if (parsed.name == text) return;
    _editController.value = TextEditingValue(
      text: parsed.name,
      selection: TextSelection.collapsed(offset: parsed.name.length),
    );
    _editQuantityController.text = formatItemAmount(parsed.quantity);
    if (parsed.unit.isNotEmpty) _editUnitController.text = parsed.unit;
  }

  void _openEditNote() {
    setState(() => _editNoteOpen = true);
    // Taken as the note field attaches, so the edit never loses focus.
    _editNoteFocusNode.requestFocus();
  }

  /// Runs [action] (picking or viewing a photo) with the edit kept open
  /// while the keyboard is away, then gives the keyboard back to the name.
  Future<void> _whileEditPaused(
    ListItem item,
    Future<void> Function() action,
  ) async {
    final editing = _editingItemId == item.id;
    if (editing) _editPaused = true;
    try {
      await action();
    } finally {
      if (editing) {
        _editPaused = false;
        // The action may have sent the item's create (a photo needs the
        // server row), moving the edit to the server id.
        if (mounted &&
            _editingItemId != null &&
            _editingItemId == _controller.currentItemId(item.id)) {
          _editFocusNode.requestFocus();
        }
      }
    }
  }

  Future<void> _viewEditPhoto(ListItem item) async {
    final photos = _controller.photosFor(item.id);
    if (photos == null || photos.isEmpty) return;
    await _whileEditPaused(
      item,
      () => ListItemPhotoViewer.show(context, photos.first),
    );
  }

  /// Saves the line being edited and closes it, in exactly one write of
  /// everything the person changed (none when nothing did). Emptied words
  /// remove the item (with undo), like deleting a line of a note. With
  /// [thenAddNext], the keyboard moves on to the add line, the way return
  /// starts the next line in a checklist.
  Future<void> _commitEdit({bool thenAddNext = false}) {
    final commit = _commitEditNow(thenAddNext: thenAddNext);
    _commitsInFlight.add(commit);
    return commit.whenComplete(() => _commitsInFlight.remove(commit));
  }

  Future<void> _commitEditNow({bool thenAddNext = false}) async {
    final id = _editingItemId;
    final original = _editOriginal;
    if (id == null || original == null) return;
    // Everything is read before the first await: a new edit may reuse the
    // fields as soon as this one is closed.
    final rawName = _editController.text.trim();
    final edit = ListItemEdit.diff(
      original,
      name: rawName,
      amount: _editQuantityController.text,
      unit: _editUnitController.text,
      note: _editNoteController.text,
      price: _editPriceController.text,
      currency: _controller.groupCurrency,
    );
    _endEditSession();
    if (thenAddNext) {
      _composerFocusNode.requestFocus();
    }
    final item = _itemNow(id);
    if (item == null) return;
    if (rawName.isEmpty) {
      await _deleteItem(item);
      return;
    }
    final l10n = AppLocalizations.of(context)!;
    if (edit.priceUnreadable) {
      // An unreadable price is dropped, not guessed at; say so.
      AppToast.error(context, l10n.listDetailCouldNotSetPrice);
    }
    if (!edit.hasChanges) return;
    try {
      await _controller.updateItemFields(
        item,
        name: edit.name,
        quantity: edit.quantity,
        unit: edit.unit,
        note: edit.note,
        priceCents: edit.priceCents,
      );
    } catch (_) {
      if (mounted) {
        AppToast.error(context, l10n.listDetailCouldNotUpdate);
      }
    }
  }

  void _endEditSession() {
    _editOriginal = null;
    _editTapDownAt = null;
    _editTapDownItem = null;
    setState(() {
      _editingItemId = null;
      _editNoteOpen = false;
    });
  }

  /// Takes the keyboard from whichever field of the (just closed) edit has
  /// it. Unfocused explicitly so focus stays on the screen, instead of the
  /// detaching field handing it back to the add line it came from.
  void _dropEditFocus() {
    for (final node in _editFocusNodes) {
      if (node.hasFocus) node.unfocus();
    }
  }

  /// Delete from the edit controls: the edit is dropped, not saved first.
  Future<void> _removeEditedItem(ListItem item) async {
    _endEditSession();
    _dropEditFocus();
    await _deleteItem(item);
  }

  /// Who to credit in the edit controls. Your own additions stay unlabelled:
  /// the point is spotting what the others asked for.
  String? _addedByName(ListItem item) {
    final addedBy = item.addedBy;
    if (addedBy == null || addedBy == _controller.userId) return null;
    return _controller.memberName(addedBy);
  }
}

/// Where a lone guest's "Invite code" and "Sign in" are ([ListGuestDoors]).
enum _GuestDoors { none, inBar, inMenu }

/// How many [_PassedLine]s are in the tree.
class _Standing {
  int count = 0;
}

/// The room of a line a far jump passes without building it
/// ([_ListDetailScreenState._passing]).
class _PassedLine extends StatefulWidget {
  const _PassedLine({
    super.key,
    required this.height,
    required this.standing,
  });

  final double height;
  final _Standing standing;

  @override
  State<_PassedLine> createState() => _PassedLineState();
}

class _PassedLineState extends State<_PassedLine> {
  @override
  void initState() {
    super.initState();
    widget.standing.count++;
  }

  @override
  void dispose() {
    widget.standing.count--;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(height: widget.height);
}
