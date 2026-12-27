import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/app_language.dart';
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
import '../../services/device_time_zone.dart';
import '../../services/first_home.dart';
import '../../services/guest_check.dart' show GuestCheckException;
import '../../services/product_events.dart';
import '../../services/prompt_budget.dart';
import '../../services/scan/grocery_suggestion_service.dart';
import '../../services/scan/household_suggestion_engine.dart';
import '../../sheets/join_household_sheet.dart';
import '../../storage/app_database.dart' show kGlobalGroupId;
import '../../utils/keeps_typing.dart' show movedFieldLosesTyping;
import '../../utils/silent_failure.dart';
import 'cold_start_draft.dart';

/// Makes the guest account, the household "Home" and its first list behind
/// the cold start's screen, and hands what was written there ([ColdStartDraft])
/// to the real list, which takes over the moment it exists
/// ([ColdStartHandoff]); offline it keeps trying, and what was typed waits.
class ColdStartHousehold implements ColdStartWork {
  /// [_app] is the app's providers: the hand-over outlives the screen.
  ColdStartHousehold(this._draft, this._app) {
    ProductEvents.instance.track(
      ProductEventName.welcomeShown,
      props: {'path': 'cold_start'},
    );
  }

  final ColdStartDraft _draft;
  final ProviderContainer _app;

  /// The server answers but takes no guest from here: this device cannot
  /// prove it is a real one (a phone without Google services), or too many
  /// came from its address. Once may be bad luck; twice in a row the person
  /// is told, and offered an account.
  int _refusals = 0;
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

  /// Who this browser knew after all, in place of a new guest.
  User? _cameBack;

  bool _begun = false;

  @override
  void begin() {
    if (_begun) return;
    _begun = true;
    unawaited(_run());
  }

  /// The server may only have been slow to say that someone's session is in
  /// this browser.
  @override
  void lookWhoseBrowser() => unawaited(_askWhoseBrowser());

