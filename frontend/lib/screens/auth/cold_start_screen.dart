import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/app_localizations.dart';
import '../../models/auth_models.dart';
import '../../models/list_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/grocery_provider.dart'
    show grocerySuggestionServiceProvider;
import '../../providers/list_provider.dart'
    show grocerySeedProvider, listRepositoryProvider;
import '../../providers/oauth_provider.dart';
import '../../repositories/list_repository.dart' show ListRepository;
import '../../services/api_error_mapper.dart' show ApiException;
import '../../services/canonical_display.dart' show groceryDisplayLang;
import '../../services/device_time_zone.dart';
import '../../services/first_home.dart';
import '../../services/first_list_page.dart';
import '../../services/first_list_words.dart';
import '../../services/guest_check.dart' show GuestCheckException;
import '../../services/product_events.dart';
import '../../services/prompt_budget.dart';
import '../../services/scan/everyday_groceries.dart';
import '../../services/scan/grocery_suggestion_service.dart';
import '../../services/scan/household_suggestion_engine.dart';
import '../../storage/app_database.dart' show kGlobalGroupId;
import '../../sheets/join_household_sheet.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../utils/keeps_typing.dart' show movedFieldLosesTyping;
import '../../utils/list_composer_parser.dart';
import '../../utils/list_line_match.dart';
import '../../utils/loaded_prefs.dart';
import '../../moments/ink.dart';
import '../../moments/line_ink.dart';
import '../../moments/moment.dart';
import '../../moments/moment_director.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/list/list_composer_bar.dart';
import '../../widgets/list/list_guest_doors.dart';
import '../../widgets/list/list_item_line.dart';
import '../../widgets/list/list_title_line.dart';
import '../../widgets/list/staple_chips.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../utils/silent_failure.dart';
import '../../widgets/spinner.dart';

/// A first launch on a server with `guest_start` (D-79): no welcome, slides
/// or tour. The screen is the household's first list, "Groceries", with the
/// add line focused, while the guest account, the household "Home" and the
/// list itself are made behind it. Lines typed meanwhile are kept on the
/// device ([ColdStartLines]) and handed to the real list, which takes over
/// the moment it exists ([ColdStartHandoff]); offline it keeps trying, and
/// what was typed waits. "Invite code" and "Sign in" sit in the corner, never
/// in the way.
///
/// In a browser nothing is made for a visit alone ([coldStartWaitsProvider]):
/// the account, household and list come with the first line added.
class ColdStartScreen extends ConsumerStatefulWidget {
  const ColdStartScreen({super.key});

  @override
  ConsumerState<ColdStartScreen> createState() => _ColdStartScreenState();
}

/// Whether the cold start makes nothing until the person does something. An
/// installed app's first launch is someone's; a page load is anyone's (a
/// crawler, a link preview, a private window, a second look), and each would
/// leave an account and a household behind.
final coldStartWaitsProvider = Provider<bool>((ref) => kIsWeb);

class _ColdStartScreenState extends ConsumerState<ColdStartScreen> {
  /// The add line, which the list takes over as it is.
  final _addLine = HandedAddLine();
  TextEditingController get _composer => _addLine.text;
  FocusNode get _composerFocus => _addLine.focus;
  final _scroll = ScrollController();
  final List<String> _lines = [];
  final Set<int> _ticked = {};
  bool _offline = false;

  /// The server answers but takes no guest from here: this device cannot
  /// prove it is a real one (a phone without Google services), or too many
  /// came from its address. Once may be bad luck; twice in a row the person
  /// is told, and offered an account.
  int _refusals = 0;
  bool _refused = false;
  bool _handedOff = false;

  // Set once the list exists (see [_syncToList]).
  ListRepository? _repo;
  String? _listId;
  String? _addedBy;
  Future<void> _writes = Future<void>.value();

  /// The lines not on the list yet are also kept on the device, until the
  /// hand-over is done.
  bool _kept = true;

  /// Lines on the list by their place here, and the tick each was saved with.
  final Map<int, String> _written = {};
  final Map<int, bool> _writtenTicked = {};

  /// The back arrow was tapped before the household existed: it is answered
  /// (with Lists) the moment the list is made. A second tap takes it back.
  bool _backWanted = false;

  /// The app's providers, for a hand-over that outlives this screen.
  late final ProviderContainer _app;

