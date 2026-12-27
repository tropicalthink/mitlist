import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb, listEquals, setEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../first/rest.dart';
import '../../l10n/first_words.dart';
import '../../models/list_models.dart';
import '../../moments/ink.dart';
import '../../moments/line_ink.dart';
import '../../moments/moment.dart';
import '../../moments/moment_director.dart';
import '../../services/first_lines.dart';
import '../../services/first_list_page.dart';
import '../../services/first_list_items.dart';
import '../../services/scan/everyday_groceries.dart';
import '../../services/scan/household_suggestion_engine.dart';
import '../../services/words/display_lang.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../utils/app_update.dart' show reloadIfAppUpdated;
import '../../utils/keeps_typing.dart' show movedFieldLosesTyping;
import '../../utils/list_composer_parser.dart';
import '../../utils/list_line_match.dart';
import '../../utils/loaded_prefs.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/list/list_composer_bar.dart';
import '../../widgets/list/list_guest_doors.dart';
import '../../widgets/list/list_line.dart';
import '../../widgets/list/list_title_line.dart';
import '../../widgets/list/staple_chips.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/spinner.dart';
import 'cold_start_draft.dart';

/// A first launch on a server with `guest_start` (D-79): no welcome, slides
/// or tour. The screen is the household's first list, "Groceries", with the
/// add line focused, while the guest account, the household "Home" and the
/// list itself are made behind it. Lines typed meanwhile are kept on the
/// device ([ColdStartLines]) and handed to the real list, which takes over
/// the moment it exists ([ColdStartHandoff]); offline it keeps trying, and
/// what was typed waits. "Invite code" and "Sign in" sit in the corner, never
/// in the way.
///
/// This is only the screen and what is on it ([ColdStartDraft]); all that is
/// made behind it is [ColdStartWork]'s. A browser draws it with a tenth of the
/// app's code: nothing here may import more (first/rest_of_app.dart), and the
/// rest, asked for once this can be written on, goes on around it
/// ([standing]).
///
/// In a browser nothing is made for a visit alone ([coldStartWaitsProvider]):
/// the account, household and list come with the first line added.
class ColdStartScreen extends ConsumerStatefulWidget {
  ColdStartScreen() : super(key: standing);

  /// The one there is: the app's pages take it over as it stands, with its
  /// words and the keyboard's focus, when they come after it.
  static final standing = GlobalKey(debugLabel: 'cold start');

  @override
  ConsumerState<ColdStartScreen> createState() => _ColdStartScreenState();
}

/// Whether the cold start makes nothing until the person does something. An
/// installed app's first launch is someone's; a page load is anyone's (a
/// crawler, a link preview, a private window, a second look), and each would
/// leave an account and a household behind.
final coldStartWaitsProvider = Provider<bool>((ref) => kIsWeb);

class _ColdStartScreenState extends ConsumerState<ColdStartScreen> {
  final _draft = ColdStartDraft();

  /// Null while the rest of the app has not come.
  ColdStartWork? _work;

  HandedAddLine get _addLine => _draft.addLine;
  TextEditingController get _composer => _addLine.text;
  FocusNode get _composerFocus => _addLine.focus;
  List<String> get _lines => _draft.lines;
  Set<int> get _ticked => _draft.ticked;
  HouseholdSuggestionEngine get _suggestions => _draft.suggestions;
  final _scroll = ScrollController();
  late final _app = ProviderScope.containerOf(context, listen: false);

  /// The household, or the look for whose browser this is, was wanted before
  /// the rest of the app was there.
  bool _begun = false;
  bool _asked = false;

  /// What was pressed before the pages were there.
  FirstListAct? _act;