  Future<void> _askWhoseBrowser() async {
    try {
      final auth = await _app.read(authServiceProviderAsync.future);
      final back = await auth.whoseBrowser();
      if (back == null || _draft.closed) return;
      _cameBack = back;
      begin();
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  @override
  Future<void> suggestRest(String words) async {
    try {
      if (!_app.exists(grocerySeedProvider) ||
          !_app.read(grocerySeedProvider).hasValue) {
        return;
      }
      final found = await _app.read(grocerySuggestionServiceProvider).suggest(
            words,
            kGlobalGroupId,
            suggestionContext: GrocerySuggestionContext.shoppingList,
          );
      if (_handedOff || words != _draft.suggestedFor) return;
      _draft.update(() => _draft.suggestions
          .setGrocerySuggestions(HouseholdSuggestionSource.catalog, found));
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  /// Makes the guest, the household and the list, retrying with backoff
  /// while the server cannot be reached. Ends when the list takes over, or
  /// when the server turns out not to offer a guest start (the welcome page
  /// then shows the account-first path on its own).
  Future<void> _run() async {
    var wait = const Duration(seconds: 2);
    while (!_draft.closed && !_handedOff) {
      if (_draft.paused) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        continue;
      }
      try {
        final done = await _attempt();
        if (done) return;
        // Set aside for an invite or a sign-in, not offline: goes on from
        // where it got to if they come back.
        if (_draft.paused) continue;
      } catch (_) {
        // Below: offline, or a step failed. Try again in a while.
      }
      if (_draft.closed) return;
      final refused = _refusals >= 2;
      if (!_draft.offline || refused != _draft.refused) {
        _draft.update(() => _draft
          ..offline = true
          ..refused = refused);
      }
      await Future<void>.delayed(wait);
      if (_draft.closed) return;
      wait = Duration(seconds: math.min(wait.inSeconds * 2, 30));
      _app.invalidate(serverProvidersAnswerProvider);
    }
  }

  static bool _isRefusal(ApiException e) =>
      e is GuestCheckException ||
      const {401, 403, 429}.contains(e.cause?.response?.statusCode);

  /// One go at the whole start. True when it is over (handed off, or this
  /// server keeps the account-first path); false or a throw to retry.
  Future<bool> _attempt() async {
    final features = await _app.read(serverFeaturesProvider.future);
    if (features.guestStart == false) return true;
    if (features.guestStart == null) {
      _refusals = 0;
      return false;
    }
    if (_draft.closed || _draft.paused) return false;
    final locale = _draft.locale;
    final l10n = appLocalizationsFor(locale);
    final auth = await _app.read(authServiceProviderAsync.future);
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
    if (_draft.paused) return false;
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
    if (_draft.paused) return false;
    final addedBy = guestId ?? auth.cachedMe?.id;
    await _doneTyping(list, addedBy: addedBy);
    if (_draft.paused) return false;
    await _handOff(list, addedBy: addedBy);
    return true;
  }

  /// The real list takes over. What was typed is written to it first, so it
  /// opens with the same lines on its first frame (and no undo step for
  /// them: they were not added there).
  Future<void> _handOff(ItemList list, {String? addedBy}) async {
    _handedOff = true;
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
      for (final (i, line) in _draft.lines.indexed)
        if (!_written.containsKey(i) && !_draft.ticked.contains(i)) line,
    ];
    _kept = false;
    unawaited(ColdStartLines.done());
    if (_cameBack == null) {
      ProductEvents.instance.track(
        ProductEventName.signupCompleted,
        props: {'method': 'guest', 'path': 'cold_start'},
      );
    }
    if (_draft.backWanted || _draft.closed) {
      // Back (or away) from the first list goes where the list's own back
      // goes.
      _app.read(pendingAuthNavigationProvider.notifier).state = '/lists';
    } else {
      final addLine = _draft.addLine;
      _app.read(coldStartHandoffProvider.notifier).state = ColdStartHandoff(
        listId: listId,
        lines: leftOver,
        itemIds: [
          for (final id in _written.values) _repo?.resolveItemId(id) ?? id,
        ],
        composerText: addLine.text.text,
        suggestions: _draft.suggestions,
        // Without the list to draw it opens with a blank body: no line to
        // carry over on its first frame.
        addLine: shown == null ? null : addLine,
        editItemId: switch (_written[_draft.editWanted]) {
          final id? when !addLine.focus.hasFocus =>
            _repo?.resolveItemId(id) ?? id,
          _ => null,
        },
        list: shown,
        items: shownItems,
      );
      _app.read(pendingAuthNavigationProvider.notifier).state =
          firstListPath(listId);
    }
    _app.read(isGuestProvider.notifier).state = _cameBack?.isGuest ?? true;
    _app.read(authStateProvider.notifier).state = true;
  }

  /// The list waits for an open menu, which would stay on top of it with this
  /// screen's own actions. With a screen reader in a browser it also waits
  /// until the add line is left, which cannot move while it is in use
  /// ([movedFieldLosesTyping]). They may type for long, or close the tab right
  /// after: what they add goes to the list and the server meanwhile.
  Future<void> _doneTyping(ItemList list, {String? addedBy}) async {
    Future<void>? sent;
    final addLine = _draft.addLine;
    // Who has only come back to an empty line loses no typing by going on.
    bool untouched() =>
        _cameBack != null && _draft.lines.isEmpty && addLine.text.text.isEmpty;
    while (!_draft.closed &&
        !_draft.paused &&
        // In a browser the pages themselves may still be waiting to come.
        (!_draft.pagesThere ||
            !_draft.backWanted &&
                (_draft.menuOpen ||
                    (movedFieldLosesTyping &&
                        addLine.focus.hasFocus &&
                        !untouched())))) {
      if (!_draft.menuOpen) {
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
      for (var i = 0; i < _draft.lines.length; i++) {
        final ticked = _draft.ticked.contains(i);
        try {
          var id = _written[i];
          if (id == null) {
            id = await writeFirstLine(repo, listId, _draft.lines[i],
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
      for (final (i, line) in _draft.lines.indexed)
        if (!_written.containsKey(i) && !_draft.ticked.contains(i)) line,
    ]);
  }

  @override
  bool write() {
    if (_repo == null) return false;
    _syncToList();
    return true;
  }

  @override
  void clear() {
    final repo = _repo, listId = _listId;
    if (repo == null || listId == null) return;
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

  @override
  Future<void> haveInvite(BuildContext context) async {
    if (_asking) return;
    _draft.update(() => _draft.paused = true);
    await _serverKnown();
    if (!context.mounted) return;
    await JoinHouseholdSheet.show(context, signedIn: false);
    if (!context.mounted) return;
    // Back without a code: the list goes on making itself. With one, the app
    // is already on its way to the invite (this screen is only not gone yet).
    final headed = GoRouter.of(context).routeInformationProvider.value.uri;
    if (headed.path == '/welcome' &&
        !headed.queryParameters.containsKey('invite')) {
      _draft.update(() => _draft.paused = false);
    } else {
      unawaited(ColdStartLines.disown());
    }
  }

  @override
  void signIn(BuildContext context) => _leaveFor(context, () => 'login');

  /// An account keeps the list: onboarding puts the lines on its first one.
  /// Without passwords a new account is made by Google or Apple, on the
  /// sign-in page.
  @override
  void createAccount(BuildContext context) {
    _leaveFor(context, () {
      final password =
          _app.read(oauthProvidersProvider).valueOrNull?.password ?? true;
      return password ? 'signup' : 'login';
    });
  }

  Future<void> _leaveFor(BuildContext context, String Function() page) async {
    if (_asking) return;
    _draft.update(() => _draft.paused = true);
    if (!_app.read(oauthProvidersProvider).hasValue) await _serverKnown();
    if (!context.mounted) return;
    unawaited(ColdStartLines.disown());
    context.goNamed(page());
  }

  bool _asking = false;

  /// What the invite sheet and the sign-in page say depends on what the server
  /// can do. Who pressed before the whole app was there is the first to ask,
  /// and waits a moment for the answer rather than see the words change.
  Future<void> _serverKnown() async {
    if (_app.read(serverFeaturesProvider).hasValue) return;
    _asking = true;
    try {
      await Future.wait<Object?>([
        _app.read(serverFeaturesProvider.future),
        _app.read(oauthProvidersProvider.future),
      ]).timeout(const Duration(seconds: 1));
    } catch (_) {
      // No answer: they open as they do without a connection.
    } finally {
      _asking = false;
    }
  }
}
