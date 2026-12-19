import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/app_localizations.dart';
import '../../models/list_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/list_provider.dart' show listRepositoryProvider;
import '../../providers/oauth_provider.dart';
import '../../services/device_time_zone.dart';
import '../../services/first_home.dart';
import '../../services/product_events.dart';
import '../../services/prompt_budget.dart';
import '../../sheets/join_household_sheet.dart';
import '../../theme/spacing.dart';
import '../../utils/list_composer_parser.dart' show splitComposerItems;
import '../../utils/haptics.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/list/list_composer_bar.dart';
import '../../widgets/list/list_guest_doors.dart';
import '../../widgets/list/list_item_line.dart';
import '../../widgets/list/list_title_line.dart';
import '../../widgets/list/staple_chips.dart';
import '../../widgets/mitlist_app_bar.dart';

/// A first launch on a server with `guest_start` (D-79): no welcome, slides
/// or tour. The screen is the household's first list, "Groceries", with the
/// add line focused, while the guest account, the household "Home" and the
/// list itself are made behind it. Lines typed meanwhile are kept on the
/// device ([ColdStartLines]) and handed to the real list, which takes over
/// the moment it exists ([ColdStartHandoff]); offline it keeps trying, and
/// what was typed waits. "Invite code" and "Sign in" sit in the corner, never
/// in the way.
class ColdStartScreen extends ConsumerStatefulWidget {
  const ColdStartScreen({super.key});

  @override
  ConsumerState<ColdStartScreen> createState() => _ColdStartScreenState();
}

class _ColdStartScreenState extends ConsumerState<ColdStartScreen> {
  final _composer = TextEditingController();
  final _composerFocus = FocusNode();
  final List<String> _lines = [];
  final Set<int> _ticked = {};
  bool _offline = false;
  bool _handedOff = false;

  /// The back arrow was tapped before the household existed: it is answered
  /// (with Lists) the moment the list is made. A second tap takes it back.
  bool _backWanted = false;

  /// The app's providers, for a hand-over that outlives this screen.
  late final ProviderContainer _app;

  /// Someone headed for an invite or a sign-in: the list stops making
  /// itself, so their way in is not overtaken by a guest of its own.
  bool _paused = false;