  /// The line whose words were tapped last: only the real list edits lines,
  /// so it opens with this one (unless the add line was taken up again).
  int? _editWanted;

  /// Someone headed for an invite or a sign-in: the list stops making
  /// itself, so their way in is not overtaken by a guest of its own.
  bool _paused = false;

  /// The app bar's menu is up.
  bool _menuOpen = false;

  @override
  void initState() {
    super.initState();
    _app = ProviderScope.containerOf(context, listen: false);
    ProductEvents.instance.track(
      ProductEventName.welcomeShown,
      props: {'path': 'cold_start'},
    );
    // Drawn in HTML already, and written on: this goes on from there.
    final page = ref.read(firstListPageProvider);
    final there = page?.state;
    // Lines from an earlier visit are on the first frame.
    final kept = loadedPrefs?.getStringList(ColdStartLines.key);
    if (page != null && there != null) {
      _page = page;
      _show(there);
      if (_typingAWord) _suggestFor(composerQuery(_composer.text));
      page.listen(_onPage);
    } else if (kept != null) {
      _lines.addAll(kept);
    } else if (loadedPrefs == null) {
      unawaited(_restoreLines());
    }
    _composer.addListener(_onComposerText);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_page case final page?) return page.ready();
      _composerFocus.requestFocus();
      _beginIfWanted();
    });
  }

  /// The HTML page this screen takes over from, while it is still in front.
  FirstListPage? _page;

  void _show(FirstListState there) {
    _lines
      ..clear()
      ..addAll(there.lines);
    _ticked
      ..clear()
      ..addAll(there.ticked);
    _backWanted = there.back;
    _editWanted = there.edit;
    _composer.value =
        TextEditingValue(text: there.text, selection: there.selection);
  }

  /// Behind the page this screen shows the same as it changes, so nothing
  /// moves when it goes.
  void _onPage(FirstListState there) {
    if (!mounted) return;
    setState(() => _show(there));
    if (there.last) unawaited(_takeOver(there));
  }

  Future<void> _takeOver(FirstListState there) async {
    final page = _page;
    if (page == null) return;
    _page = null;
    if (there.focused) _composerFocus.requestFocus();
    await WidgetsBinding.instance.endOfFrame;
    // What was typed in between still comes, before this is done.
    await page.leave();
    if (!mounted) return;
    _keepLines();
    switch (there.act) {
      case FirstListAct.invite:
        await _haveInvite();
      case FirstListAct.signIn:
        return _signIn();
      case null:
    }
    if (mounted) _beginIfWanted();
  }

  /// Lines typed before still need their list, and so does back.
  void _beginIfWanted() {
    if (_lines.isNotEmpty || _backWanted || !ref.read(coldStartWaitsProvider)) {
      _begin();
    } else {
      unawaited(_askWhoseBrowser());
    }
  }

  /// The server may only have been slow to say that someone's session is in
  /// this browser: they get their own list then, not a stranger's empty one.
  Future<void> _askWhoseBrowser() async {
    try {
      final auth = await ref.read(authServiceProviderAsync.future);
      final back = await auth.whoseBrowser();
      if (back == null || !mounted) return;
      _cameBack = back;
      _begin();
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  bool _begun = false;

  /// Starts making the account, household and list behind the screen, once.
  void _begin() {
    if (_begun) return;
    _begun = true;
    unawaited(_run());
  }

  bool get _typingAWord {
    final text = _composer.text;
    return text.trim().isNotEmpty && !text.contains('\n');
  }

  void _onComposerText() {
    final words = _typingAWord ? composerQuery(_composer.text) : '';
    if (words == _suggestedFor) return;
    setState(() => _suggestFor(words));
  }

  void _suggestFor(String words) {
    // The everyday words answer with the keystroke, as on the list.
    _suggestedFor = words;
    _suggestions
      ..beginQuery(words)
      ..setListItemSuggestions(linesLike(_items, words))
      ..setEveryday(everydayGroceries(words, lang: groceryDisplayLang));
    _suggestWait?.cancel();
    if (words.length < 2) return;
    _suggestWait = Timer(const Duration(milliseconds: 100),
        () => unawaited(_suggestRest(words)));
  }

  /// What fits the words being typed: the list's own engine, handed over to
  /// it with the rest.
  final _suggestions = HouseholdSuggestionEngine();
  String _suggestedFor = '';
  Timer? _suggestWait;

  /// The rarer things, once their names are read.
  Future<void> _suggestRest(String words) async {
    try {
      if (!ref.exists(grocerySeedProvider) ||
          !ref.read(grocerySeedProvider).hasValue) {
        return;
      }
      final found = await ref.read(grocerySuggestionServiceProvider).suggest(
            words,
            kGlobalGroupId,
            suggestionContext: GrocerySuggestionContext.shoppingList,
          );
      if (!mounted || _handedOff || words != _suggestedFor) return;
      setState(() => _suggestions.setGrocerySuggestions(
          HouseholdSuggestionSource.catalog, found));
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  /// A suggestion already here: a ticked one comes back, an open one stays.
  void _picked(HouseholdSuggestion picked) {
    if (!picked.isOnList) return;
    // With an amount, or among others, it goes in as typed.
    if (splitComposerItems(_composer.text).length > 1 ||
        !isBareItem(parseAddLine(_composer.text))) {
      return;
    }
    _addLines([picked.name]);
    _composer.clear();
    _composerFocus.requestFocus();
  }

  List<ListItem> get _items => firstListItems(_lines, _ticked);

  @override
  void dispose() {
    _suggestWait?.cancel();
    _composer.removeListener(_onComposerText);
    _addLine.leave();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _restoreLines() async {
    final saved = await ColdStartLines.read();
    // Once the list exists its lines are on it, by their places here.
    if (!mounted || saved.isEmpty || _listId != null) return;
    setState(() => _lines.insertAll(0, saved));
    _begin();
  }

  List<String> get _openLines => [
        for (final (i, line) in _lines.indexed)
          if (!_ticked.contains(i)) line,
      ];

  void _add() {
    final text = _composer.text.trim();
    if (text.isEmpty) return;
    _addLines(splitComposerItems(text));
    _composer.clear();
    _composerFocus.requestFocus();
  }

  void _addLines(List<String> added) {
    final lines = [
      for (final line in added)
        if (!_alreadyHere(line, alone: added.length == 1)) line,
    ];
    if (lines.isEmpty) return;
    // The add's contact (plan 072): one light haptic as the line goes on.
    final director = MomentDirector.of(context);
    director.play(lines.length == 1
        ? ItemAdded('cold-start-${_lines.length}')
        : ItemsAdded(lines.length));
    director.contact();
    setState(() => _lines.addAll(lines));
    WidgetsBinding.instance.addPostFrameCallback((_) => _showLastLine());
    _keepLines();
    _begin();
  }

  /// Brings the line just added into view, as the list does.
  void _showLastLine() {
    if (!mounted || !_scroll.hasClients) return;
    final end = math.max(
      0.0,
      _scroll.position.maxScrollExtent - MitlistSpacing.xxl,
    );
    if (end <= _scroll.offset) return;
    if (!MitlistAnimations.enabled(context)) return _scroll.jumpTo(end);
    unawaited(_scroll.animateTo(end,
        duration: SpringCurve.settleTime(MitlistSprings.snap),
        curve: const SpringCurve(MitlistSprings.snap)));
  }

  /// The same thing a second time is not a second line, as on the list: a
  /// ticked one comes back, an open one is said to be there. With an amount
  /// it is more of it, a line of its own until the list exists.
  bool _alreadyHere(String line, {required bool alone}) {
    final item = parseAddLine(line);
    if (!isBareItem(item)) return false;
    final there = matchingThing(_items, item.name);
    if (there == null) return false;
    final at = there.position;
    if (_ticked.contains(at)) {
      _toggle(at);
    } else if (alone) {
      AppToast.info(
          context,
          AppLocalizations.of(context)!
              .listDetailItemAlreadyOnList(there.name));
    }
    return true;
  }

  /// Makes the guest, the household and the list, retrying with backoff
  /// while the server cannot be reached. Ends when the list takes over, or
  /// when the server turns out not to offer a guest start (the welcome page
  /// then shows the account-first path on its own).
  Future<void> _run() async {
    var wait = const Duration(seconds: 2);
    while (mounted && !_handedOff) {
      if (_paused) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        continue;
      }
      try {
        final done = await _attempt();
        if (done) return;
        // Set aside for an invite or a sign-in, not offline: goes on from
        // where it got to if they come back.
        if (_paused) continue;
      } catch (_) {
        // Below: offline, or a step failed. Try again in a while.
      }
      if (!mounted) return;
      final refused = _refusals >= 2;
      if (!_offline || refused != _refused) {
        setState(() {
          _offline = true;
          _refused = refused;
        });
      }
      await Future<void>.delayed(wait);
      if (!mounted) return;
      wait = Duration(seconds: math.min(wait.inSeconds * 2, 30));
      ref.invalidate(serverProvidersAnswerProvider);
    }
  }

  /// Who this browser knew after all, in place of a new guest.
  User? _cameBack;

  static bool _isRefusal(ApiException e) =>
      e is GuestCheckException ||
      const {401, 403, 429}.contains(e.cause?.response?.statusCode);

  /// One go at the whole start. True when it is over (handed off, or this
  /// server keeps the account-first path); false or a throw to retry.
  Future<bool> _attempt() async {
    final features = await ref.read(serverFeaturesProvider.future);
    if (features.guestStart == false) return true;
    if (features.guestStart == null) {
      _refusals = 0;
      return false;
    }
    if (!mounted || _paused) return false;
    final l10n = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context);
    final auth = await ref.read(authServiceProviderAsync.future);
    // A guest made on an earlier go (its household failed) is reused.
    String? guestId;
    if (!await auth.isAuthenticated()) {
      // A guest_start server takes the language and zone with the guest, so
      // its notifications and household days are right from the start. A
      // refusal is retried like being offline: the list stays usable on the
      // device meanwhile ([_refusals]).
      try {
        final made = await auth.createGuest(
          language: locale.languageCode,
          // Never held up by the platform: a zone that does not come in a
          // second is left to the app's later report.
          timeZone: await deviceTimeZone()
              .timeout(const Duration(seconds: 1), onTimeout: () => null),
        );
        guestId = made.user?.id;
        if (made.cameBack) _cameBack = made.user;
        _refusals = 0;
      } on ApiException catch (e) {
        _refusals = _isRefusal(e) ? _refusals + 1 : 0;
        rethrow;
      }
    }
    // Headed for an invite or a sign-in meanwhile: theirs to finish.
    if (_paused) return false;
    // From here a launch after a kill finds them signed in, and finishes
    // writing what was typed ([placeKeptFirstLines]).
    final owner = guestId ?? auth.cachedMe?.id;
    if (owner != null) await ColdStartLines.own(owner);
    // From here on it finishes even when this screen was left meanwhile (the
    // browser's back, an installed web app's back gesture): the guest
    // exists, so the app must know it is signed in, or Home and Lists stay
    // empty until the page is reloaded.
    _app.read(promptBudgetProvider).markFirstRun();
    final list = await makeFirstHome(_app.read, l10n, locale: locale);
    // Not over: closing the invite sheet again takes this list after all (the
    // next go finds the household and list just made).
    if (_paused) return false;
    final addedBy = guestId ?? auth.cachedMe?.id;
    await _doneTyping(list, addedBy: addedBy);
    if (_paused) return false;
    await _handOff(list, addedBy: addedBy);
    return true;
  }

  /// The real list takes over. What was typed is written to it first, so it
  /// opens with the same lines on its first frame (and no undo step for
  /// them: they were not added there).
  ///
  /// Reads and writes go through the app's container, not this screen's
  /// [ref], so they still land when the screen has been left meanwhile.
  Future<void> _handOff(ItemList list, {String? addedBy}) async {
    _handedOff = true;
    final app = _app;
    ItemList? shown;
    var shownItems = const <ListItem>[];
    var listId = list.id;
    try {
      final repo = await _open(list, addedBy: addedBy);
      // Every write done, those of lines added or ticked meanwhile too, then
      // the list read as its screen will first draw it.
      while (true) {
        final pending = _writes;
        await pending;
        final saved = await repo.getListWithItemsOnce(list.id);
        if (!identical(pending, _writes)) continue;
        shown = saved.list ?? list;
        shownItems = saved.items;
        // Sent already, it may have the server's id by now.
        listId = repo.resolveListId(listId);
        break;
      }
    } catch (_) {
      // The list loads itself; lines not written go in through its add line.
      shown = null;
    }
    // From here to the list's first frame nothing waits: what is on this
    // screen now is what the list shows.
    final leftOver = [
      for (final (i, line) in _lines.indexed)
        if (!_written.containsKey(i) && !_ticked.contains(i)) line,
    ];
    _kept = false;
    unawaited(ColdStartLines.done());
    if (_cameBack == null) {
      ProductEvents.instance.track(
        ProductEventName.signupCompleted,
        props: {'method': 'guest', 'path': 'cold_start'},
      );
    }
    if (_backWanted || !mounted) {
      // Back (or away) from the first list goes where the list's own back
      // goes.
      app.read(pendingAuthNavigationProvider.notifier).state = '/lists';
    } else {
      app.read(coldStartHandoffProvider.notifier).state = ColdStartHandoff(
        listId: listId,
        lines: leftOver,
        itemIds: [
          for (final id in _written.values) _repo?.resolveItemId(id) ?? id,
        ],
        composerText: _composer.text,
        suggestions: _suggestions,
        // Without the list to draw it opens with a blank body: no line to
        // carry over on its first frame.
        addLine: shown == null ? null : _addLine,
        editItemId: switch (_written[_editWanted]) {
          final id? when !_composerFocus.hasFocus =>
            _repo?.resolveItemId(id) ?? id,
          _ => null,
        },
        list: shown,
        items: shownItems,
      );
      app.read(pendingAuthNavigationProvider.notifier).state =
          firstListPath(listId);
    }
    app.read(isGuestProvider.notifier).state = _cameBack?.isGuest ?? true;
    app.read(authStateProvider.notifier).state = true;
  }

  /// The list waits for an open menu, which would stay on top of it with this
  /// screen's own actions. With a screen reader in a browser it also waits
  /// until the add line is left, which cannot move while it is in use
  /// ([movedFieldLosesTyping]). They may type for long, or close the tab right
  /// after: what they add goes to the list and the server meanwhile.
  Future<void> _doneTyping(ItemList list, {String? addedBy}) async {
    Future<void>? sent;
    // Who has only come back to an empty line loses no typing by going on.
    bool untouched() =>
        _cameBack != null && _lines.isEmpty && _composer.text.isEmpty;
    while (mounted &&
        !_paused &&
        !_backWanted &&
        (_menuOpen ||
            (movedFieldLosesTyping &&
                _composerFocus.hasFocus &&
                !untouched()))) {
      if (!_menuOpen) {
        final repo = _repo ?? await _open(list, addedBy: addedBy);
        if (!identical(sent, _writes)) {
          final writes = sent = _writes;
          unawaited(writes
              .then((_) => repo.drainOutboxOnce())
              .catchError(reportSilentFailure));
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
  }

  /// From here on what is on this screen is written to [list].
  Future<ListRepository> _open(ItemList list, {String? addedBy}) async {
    final repo = await _app.read(listRepositoryProvider.future);
    _repo = repo;
    _listId = list.id;
    _addedBy = addedBy;
    _syncToList();
    return repo;
  }

  /// Once the list exists, every line goes straight onto it, in order and
  /// with its tick, so a line added or ticked while the hand-over runs (or
  /// in the moment before the list takes over) is never lost. One pass at a
  /// time, each reading the screen as it is then.
  void _syncToList() {
    final repo = _repo, listId = _listId;
    if (repo == null || listId == null) return;
    _writes = _writes.then((_) async {
      await _keepUnwritten();
      for (var i = 0; i < _lines.length; i++) {
        final ticked = _ticked.contains(i);
        try {
          var id = _written[i];
          if (id == null) {
            id = await writeFirstLine(repo, listId, _lines[i],
                addedBy: _addedBy);
            if (id == null) continue;
            _written[i] = id;
            _writtenTicked[i] = false;
            await _keepUnwritten();
          }
          if (_writtenTicked[i] != ticked) {
            await repo.updateItemOfflineFirst(
                listId, id, UpdateListItemRequest(checked: ticked));
            _writtenTicked[i] = ticked;
          }
        } catch (_) {
          // Left for the list's own add line (see [_handOff]).
        }
      }
    });
  }

  /// Keeps only what is not on the list yet, so a launch after a kill writes
  /// each line once.
  Future<void> _keepUnwritten() async {
    if (!_kept) return;
    await ColdStartLines.write([
      for (final (i, line) in _lines.indexed)
        if (!_written.containsKey(i) && !_ticked.contains(i)) line,
    ]);
  }

  /// Saves the lines for a later launch until the list exists; after that
  /// they are on it.
  void _keepLines() {
    if (_repo != null) {
      _syncToList();
    } else {
      unawaited(ColdStartLines.write(_openLines));
    }
  }

  /// Lines Check all ticked: they land without motion.
  final Set<int> _still = {};

  void _toggle(int i) {
    final director = MomentDirector.of(context);
    _still.remove(i);
    if (_ticked.contains(i)) {
      director.touch();
    } else {
      director.play(ItemTicked('cold-start-$i'),
          reduceMotion: MediaQuery.of(context).disableAnimations);
    }
    setState(() {
      _ticked.contains(i) ? _ticked.remove(i) : _ticked.add(i);
      _keepLines();
    });
  }

  void _edit(int i) {
    _editWanted = i;
    _composerFocus.unfocus();
  }

  void _back() {
    MomentDirector.of(context).touch();
    setState(() => _backWanted = !_backWanted);
    // Lists, where back goes, needs the household.
    if (_backWanted) _begin();
  }

  void _checkAll() {
    // One write, one moment: the ticks land without a stroke each.
    final open = [
      for (var i = 0; i < _lines.length; i++)
        if (!_ticked.contains(i)) i,
    ];
    _still.addAll(open);
    setState(() => _ticked.addAll(open));
    _keepLines();
  }

  void _clear() {
    final repo = _repo, listId = _listId;
    if (repo != null && listId != null) {
      // Already on the list: cleared there too.
      final ids = _written.values.toList();
      _written.clear();
      _writtenTicked.clear();
      _writes = _writes.then((_) async {
        for (final id in ids) {
          try {
            await repo.deleteItemOfflineFirst(listId, id);
          } catch (e, st) {
            reportSilentFailure(e, st);
          }
        }
      });
    }
    setState(() {
      _lines.clear();
      _ticked.clear();
      _editWanted = null;
    });
    unawaited(ColdStartLines.write(const []));
  }

  Future<void> _haveInvite() async {
    setState(() => _paused = true);
    await JoinHouseholdSheet.show(context, signedIn: false);
    if (!mounted) return;
    // Back without a code: the list goes on making itself. With one, the app
    // is already on its way to the invite (this screen is only not gone yet).
    final headed = GoRouter.of(context).routeInformationProvider.value.uri;
    if (headed.path == '/welcome' &&
        !headed.queryParameters.containsKey('invite')) {
      setState(() => _paused = false);
    } else {
      unawaited(ColdStartLines.disown());
    }
  }

  void _signIn() => _leaveFor('login');

  /// An account keeps the list: onboarding puts the lines on its first one.
  /// Without passwords a new account is made by Google or Apple, on the
  /// sign-in page.
  void _createAccount() {
    final password =
        ref.read(oauthProvidersProvider).valueOrNull?.password ?? true;
    _leaveFor(password ? 'signup' : 'login');
  }

  void _leaveFor(String page) {
    setState(() => _paused = true);
    unawaited(ColdStartLines.disown());
    context.goNamed(page);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final open = _openLines;
    // As the list's own bar decides, with room for its undo arrow.
    final doorsFit = ListGuestDoors.fit(
      context,
      title: l10n.coldStartListName,
      otherActions: 0,
    );
    return Scaffold(
      // The list's own app bar (list_detail_screen.dart), so the swap to it
      // is not seen: back, the title line, the two doors, the menu.
      appBar: MitlistAppBar(
        showStandardActions: false,
        leadingWidth: ListGuestDoors.leadingWidth,
        titleSpacing: 0,
        leading: IconButton(
          key: const ValueKey('cold-start-back'),
          // Held until the household exists, then answered with Lists.
          icon: _backWanted
              ? const SizedBox.square(
                  dimension: 18,
                  child: AppSpinner(size: AppSpinnerSize.sm),
                )
              : const AppIcon(name: 'arrowLeft'),
          tooltip: l10n.commonBack,
          onPressed: _back,
        ),
        title: ListTitleLine(
          name: l10n.coldStartListName,
          household: l10n.coldStartHouseholdName,
          done: _ticked.length,
          total: _lines.length,
        ),
        actions: [
          if (doorsFit)
            ...ListGuestDoors.buttons(
              l10n,
              keyPrefix: 'cold-start',
              onInvite: _haveInvite,
              onSignIn: _signIn,
            ),
          PopupMenuButton<String>(
            onOpened: () => _menuOpen = true,
            onCanceled: () => _menuOpen = false,
            key: const ValueKey('cold-start-menu'),
            icon: const AppIcon(name: 'ellipsisVertical'),
            tooltip: l10n.listOptionsTooltip,
            onSelected: (value) {
              _menuOpen = false;
              switch (value) {
                case 'have_invite':
                  unawaited(_haveInvite());
                case 'sign_in':
                  _signIn();
                case 'clear_all':
                  _clear();
                default:
                  _checkAll();
              }
            },
            itemBuilder: (context) => [
              if (!doorsFit) ...[
                PopupMenuItem(
                  value: 'have_invite',
                  child: Text(l10n.coldStartHaveInvite),
                ),
                PopupMenuItem(
                  value: 'sign_in',
                  child: Text(l10n.coldStartSignIn),
                ),
                const PopupMenuDivider(),
              ],
              PopupMenuItem(
                value: 'complete_all',
                child: Text(l10n.listDetailCheckAll),
              ),
              const PopupMenuDivider(),
              PopupMenuItem(
                value: 'clear_all',
                child: Text(
                  l10n.listDetailClearTitle,
                  style: textTheme.bodyMedium?.copyWith(color: scheme.error),
                ),
              ),
            ],
          ),
        ],
      ),
      body: LayoutBuilder(
          builder: (context, constraints) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // As on the list: with the keyboard up on a small phone the add
                  // line and its suggestions scroll on their own.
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
                          ListAddLine(
                            key: _addLine.key,
                            pictures: true,
                            controller: _composer,
                            focusNode: _composerFocus,
                            tapRegionGroupId: _addLine.tapGroup,
                            picker: _addLine.picker,
                            onAdd: _add,
                            hint: l10n.coldStartComposerHint,
                          ),
                          // As the list offers them (list_detail_screen.dart
                          // `_offerStaples`), so the row is the same across the swap.
                          if (open.length < 3 &&
                              !_typingAWord &&
                              constraints.maxHeight >= kStapleChipsRoom)
                            StapleChips(
                              onList: {for (final l in _lines) l.toLowerCase()},
                              onAdd: (word) => _addLines([word]),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Divider(
                      height: 1, thickness: 1, color: scheme.outlineVariant),
                  Expanded(
                    child: SuggestionsOverList(
                      suggestions: _typingAWord
                          ? TapRegion(
                              groupId: _addLine.tapGroup,
                              child: ListComposerSuggestions(
                                controller: _composer,
                                onAdd: _add,
                                suggestions: _suggestions.suggestions,
                                pictures: true,
                                picker: _addLine.picker,
                                onSuggestionSelected: (s, _) => _picked(s),
                              ),
                            )
                          : const SizedBox.shrink(),
                      list: ListView(
                        controller: _scroll,
                        padding:
                            const EdgeInsets.only(bottom: MitlistSpacing.xxl),
                        children: [
                          for (var i = 0; i < _lines.length; i++)
                            ListItemLine(
                              key: ValueKey('cold-start-line-$i'),
                              item: firstListItem(_lines, _ticked, i),
                              showPicture: true,
                              // The person's own tick, drawn by the pen (plan 072);
                              // its haptic plays as the pen lifts.
                              ink: LineInk(
                                hand: InkHand.plain,
                                ink: InkColor.plain(scheme),
                                own: true,
                                animate: !_still.contains(i),
                              ),
                              onToggle: (_) => _toggle(i),
                              onEdit: () => _edit(i),
                            ),
                        ],
                      ),
                    ),
                  ),
                  // The bar at the top says it too: with the keyboard up on a
                  // small phone the list needs the room more.
                  if (_offline &&
                      constraints.maxHeight >= kStapleChipsRoom * 1.5)
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.all(MitlistSpacing.md),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _refused
                                  ? l10n.coldStartRefused
                                  : l10n.coldStartOffline,
                              key: ValueKey(_refused
                                  ? 'cold-start-refused'
                                  : 'cold-start-offline'),
                              textAlign: TextAlign.center,
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            if (_refused) ...[
                              const SizedBox(height: MitlistSpacing.sm),
                              AppButton(
                                key: const ValueKey('cold-start-account'),
                                text: l10n.authSignupCreateAccount,
                                variant: AppButtonVariant.outline,
                                onPressed: _createAccount,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                ],
              )),
    );
  }
}