  @override
  void initState() {
    super.initState();
    _draft.addListener(_drawAgain);
    if (restOfApp case final rest?) {
      _draft.pagesThere = true;
      _startWork(rest);
    }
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
      _put(kept);
    } else if (loadedPrefs == null) {
      unawaited(_restoreLines());
    }
    _composer.addListener(_onComposerText);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      loadThings().then((_) => _wordsHere(), onError: (_) {
        // They come with the rest of the app (_bringRest).
      });
      if (_page case final page?) return page.ready();
      _composerFocus.requestFocus();
      _beginIfWanted();
      _bringRest();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _draft.locale = Localizations.localeOf(context);
  }

  void _drawAgain() {
    if (mounted) setState(() {});
  }

  /// In a browser the words of things come once the list is drawn; the lines
  /// then get their pictures and what is being typed its suggestions.
  void _wordsHere() {
    if (!mounted) return;
    setState(() {
      // The household's list, once there, has the lines as they are.
      if (_work == null) _put([..._lines], {..._ticked}, _draft.editWanted);
      if (_typingAWord) _suggestFor(composerQuery(_composer.text));
    });
  }

  /// Puts [lines] on the list, each as the add line would have: the page
  /// drawn before the app keeps what was typed as it is, so "milk, eggs" is
  /// one line there and two here, and the same thing in other words one.
  void _put(List<String> lines, [Set<int> ticked = const {}, int? edit]) {
    _lines.clear();
    _ticked.clear();
    _draft.editWanted = null;
    for (final (i, line) in lines.indexed) {
      for (final part in splitComposerItems(line)) {
        final item = parseAddLine(part);
        final there =
            isBareItem(item) ? matchingThing(_items, item.name) : null;
        final at = there?.position ?? _lines.length;
        if (there == null) {
          _lines.add(part);
          if (ticked.contains(i)) _ticked.add(at);
        } else if (!ticked.contains(i)) {
          _ticked.remove(at);
        }
        if (edit == i) _draft.editWanted ??= at;
      }
    }
  }

  void _startWork(RestOfApp rest) {
    final work = _work = rest.coldStart(_draft, _app);
    if (_begun) {
      work.begin();
    } else if (_asked) {
      work.lookWhoseBrowser();
    }
  }

  /// In a browser the rest of the app comes once this can be written on, and
  /// is tried for as long as the network is gone.
  Future<void> _bringRest() async {
    if (_work != null) return;
    var wait = const Duration(seconds: 2);
    while (true) {
      try {
        final rest = await loadRest(_draft.locale);
        if (!mounted) return;
        _wordsHere();
        unawaited(rest.start());
        ref.read(restProvider.notifier).state = rest;
        _startWork(rest);
        await rest.ready(_app);
        if (!mounted) return;
        break;
      } catch (_) {
        // A deploy replaced the files: the page comes again with the new ones,
        // and the lines are kept.
        if (!mounted || await reloadIfAppUpdated() || !mounted) return;
        _draft.update(() => _draft.offline = true);
      }
      await Future<void>.delayed(wait);
      if (!mounted) return;
      wait = Duration(seconds: math.min(wait.inSeconds * 2, 30));
    }
    // An open menu belongs to this page's navigator, and a field a screen
    // reader types in cannot move.
    while (_draft.menuOpen ||
        movedFieldLosesTyping && _composerFocus.hasFocus && _act == null) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      if (!mounted) return;
    }
    if (_draft.offline) _draft.update(() => _draft.offline = false);
    ref.read(pagesProvider.notifier).state = true;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    _draft.pagesThere = true;
    switch (_act) {
      case FirstListAct.invite:
        setState(() => _act = null);
        await _haveInvite();
      case FirstListAct.signIn:
        _signIn();
      case null:
    }
  }

  /// The HTML page this screen takes over from, while it is still in front.
  FirstListPage? _page;
  FirstListState? _shown;

  void _show(FirstListState there) {
    final before = _shown;
    _shown = there;
    if (before == null ||
        !listEquals(before.lines, there.lines) ||
        !setEquals(before.ticked, there.ticked) ||
        before.edit != there.edit) {
      _put(there.lines, there.ticked, there.edit);
    }
    _draft.backWanted = there.back;
    // Once told to take over, this field may have letters of its own.
    if (there.last && !there.focused) return;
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
    unawaited(_bringRest());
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
    if (_lines.isNotEmpty ||
        _draft.backWanted ||
        !ref.read(coldStartWaitsProvider)) {
      _begin();
    } else {
      _asked = true;
      _work?.lookWhoseBrowser();
    }
  }

  /// Starts making the account, household and list behind the screen, once.
  void _begin() {
    if (_begun) return;
    _begun = true;
    _work?.begin();
  }

  bool get _typingAWord {
    final text = _composer.text;
    return text.trim().isNotEmpty && !text.contains('\n');
  }

  void _onComposerText() {
    final words = _typingAWord ? composerQuery(_composer.text) : '';
    if (words == _draft.suggestedFor) return;
    setState(() => _suggestFor(words));
  }

  void _suggestFor(String words) {
    // The everyday words answer with the keystroke, as on the list.
    _draft.suggestedFor = words;
    _suggestions
      ..beginQuery(words)
      ..setListItemSuggestions(linesLike(_items, words))
      ..setEveryday(everydayGroceries(words, lang: groceryDisplayLang));
    _suggestWait?.cancel();
    if (words.length < 2) return;
    _suggestWait = Timer(const Duration(milliseconds: 100),
        () => unawaited(_work?.suggestRest(words) ?? Future<void>.value()));
  }

  Timer? _suggestWait;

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
    _draft
      ..removeListener(_drawAgain)
      ..dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _restoreLines() async {
    final saved = await ColdStartLines.read();
    // Once the list exists its lines are on it, by their places here.
    if (!mounted || saved.isEmpty || (_work?.write() ?? false)) return;
    setState(() => _lines.insertAll(0, saved));
    _begin();
  }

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
      AppToast.info(context,
          firstWordsOf(context).listDetailItemAlreadyOnList(there.name));
    }
    return true;
  }

  /// Saves the lines for a later launch until the list exists; after that
  /// they are on it.
  void _keepLines() {
    if (_work?.write() ?? false) return;
    unawaited(ColdStartLines.write(_draft.openLines));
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
    _draft.editWanted = i;
    _composerFocus.unfocus();
  }

  void _back() {
    MomentDirector.of(context).touch();
    setState(() => _draft.backWanted = !_draft.backWanted);
    // Lists, where back goes, needs the household.
    if (_draft.backWanted) _begin();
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
    _work?.clear();
    setState(() {
      _lines.clear();
      _ticked.clear();
      _draft.editWanted = null;
    });
    unawaited(ColdStartLines.write(const []));
  }

  /// Both open a page: before there are any, the button waits with a spinner.
  Future<void> _haveInvite() async {
    if (!ref.read(pagesProvider)) {
      return setState(() => _act = FirstListAct.invite);
    }
    await _work?.haveInvite(context);
  }

  void _signIn() {
    if (!ref.read(pagesProvider)) {
      return setState(() => _act = FirstListAct.signIn);
    }
    _work?.signIn(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = firstWordsOf(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final open = _draft.openLines;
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
        leading: IconButton(
          key: const ValueKey('cold-start-back'),
          // Held until the household exists, then answered with Lists.
          icon: _draft.backWanted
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
              waiting: _act,
            ),
          PopupMenuButton<String>(
            onOpened: () => _draft.menuOpen = true,
            onCanceled: () => _draft.menuOpen = false,
            key: const ValueKey('cold-start-menu'),
            icon: const AppIcon(name: 'ellipsisVertical'),
            tooltip: l10n.listOptionsTooltip,
            onSelected: (value) {
              _draft.menuOpen = false;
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
                            ListLine(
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
                  if (_draft.offline &&
                      constraints.maxHeight >= kStapleChipsRoom * 1.5)
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.all(MitlistSpacing.md),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _draft.refused
                                  ? l10n.coldStartRefused
                                  : l10n.coldStartOffline,
                              key: ValueKey(_draft.refused
                                  ? 'cold-start-refused'
                                  : 'cold-start-offline'),
                              textAlign: TextAlign.center,
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            if (_draft.refused) ...[
                              const SizedBox(height: MitlistSpacing.sm),
                              AppButton(
                                key: const ValueKey('cold-start-account'),
                                text: l10n.authSignupCreateAccount,
                                variant: AppButtonVariant.outline,
                                onPressed: () => _work?.createAccount(context),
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