  @override
  void initState() {
    super.initState();
    _app = ProviderScope.containerOf(context, listen: false);
    ProductEvents.instance.track(
      ProductEventName.welcomeShown,
      props: {'path': 'cold_start'},
    );
    unawaited(_restoreLines());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _composerFocus.requestFocus();
      unawaited(_run());
    });
  }

  @override
  void dispose() {
    _composer.dispose();
    _composerFocus.dispose();
    super.dispose();
  }

  Future<void> _restoreLines() async {
    final saved = await ColdStartLines.read();
    if (!mounted || saved.isEmpty) return;
    setState(() => _lines.insertAll(0, saved));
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

  void _addLines(List<String> lines) {
    if (lines.isEmpty) return;
    unawaited(Haptics.light());
    setState(() => _lines.addAll(lines));
    unawaited(ColdStartLines.write(_openLines));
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
      } catch (_) {
        // Below: offline, or a step failed. Try again in a while.
      }
      if (!mounted) return;
      if (!_offline) setState(() => _offline = true);
      await Future<void>.delayed(wait);
      if (!mounted) return;
      wait = Duration(seconds: math.min(wait.inSeconds * 2, 30));
      ref.invalidate(serverProvidersAnswerProvider);
    }
  }

  /// One go at the whole start. True when it is over (handed off, or this
  /// server keeps the account-first path); false or a throw to retry.
  Future<bool> _attempt() async {
    final features = await ref.read(serverFeaturesProvider.future);
    if (features.guestStart == false) return true;
    if (features.guestStart == null) return false;
    if (!mounted || _paused) return false;
    final l10n = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context);
    final auth = await ref.read(authServiceProviderAsync.future);
    // A guest made on an earlier go (its household failed) is reused.
    String? guestId;
    if (!await auth.isAuthenticated()) {
      // A guest_start server takes the language and zone with the guest, so
      // its notifications and household days are right from the start. A
      // refusal (429 when too many guests come from here) is retried like
      // being offline: the list stays usable on the device meanwhile.
      final made = await auth.createGuest(
        language: locale.languageCode,
        // Never held up by the platform: a zone that does not come in a
        // second is left to the app's later report.
        timeZone: await deviceTimeZone()
            .timeout(const Duration(seconds: 1), onTimeout: () => null),
      );
      guestId = made.user?.id;
    }
    // Headed for an invite or a sign-in meanwhile: theirs to finish.
    if (_paused) return false;
    // From here on it finishes even when this screen was left meanwhile (the
    // browser's back, an installed web app's back gesture): the guest
    // exists, so the app must know it is signed in, or Home and Lists stay
    // empty until the page is reloaded.
    _app.read(promptBudgetProvider).markFirstRun();
    final list = await makeFirstHome(_app.read, l10n, locale: locale);
    if (_paused) return true;
    await _handOff(list, addedBy: guestId ?? auth.cachedMe?.id);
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
    final lines = _openLines;
    var itemIds = const <String>[];
    var leftOver = const <String>[];
    var shown = list;
    var shownItems = const <ListItem>[];
    try {
      final repo = await app.read(listRepositoryProvider.future);
      itemIds = await writeFirstLines(repo, list.id, lines, addedBy: addedBy);
      // What the list screen draws first, so the swap shows nothing new.
      final saved = await repo.getListWithItemsOnce(list.id);
      shown = saved.list ?? list;
      shownItems = saved.items;
    } catch (_) {
      // The list's own add line takes them instead.
      if (itemIds.isEmpty) leftOver = lines;
    }
    unawaited(ColdStartLines.write(const []));
    ProductEvents.instance.track(
      ProductEventName.signupCompleted,
      props: {'method': 'guest', 'path': 'cold_start'},
    );
    if (_backWanted || !mounted) {
      // Back (or away) from the first list goes where the list's own back
      // goes.
      app.read(pendingAuthNavigationProvider.notifier).state = '/lists';
    } else {
      app.read(coldStartHandoffProvider.notifier).state = ColdStartHandoff(
        listId: list.id,
        lines: leftOver,
        itemIds: itemIds,
        composerText: _composer.text,
        list: shown,
        items: shownItems,
      );
      app.read(pendingAuthNavigationProvider.notifier).state =
          firstListPath(list.id);
    }
    app.read(isGuestProvider.notifier).state = true;
    app.read(authStateProvider.notifier).state = true;
  }

  void _back() {
    unawaited(Haptics.selection());
    setState(() => _backWanted = !_backWanted);
  }

  void _checkAll() {
    setState(() => _ticked.addAll(List.generate(_lines.length, (i) => i)));
    unawaited(ColdStartLines.write(_openLines));
  }

  void _clear() {
    setState(() {
      _lines.clear();
      _ticked.clear();
    });
    unawaited(ColdStartLines.write(const []));
  }

  Future<void> _haveInvite() async {
    setState(() => _paused = true);
    await JoinHouseholdSheet.show(context, signedIn: false);
    // Back without a code: the list goes on making itself.
    if (mounted && GoRouterState.of(context).uri.path == '/welcome') {
      setState(() => _paused = false);
    }
  }

  void _signIn() {
    setState(() => _paused = true);
    context.goNamed('login');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final open = _openLines;
    final now = DateTime.now();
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
                  child: CircularProgressIndicator(strokeWidth: 2),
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
            key: const ValueKey('cold-start-menu'),
            icon: const AppIcon(name: 'ellipsisVertical'),
            tooltip: l10n.listOptionsTooltip,
            onSelected: (value) => switch (value) {
              'have_invite' => unawaited(_haveInvite()),
              'sign_in' => _signIn(),
              'clear_all' => _clear(),
              _ => _checkAll(),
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
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListAddLine(
            controller: _composer,
            focusNode: _composerFocus,
            onAdd: _add,
            hint: l10n.coldStartComposerHint,
          ),
          if (open.length < 3)
            StapleChips(
              onList: {for (final l in open) l.toLowerCase()},
              onAdd: (word) => _addLines([word]),
            ),
          Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: MitlistSpacing.xxl),
              children: [
                for (final (i, line) in _lines.indexed)
                  ListItemLine(
                    key: ValueKey('cold-start-line-$i'),
                    item: ListItem(
                      id: 'cold-start-$i',
                      listId: 'cold-start',
                      name: line,
                      quantity: 1,
                      unit: '',
                      checked: _ticked.contains(i),
                      position: i,
                      createdAt: now,
                      updatedAt: now,
                    ),
                    showPicture: true,
                    onToggle: (_) => setState(() {
                      _ticked.contains(i) ? _ticked.remove(i) : _ticked.add(i);
                      unawaited(ColdStartLines.write(_openLines));
                    }),
                    onEdit: () {},
                  ),
              ],
            ),
          ),
          if (_offline)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(MitlistSpacing.md),
                child: Text(
                  l10n.coldStartOffline,
                  key: const ValueKey('cold-start-offline'),
                  textAlign: TextAlign.center,
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
