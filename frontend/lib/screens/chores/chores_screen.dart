import 'dart:async';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:logger/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../l10n/app_localizations.dart';
import '../../models/chore_models.dart';
import '../../models/cleaning_models.dart';
import '../../models/group_models.dart' show GroupMemberProfile;
import '../../moments/line_ink.dart';
import '../../moments/moment.dart';
import '../../moments/moment_director.dart';
import '../../moments/pieces/closing_line.dart';
import '../../moments/re_ink_host.dart';
import '../../moments/ripple_line.dart';
import '../../providers/chore_provider.dart';
import '../../providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import '../../providers/group_provider.dart';
import '../../providers/list_provider.dart';
import '../../providers/oauth_provider.dart';
import '../../providers/thread_provider.dart';
import '../../router.dart' show BottomNavScaffold, currentGroupIdProvider;
import '../../services/chore_actions.dart';
import '../../services/group_id_validator.dart';
import '../../services/response_cache_interceptor.dart';
import '../../services/sse_service.dart' show SseEvent;
import '../../sheets/area_week_sheet.dart';
import '../../sheets/chore_creation_sheet.dart';
import '../../sheets/chore_turn_sheet.dart';
import '../../sheets/chore_zones_sheet.dart';
import '../../sheets/cleaning_plan_sheet.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../utils/active_group_context.dart';
import '../../utils/area_week.dart';
import '../../utils/calendar_days.dart';
import '../../utils/chore_catalog.dart';
import '../../utils/chore_day.dart';
import '../../utils/chore_hints.dart';
import '../../utils/chore_next_due.dart';
import '../../utils/chore_note.dart';
import '../../utils/chore_starter.dart';
import '../../utils/chore_turn.dart';
import '../../utils/chore_words.dart';
import '../../utils/cleaning_draft.dart';
import '../../utils/cleaning_plan.dart';
import '../../utils/coalesced_refresh.dart';
import '../../utils/connection_trouble.dart';
import '../../utils/friendly_error.dart';
import '../../utils/live_events.dart';
import '../../utils/loaded_prefs.dart';
import '../../utils/member_stays.dart';
import '../../utils/on_screen.dart';
import '../../utils/ripples.dart';
import '../../utils/shell_tab_load.dart';
import '../../utils/silent_failure.dart';
import '../../utils/thread_ledger.dart';
import '../../widgets/add_button.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_refresh.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/chip.dart';
import '../../widgets/chores/chore_note_view.dart';
import '../../widgets/chores/chore_parts.dart';
import '../../widgets/chores/plan_table.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/link_row.dart';
import '../../widgets/load_error_state.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/moving_rows.dart';
import '../../widgets/steady_sliver.dart';
import 'chore_lines.dart';
import 'chore_rows.dart';
import 'chore_starter_screen.dart';

enum _ChoreMenuAction { starter, plan, away, manageZones }

/// What stands under the note.
enum _Under { coming, lately, plan }

/// The household's chores as a note to the reader: whose they are today in a
/// few sentences that write themselves anew, and under it what comes up or
/// what was done.
class ChoresScreen extends ConsumerStatefulWidget {
  const ChoresScreen({super.key, this.item});

  /// The chore a link or a notification is about: its turn opens over the
  /// note.
  final String? item;

  @override
  ConsumerState<ChoresScreen> createState() => _ChoresScreenState();
}

/// A chore crossed off and still standing in its old sentence: how it was,
/// and whose pen.
typedef _Crossed = ({CurrentChore before, String by, bool own});

class _ChoresScreenState extends ConsumerState<ChoresScreen> with OnScreen {
  bool _isLoading = true;

  /// The household's chores were read, on this visit or before it: with none
  /// there, there are none.
  bool _read = false;
  bool _hasError = false;
  bool _refreshFailed = false;
  bool _hasHousehold = false;
  String? _groupId;

  /// [ChoresScreen.item], until its turn has been opened.
  late String? _linked = widget.item;

  /// The household's chores as the device has them, and its cleaning plan.
  List<CurrentChore> _current = const [];
  CleaningPlan? _plan;

  /// Chores done or taken back on this screen, shown so until the device's
  /// own copy says it.
  final Map<String, CurrentChore> _here = {};

  /// Chores crossed off here or by a housemate just now (plan 072): the note
  /// and the rows say so in their old words until it is written anew.
  final Map<String, _Crossed> _crossed = {};

  /// Writes the note anew, once nobody has touched it for a moment: a name
  /// someone is about to press never slides away under them.
  Timer? _rewrite;

  /// A finger is on the note.
  bool _touched = false;

  /// The chore whose subtasks are open under its sentence.
  String? _open;

  /// The last subtask was ticked: the chore follows.
  Timer? _allTicked;

  /// The housemate whose badge is pressed.
  String? _about;

  /// What was picked to stand under the note; null for what the household
  /// lives by: its plan where it has one, else what comes up.
  _Under? _under;

  /// What to press in a home without chores, for as long as this visit
  /// lasts.
  bool _suggests = false;

  /// The newest thank you not told before, until it is read.
  NoteThanks? _thanks;
  Timer? _thanksGo;

  /// Whether this visit says how a chore is crossed off: null until there is
  /// one to cross off.
  bool? _tapHint;
  SharedPreferences? _prefs;

  /// The name a chore made here keeps in the note once the server gives it
  /// another: the same words, not new ones.
  final Map<String, String> _names = {};

  /// When what the note says changes by itself: midnight, or a housemate who
  /// stopped halfway.
  Timer? _clock;
  late final AppLifecycleListener _life;

  /// Open turns due this week at the last read, for the week's Closed line;
  /// null until read in this visit.
  Map<String, String?>? _weekOpen;
  String? _weekGroup;

  /// Who finished the week's last turn and when, for whose hand draws the
  /// Closed line.
  String? _lastDoneBy;

  /// The week's Closed line, once every turn due this week is done during
  /// this visit: whose hand draws it, its words, whether it draws now.
  ({String? maker, String words, bool play})? _weekClosing;

  /// The week was finished while a row still played its own moment: the
  /// line waits for it (one thing at a time).
  bool _weekClosingOwed = false;

  /// Rows as last built, with what they were built from.
  final Map<String, (Object, Widget)> _rows = {};

  /// Parts of the tab the person opened on this visit.
  bool _restOpen = false;

  /// The tab asked something on this visit and got its answer: no other
  /// question follows it.
  bool _asked = false;

  /// The question on the screen.
  Widget? _askShown;

  /// Until when a fresh start is not offered again here.
  DateTime? _startAgainQuiet;

  /// The part of the home the tab is narrowed to, where a big household has
  /// several. For this visit only: "what's left upstairs" is a question of
  /// the moment.
  String? _zoneFilter;

  AppLocalizations get _l10n => AppLocalizations.of(context)!;
  StreamSubscription<List<CurrentChore>>? _sub;
  StreamSubscription<SseEvent>? _groupEventsSub;
  late final CoalescedRefresh<String> _membersLive =
      CoalescedRefresh(_loadMembers);
  final Logger _logger = Logger();

  /// The household's members as last read, for the names and whose stay ends
  /// soon (D-62).
  List<GroupMemberProfile> _members = const [];
  ChorePeople _people = ChorePeople.none;
  String? _myUserId;
  bool _householdChangedWhileHidden = false;

  /// The household's time away that is not over; null until read, or when
  /// the server has no away mode (then the app does not offer it).
  List<MemberAway>? _away;

  /// The reader's own time away that ended lately and passed turns on
  /// (plan 072, thread 6), newest first.
  List<MemberAway> _awayEnded = const [];

  /// "Your turns are yours again.", in the away line for this visit.
  String? _awayBackLine;

  /// The household whose time away was asked for last, answered or not: a
  /// change to it is told only once [_away] can say whether it still holds.
  String? _awayReadFor;

  bool _tabLoadStarted = false;

  @override
  void initState() {
    super.initState();
    withPrefs((prefs) {
      if (!mounted) return;
      loadedPrefs == null ? setState(() => _prefs = prefs) : _prefs = prefs;
    });
    _life = AppLifecycleListener(onResume: _laterNow);
    WidgetsBinding.instance.addPostFrameCallback((_) => _activateTabIfNeeded());
  }

  @override
  void didUpdateWidget(ChoresScreen old) {
    super.didUpdateWidget(old);
    if (widget.item == old.item || widget.item == null) return;
    _linked = widget.item;
    _openLinked();
  }

  /// Opens what a link asked for, once the chore and the household's people
  /// are there; afterwards the address is the tab's own again, so that the
  /// next link to it is a new one.
  void _openLinked() {
    final id = _linked;
    if (id == null || _people.living.isEmpty || _turn(id) == null) return;
    _linked = null;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await _openTurn(id);
      if (!mounted || widget.item != id) return;
      Router.neglect(context, () => context.goNamed('chores'));
    });
  }

  @override
  void cameOnScreen() {
    if (_householdChangedWhileHidden) {
      _householdChangedWhileHidden = false;
      _loadChores();
      return;
    }
    // Another day that began meanwhile is there already ([_watchTheClock]);
    // only the hint is built anew, for whom it still helps.
    if ((_prefs, _myUserId) case (final prefs?, final me?)
        when _current.isNotEmpty && ChoreHints.showsTap(prefs, me)) {
      setState(() {});
    }
    unawaited(_lookForThanks());
  }

  /// Leaving the tab puts what was said once away. With nothing to put away
  /// nothing is built: this runs while the next tab slides in.
  @override
  void leftScreen() {
    _thanksGo?.cancel();
    final hinted = _tapHint ?? false;
    _tapHint = null;
    if (!hinted &&
        _awayBackLine == null &&
        _thanks == null &&
        _open == null &&
        _about == null &&
        _suggests == _current.isEmpty &&
        _crossed.isEmpty) {
      return;
    }
    setState(() {
      _awayBackLine = null;
      _thanks = null;
      _open = null;
      _about = null;
      // With nothing there yet the few to press stay.
      _suggests = _current.isEmpty;
      _writeAnew();
    });
  }

  void _activateTabIfNeeded() {
    if (_tabLoadStarted || !mounted) return;
    final insideShell =
        context.findAncestorWidgetOfExactType<BottomNavScaffold>() != null;
    if (insideShell && !shouldActivateShellTab(ref, choresShellTabIndex)) {
      return;
    }
    _tabLoadStarted = true;
    _loadChores();
  }

  @override
  void dispose() {
    _rewrite?.cancel();
    _allTicked?.cancel();
    _clock?.cancel();
    _thanksGo?.cancel();
    _life.dispose();
    _sub?.cancel();
    _groupEventsSub?.cancel();
    _membersLive.cancel();
    super.dispose();
  }

  // ---- Reading ---------------------------------------------------------------

  Future<void> _loadChores() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _hasError = false;
    });
    try {
      await ref.read(currentGroupIdProvider.notifier).ensureLoaded();
      final groups = await ref.read(cachedGroupsProvider.future);
      final groupId = resolveActiveGroupId(
        groups,
        ref.read(currentGroupIdProvider),
      );
      if (!isValidGroupId(groupId)) {
        if (!mounted) return;
        setState(() {
          _current = const [];
          _hasHousehold = false;
          _isLoading = false;
        });
        return;
      }
      final repo = await ref.read(choreRepositoryProvider.future);

      await _sub?.cancel();
      if (!mounted) return;
      final gid = groupId!;
      if (_groupId != gid) {
        setState(() {
          if (_groupId != null) _leaveHousehold();
          _groupId = gid;
        });
        unawaited(_readQuiet(gid));
      }
      // Its people as this device last heard of them: the first note names
      // them, instead of saying it again a moment later.
      if (_people.living.isEmpty) await _savedPeople(gid);
      final read = await repo.hasReadChores(gid);
      if (!mounted || _groupId != gid) return;
      _read = _read || read;
      _sub = repo.watchCurrentChores(gid).listen((currentChores) {
        if (!mounted) return;
        _apply(currentChores);
      });

      // Attach SSE so completions from other household members arrive live.
      final sseService = ref.read(sseServiceProvider);
      repo.attachSse(sseService, gid);
      // Zones live on the household, so a zone another member adds arrives
      // as a group update, not a chore event. Without this the chips stay
      // stale until the next cold start for everyone but the person who
      // added it.
      await _groupEventsSub?.cancel();
      _groupEventsSub = sseService.events.listen((event) {
        if (!mounted || event.groupId != gid) return;
        if (event.type == 'group:updated' || event.isResync) {
          unawaited(refreshCachedGroups(ref));
        }
        // Someone joined, left or goes by a new name: the rows, and who can
        // be handed a turn, say so.
        if (event.changesMembers) _membersLive.schedule(gid);
      });

      final cached = await repo.getCurrentChoresOnce(gid);
      if (!mounted) return;
      _apply(cached);

      // Names only label rows the cache already painted.
      unawaited(_loadMembers(gid));

      // Background refresh; keep cache if it fails, but surface that the list
      // may be stale so the user isn't acting on silently-old data.
      unawaited(repo.refreshCurrentChores(gid).then((_) async {
        // What was stored, not [_current]: the news of it may come after this,
        // and a home with chores would be asked what needs doing there.
        final stored = _isLoading ? await repo.getCurrentChoresOnce(gid) : null;
        if (!mounted || _groupId != gid) return;
        _read = true;
        if (_isLoading) _apply(stored ?? _current);
        if (_refreshFailed) setState(() => _refreshFailed = false);
      }).catchError((Object e) {
        _logger.w('Background chores refresh failed', error: e);
        if (!mounted) return;
        setState(() {
          // Offline is not news: the app-wide banner already says so, and the
          // cache is all there is to show.
          if (!isConnectionTrouble(e)) _refreshFailed = true;
          // Never read here, and it did not come: that is not a home without
          // chores.
          if (_isLoading) {
            _isLoading = false;
            _hasError = true;
          }
        });
      }));

      unawaited(_loadAway(gid));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _hasError = true;
        _isLoading = false;
      });
    }
  }

  /// What was read or said about the household left behind: none of it is
  /// true of the next one, whose own answers may be slow or offline.
  void _leaveHousehold() {
    _away = null;
    _awayEnded = const [];
    _awayBackLine = null;
    _awayReadFor = null;
    _weekClosing = null;
    _weekClosingOwed = false;
    _lastDoneBy = null;
    _members = const [];
    _people = ChorePeople.none;
    _current = const [];
    _plan = null;
    _here.clear();
    _writeAnew();
    _open = _about = null;
    _thanks = null;
    _under = null;
    _suggests = _read = false;
    _restOpen = _asked = false;
    _askShown = null;
    _startAgainQuiet = null;
    _zoneFilter = null;
    _rows.clear();
  }

  Future<void> _savedPeople(String gid) async {
    try {
      final service = await ref.read(groupServiceProviderAsync.future);
      // Who reads it is on the device too. Where it is not, the note does not
      // wait for the server to say.
      String? me;
      unawaited(ref
          .read(currentUserIdProvider.future)
          .then((id) => me = id, onError: (Object _) => null));
      final members = await ResponseCacheInterceptor.savedOnly(
          () => service.listMembers(gid));
      if (!mounted || _groupId != gid || _members.isNotEmpty) return;
      setState(() {
        _myUserId = me;
        _members = members;
        _people = ChorePeople.of(members, me: me);
      });
      _openLinked();
    } catch (_) {
      // Never read here: the household is asked for it (_loadMembers).
    }
  }

  /// Who lives here, for the names in the note and whom a turn can go to.
  Future<void> _loadMembers(String gid) async {
    try {
      final me = await ref.read(currentUserIdProvider.future);
      if (!mounted || _groupId != gid) return;
      if (me != null && me != _myUserId) {
        setState(() {
          _myUserId = me;
          _people = ChorePeople.of(_members, me: me);
        });
      }
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
    try {
      final groupService = await ref.read(groupServiceProviderAsync.future);
      final members = await groupService.listMembers(gid);
      if (!mounted || _groupId != gid) return;
      setState(() {
        _members = members;
        _people = ChorePeople.of(members, me: _myUserId);
      });
      unawaited(_lookForThanks());
      _openLinked();
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  /// Who is away, and whether the reader just came back.
  Future<void> _loadAway(String gid) async {
    try {
      final service = await ref.read(choreServiceProviderAsync.future);
      final away = await service.listAway(gid);
      if (!mounted || _groupId != gid) return;
      final today = dateOnly(DateTime.now());
      setState(() {
        _awayReadFor = gid;
        _away = away == null
            ? null
            : [
                for (final a in away)
                  if (!a.endsOn.isBefore(today)) a,
              ];
        _awayEnded = [
          for (final a in away ?? const <MemberAway>[])
            if (a.endsOn.isBefore(today) && a.handed > 0) a,
        ];
      });
      unawaited(_lookForAwayBack());
    } catch (e) {
      _logger.w('Away fetch failed', error: e);
      if (mounted && _groupId == gid) setState(() => _awayReadFor = gid);
    }
  }

  void _apply(List<CurrentChore> next) {
    final baseline = _weekGroup != _groupId || _current.isEmpty;
    if (!baseline) _noticeArrivals(next);
    _followIds(next);
    final now = DateTime.now();
    setState(() {
      _current = next;
      _plan = cleaningPlanOf(next);
      _hasHousehold = true;
      _isLoading = next.isEmpty && !_read;
      _hasError = false;
      // Fresh data landed (cache write follows a successful refresh), so any
      // earlier stale-data notice no longer applies.
      _refreshFailed = false;
      if (next.isEmpty && !_isLoading) _suggests = true;
      // A home with a plan has begun; the plan stands right under the note.
      if (cleaningPlanOf(next) != null) _suggests = false;
      _noticeWeek(next, now);
    });
    unawaited(_lookForThanks());
    _openLinked();
  }

  /// A chore made here has its id from the server now.
  void _followIds(List<CurrentChore> next) {
    final made = [
      for (final row in _current)
        if (row.chore.id.startsWith('local-')) row.chore.id,
    ];
    if (made.isEmpty) return;
    final repo = ref.read(choreRepositoryProvider).valueOrNull;
    if (repo == null) return;
    for (final id in made) {
      final now = repo.resolveId(id);
      if (now == id) continue;
      _names[now] = id;
      if (_open == id) _open = now;
      _here.remove(id);
      _crossed.remove(id);
    }
  }

  /// Pull to refresh keeps the rows on screen and asks the server again;
  /// only a screen with nothing to keep reloads from scratch.
  Future<void> _onRefresh() async {
    final gid = _groupId;
    if (gid == null || _hasError || !_hasHousehold) return _loadChores();
    unawaited(_loadMembers(gid));
    unawaited(_loadAway(gid));
    await _refreshQuietly();
  }

  /// Quiet sync: pulls fresh data without resetting the stream subscription
  /// or flashing skeletons. The stale notice's retry.
  Future<void> _refreshQuietly() async {
    final gid = _groupId;
    if (gid == null) return;
    try {
      final repo = await ref.read(choreRepositoryProvider.future);
      await repo.refreshCurrentChores(gid);
      if (mounted && _refreshFailed) setState(() => _refreshFailed = false);
    } catch (e) {
      _logger.w('Quiet chores refresh failed', error: e);
      // Offline the banner already explains it; the notice is for a server
      // that answered badly.
      if (mounted) setState(() => _refreshFailed = !isConnectionTrouble(e));
    }
  }

  // ---- The turns -------------------------------------------------------------

  /// Every chore as the tab shows it: one just crossed off as it was, until
  /// the note is written anew.
  List<ChoreTurn> _turns(DateTime now) => [
        for (final row in _current)
          if (_turnOf(_crossed[row.chore.id]?.before ?? _shown(row), now)
              case final turn when !turn.over || turn.times.isNotEmpty)
            turn,
      ];

  CurrentChore _shown(CurrentChore row) => _here[row.chore.id] ?? row;

  ChoreTurn _turnOf(CurrentChore row, DateTime now) =>
      ChoreTurn.of(row, me: _myUserId, now: now, plan: _plan);

  CurrentChore? _row(String id) =>
      _current.firstWhereOrNull((c) => c.chore.id == id);

  ChoreTurn? _turn(String id) {
    final row = _row(id);
    return row == null ? null : _turnOf(_shown(row), DateTime.now());
  }

  /// The chores the note names, as drawn last.
  Set<String> _named = const {};

  /// How long a chore stands crossed off before the note is written anew.
  static const _rest = Duration(milliseconds: 900);

  /// Counts from the last time anything was crossed off, or touched.
  void _rewriteSoon() {
    _rewrite?.cancel();
    if (_crossed.isEmpty || _touched) return;
    final rest = MitlistAnimations.enabled(context)
        ? _rest
        : MitlistAnimations.checkToggle;
    _rewrite = Timer(rest, () {
      if (!mounted) return;
      setState(_writeAnew);
      if (!_weekClosingOwed) return;
      // One thing at a time: the week's line is drawn once the sentences
      // stand, and the toast has been read.
      _rewrite = Timer(
        MomentDirector.stageHold - rest + const Duration(milliseconds: 300),
        () {
          if (mounted && _crossed.isEmpty) setState(_playWeekClosing);
        },
      );
    });
  }

  void _writeAnew() {
    _rewrite?.cancel();
    if (_crossed.containsKey(_open)) _open = null;
    _crossed.clear();
  }

  void _touch(bool down) {
    _touched = down;
    _rewriteSoon();
  }

  /// The note says something else by itself at midnight, and once a housemate
  /// has stopped halfway: then it is written anew.
  void _watchTheClock(Iterable<ChoreTurn> turns, DateTime now) {
    _clock?.cancel();
    _clock =
        Timer(nextNoteChange(turns, _people, now).difference(now), _laterNow);
  }

  /// Time has passed: the note says what holds now, and a new week of the
  /// cleaning plan is read from the device, which knows it.
  void _laterNow() {
    if (!mounted) return;
    setState(() {});
    final swaps = _plan?.swapsAt;
    if (swaps != null && !swaps.isAfter(DateTime.now())) {
      unawaited(_settle(const {}));
    }
  }

  // ---- Doing them ------------------------------------------------------------

  ChoreActions get _actions =>
      ChoreActions(context, ref, groupId: _groupId!, people: _people);

  /// A press on a chore in the note: its subtasks open under the sentence,
  /// or it is done.
  void _press(NoteChore chore) {
    if (_crossed.containsKey(chore.id)) return;
    final current = chore.turn!.current;
    if (current.sharesSubtasks && (current.subtasks?.isNotEmpty ?? false)) {
      MomentDirector.of(context).touch();
      setState(() => _open = _open == chore.id ? null : chore.id);
      return;
    }
    unawaited(_done(chore.id));
  }

  /// Done, by the reader or by a housemate they name: the pen crosses it off
  /// where it stands, and once nothing more is, the note is written anew. A
  /// second press meanwhile is not a second time.
  Future<void> _done(String id, {String? by}) async {
    if (_crossed.containsKey(id) || _here.containsKey(id)) return;
    final row = _row(id);
    final turn = _turn(id);
    if (row == null || turn == null) return;
    _allTicked?.cancel();
    final who = by ?? _myUserId ?? '';
    MomentDirector.of(context).play(
      ChoreDone(id),
      reduceMotion: !MitlistAnimations.enabled(context),
      own: _people.isMe(who),
    );
    _lastDoneBy = who;
    setState(() {
      _crossed[id] = (before: row, by: who, own: _people.isMe(who));
      _here[id] = doneNow(row, by: who, now: DateTime.now());
    });
    _rewriteSoon();
    if (_people.isMe(who)) _learned();
    final ok = await _actions.done(
      turn,
      by: by,
      penned: _named.contains(id),
      onUndo: () => _undo(id, row, turn),
    );
    await _settle({id}, failed: !ok);
  }

  /// The person knows how it goes: the hint has done its job.
  void _learned() {
    _tapHint = false;
    if ((_prefs, _myUserId) case (final prefs?, final me?)) {
      ChoreHints.tapKnown(prefs, me);
    }
  }

  /// Whether the note says how a chore is crossed off: to somebody who has
  /// one and never did, on any of their devices, for a few visits.
  bool _saysHow(ChoreNote note) {
    final prefs = _prefs, me = _myUserId;
    if (prefs == null || me == null || !onScreen) return false;
    final any = note.paragraphs.any((p) =>
        p.part == NotePart.mine &&
        p.chores.any((c) => c.turn != null && !_crossed.containsKey(c.id)));
    if (!any) return false;
    return _tapHint ??= () {
      if (!ChoreHints.showsTap(prefs, me)) return false;
      if (_current.any((c) => c.marks?.any((m) => m.by == me) ?? false)) {
        ChoreHints.tapKnown(prefs, me);
        return false;
      }
      ChoreHints.tapShown(prefs, me);
      return true;
    }();
  }

  /// Taken back: the pen's line runs back the way it came, or, once the note
  /// was written anew, the chore returns to its sentence.
  Future<void> _undo(String id, CurrentChore before, ChoreTurn turn) async {
    if (!mounted) return;
    MomentDirector.of(context).touch();
    setState(() {
      _crossed.remove(id);
      _here[id] = before;
    });
    _rewriteSoon();
    await _actions.undoLast(turn);
    await _settle({id});
  }

  /// The change is written, or it failed: the device's copy says which from
  /// here on.
  Future<void> _settle(Set<String> ids, {bool failed = false}) async {
    final gid = _groupId;
    if (!mounted || gid == null) return;
    final repo = await ref.read(choreRepositoryProvider.future);
    final rows = await repo.getCurrentChoresOnce(gid);
    if (!mounted || _groupId != gid) return;
    _here.removeWhere((id, _) => ids.contains(id));
    if (failed) _crossed.removeWhere((id, _) => ids.contains(id));
    _apply(rows);
  }

  /// A housemate marked a turn done that this screen shows open (plan 072,
  /// Together): their pen crosses it off where it stands, no haptic. A burst
  /// lands without motion.
  void _noticeArrivals(List<CurrentChore> next) {
    if (!onScreen) return;
    final before = {for (final row in _current) row.chore.id: row};
    final arrived = <String, String>{};
    for (final row in next) {
      final id = row.chore.id;
      final open = before[id];
      if (open == null || !open.turnOpen) continue;
      if (_crossed.containsKey(id) || _here.containsKey(id)) continue;
      final done = [row.pendingAssignment, row.lastAssignment].firstWhereOrNull(
          (a) =>
              a != null &&
              a.id == open.pendingAssignment!.id &&
              a.status.toLowerCase() == 'completed');
      if (done == null) continue;
      final by = done.completedBy ?? done.userId;
      if (by.isEmpty || by == _myUserId) continue;
      arrived[id] = by;
    }
    if (arrived.isEmpty) return;
    final director = MomentDirector.of(context);
    for (final MapEntry(key: id, value: by) in arrived.entries) {
      director.play(HousemateChoreDone(id, by));
      _lastDoneBy = by;
    }
    if (!director.arrivalsMove(arrived.length,
        reduceMotion: !MitlistAnimations.enabled(context))) {
      return;
    }
    for (final MapEntry(key: id, value: by) in arrived.entries) {
      _crossed[id] = (before: before[id]!, by: by, own: false);
    }
    _rewriteSoon();
  }

  /// Handed over, by a drag or without one: the name goes into the other
  /// sentence in the frame it is let go.
  Future<void> _give(NoteChore chore, String to) async {
    final row = _row(chore.id);
    final turn = chore.turn;
    if (row == null || turn == null || _here.containsKey(chore.id)) return;
    if (turn.area case final area?) {
      return _swap(area,
          area.holders.contains(_myUserId) ? _myUserId! : chore.holder!, to);
    }
    setState(() {
      _here[chore.id] = _shown(row).handedTo(to, me: _myUserId);
      if (_open == chore.id) _open = null;
    });
    if ((_prefs, _myUserId) case (final prefs?, final me?)) {
      ChoreHints.dragKnown(prefs, me);
    }
    await _actions.give(turn, to);
    await _settle({chore.id});
  }

  /// [a] and [b] change places for the week: what each has of the cleaning
  /// plan is with the other in the frame it is let go.
  Future<void> _swap(AreaWeek area, String a, String b) async {
    final plan = area.plan;
    if (plan == null || _crossed.containsKey(area.id)) return;
    final moved = <String>{};
    setState(() {
      for (final row in _current) {
        final shown = _shown(row);
        final week = _turnOf(shown, DateTime.now()).area;
        if (week == null || !week.open) continue;
        final now = cleaningSwapped([week.holders], [(a, b)]).single;
        if (listEquals(now, week.holders)) continue;
        _here[week.id] = shown.heldBy(now, me: _myUserId);
        moved.add(week.id);
      }
      if (moved.contains(_open)) _open = null;
    });
    if ((_prefs, _myUserId) case (final prefs?, final me?)) {
      ChoreHints.dragKnown(prefs, me);
    }
    await _actions.swap(plan, plan.weekOn, a, b);
    await _settle(moved);
  }

  Future<void> _openTurn(String id) async {
    // The press, in the frame of the tap, before anything is read.
    MomentDirector.of(context).touch();
    final gid = _groupId;
    final turn = _turn(id);
    if (gid == null || turn == null || _crossed.containsKey(id)) return;
    if (turn.area != null) return _openArea(turn);
    await openChoreTurn(
      context,
      ref,
      groupId: gid,
      turn: turn,
      people: _people,
      onDone: ({by}) => _done(id, by: by),
      canDrag: _named.contains(id),
    );
  }

  /// A week of an area of the plan: the open one, or the one from [on].
  Future<void> _openArea(ChoreTurn area, {DateTime? on}) => openAreaWeek(
        context,
        ref,
        groupId: _groupId!,
        area: area.chore,
        people: _people,
        on: on,
        onDone: () => _done(area.id),
        onTick: (part, ticked, {required all}) =>
            _tick(area, part, ticked, all: all),
        onSwap: (plan, week, a, b) async {
          final now = _turn(area.id)?.area;
          if (now != null && week == _plan?.weekOn) return _swap(now, a, b);
          await _actions.swap(plan, week, a, b);
        },
        onChange: _writePlan,
        afterChange: () => _settle(const {}),
      );

  /// The household's cleaning plan, written or changed.
  Future<void> _writePlan() async {
    MomentDirector.of(context).touch();
    final gid = _groupId;
    if (gid == null) return;
    final repo = await ref.read(choreRepositoryProvider.future);
    final chores = await repo.getCurrentChoresOnce(gid);
    if (!mounted || _groupId != gid) return;
    final answer = await CleaningPlanSheet.show(
      context,
      groupId: gid,
      living: _order,
      people: _people,
      chores: chores,
      zones: _activeZones() ?? const [],
      away: _away ?? const [],
    );
    if (!mounted || _groupId != gid) return;
    final plan = cleaningPlanOf(chores);
    if (answer is CleaningDraft) {
      if (!answer.changed) return;
      setState(() {
        _under = null;
        _zoneFilter = null;
      });
      await _actions.savePlan(answer);
    } else if (answer == CleaningPlanSheet.stop && plan != null) {
      await _actions.stopPlan(plan);
    } else {
      return;
    }
    await _settle(const {});
  }

  /// A plan can be made: the server has them, the household has none, and
  /// there is somebody to swap with.
  bool get _plansOffered =>
      _plan == null &&
      _order.length > 1 &&
      (ref.watch(cleaningPlanOfferedProvider).valueOrNull ?? false);

  Future<void> _tick(ChoreTurn turn, ChoreSubtask part, bool ticked,
      {required bool all}) async {
    final id = turn.id;
    if (_crossed.containsKey(id)) return;
    MomentDirector.of(context).touch();
    _allTicked?.cancel();
    if (all) {
      // The last one drawn, then the chore.
      _allTicked = Timer(MitlistAnimations.lastPart, () {
        if (mounted) unawaited(_done(id));
      });
    }
    await _actions.tick(turn, part, ticked);
  }

  /// Thanks for what somebody did, or taken back.
  Future<void> _thank(List<DoneTurn> done, bool thanks) async {
    final me = _myUserId;
    if (me == null) return;
    // Given, the acorn is felt as it lands.
    if (!thanks) MomentDirector.of(context).touch();
    try {
      final repo = await ref.read(choreRepositoryProvider.future);
      for (final (:turn, :time) in done) {
        final turnId = time.turnId;
        if (turnId == null || time.thanks.contains(me) == thanks) continue;
        await repo.thankOfflineFirst(turn.chore, turnId,
            thanks: thanks, me: me);
      }
    } catch (e, st) {
      reportSilentFailure(e, st);
      if (mounted) AppToast.error(context, friendlyErrorMessage(e, _l10n));
    }
  }

  /// Thanks for something the reader did are told once: in the note, for the
  /// visit they are first seen on.
  Future<void> _lookForThanks() async {
    final me = _myUserId;
    final gid = _groupId;
    if (me == null || gid == null || !onScreen || _people.living.isEmpty) {
      return;
    }
    final turns = [
      for (final row in _current) _turnOf(row, DateTime.now()),
    ];
    if (unseenThanks(turns, _people, told: (_) => false).isEmpty) return;
    final prefs = loadedPrefs ?? await SharedPreferences.getInstance();
    if (!mounted || _groupId != gid || !onScreen) return;
    final fresh = unseenThanks(turns, _people,
        told: (key) =>
            key == _thanks?.key ||
            ThreadLedger.toldOf(prefs, me, [key]).isNotEmpty);
    if (fresh.isEmpty) return;
    setState(() => _thanks = fresh.first);
    _thanksSeen(const Duration(seconds: 8));
    await ThreadLedger.markTold(prefs, me, [for (final one in fresh) one.key]);
  }

  /// Read, the line goes; it waits while a finger is on the note, so that
  /// nothing moves away from under it.
  void _thanksSeen(Duration after) {
    _thanksGo?.cancel();
    _thanksGo = Timer(after, () {
      if (!mounted) return;
      if (_touched || _crossed.isNotEmpty) {
        return _thanksSeen(const Duration(seconds: 2));
      }
      setState(() => _thanks = null);
    });
  }

  Future<void> _addChore({String? initialTitle}) async {
    MomentDirector.of(context).touch();
    final created = await ChoreCreationSheet.show(
      context,
      initialTitle: initialTitle,
      people: _people.living.isEmpty ? null : _people,
      away: _away,
    );
    if (created != true || !mounted) return;
    // The new one is on screen, wherever it is filed.
    setState(() {
      _zoneFilter = null;
      _under = _Under.coming;
    });
    await _paintCreated();
  }

  /// What was made here, at once, and as the server has it once it has.
  Future<void> _paintCreated() async {
    final groupId = _groupId;
    if (groupId == null) return;
    final repo = await ref.read(choreRepositoryProvider.future);
    final current = await repo.getCurrentChoresOnce(groupId);
    if (!mounted || _groupId != groupId) return;
    _apply(current);

    // The local row carries no turn yet: the server says whose it is.
    // Refreshing feeds the watch stream, which repaints the row complete.
    // Best-effort: offline it simply stays queued.
    unawaited(repo.refreshCurrentChores(groupId).then((_) {
      if (mounted && _refreshFailed) setState(() => _refreshFailed = false);
    }).catchError((Object e) {
      _logger.w('Post-create chores refresh failed', error: e);
    }));
  }

  // ---- One question at a time ------------------------------------------------

  static String _quietKey(String groupId) =>
      'chores_start_again_quiet:$groupId';

  Future<void> _readQuiet(String gid) async {
    final prefs = await SharedPreferences.getInstance();
    final until = DateTime.tryParse(prefs.getString(_quietKey(gid)) ?? '');
    if (mounted && _groupId == gid && until != null) {
      setState(() => _startAgainQuiet = until);
    }
  }

  /// A fresh start when a lot has waited, else the one change to the plan
  /// the household seems to live by already. Nothing after an answer.
  ///
  /// Once it stands it stays until it is answered or there is nothing left to
  /// ask: were it to go because one of the chores was just done, everything
  /// under it would jump away from the finger on its way to the next one.
  Widget? _ask(List<ChoreTurn> turns, AppLocalizations l10n) {
    if (_asked) return _askShown = null;
    final shown = _askShown;
    if (shown != null && _crossed.isNotEmpty) return shown;
    return _askShown = _askNow(turns, l10n);
  }

  Widget? _askNow(List<ChoreTurn> turns, AppLocalizations l10n) {
    final waiting = waitedAWhile(turns);
    final now = DateTime.now();
    final asking = _askShown?.key == const ValueKey('chores-start-again');
    if (waiting.length >= (asking ? 1 : kChoresPiledUp) &&
        !(_startAgainQuiet?.isAfter(now) ?? false)) {
      return ChoreNoteLine(
        key: const ValueKey('chores-start-again'),
        text: l10n.chorePiled,
        yes: l10n.choreStartAgain,
        no: l10n.choreOfferNo,
        onYes: () {
          setState(() => _asked = true);
          // One done a moment ago has started again already.
          unawaited(_actions.startAgain([
            for (final t in waiting)
              if (!_crossed.containsKey(t.id)) t,
          ]));
        },
        onNo: () {
          final gid = _groupId!;
          final until = addDays(now, 14);
          setState(() {
            _asked = true;
            _startAgainQuiet = until;
          });
          unawaited(SharedPreferences.getInstance().then(
              (p) => p.setString(_quietKey(gid), until.toIso8601String())));
        },
      );
    }
    for (final turn in turns) {
      final offer = turn.current.offer;
      if (offer == null || _crossed.containsKey(turn.id)) continue;
      final words = choreOfferWords(l10n, turn.chore, offer);
      if (words == null) continue;
      void answer(bool yes) {
        setState(() => _asked = true);
        unawaited(_actions.answer(turn.chore, offer, yes: yes));
      }

      return ChoreNoteLine(
        key: ValueKey('chores-offer-${turn.id}'),
        text: words.text,
        yes: words.yes,
        no: l10n.choreOfferNo,
        onYes: () => answer(true),
        onNo: () => answer(false),
      );
    }
    return null;
  }

  // ---- The week --------------------------------------------------------------

  /// The week's Closed line (plan 072): every turn due before the week ends
  /// is done, seen happening in this visit. Never on the first read.
  void _noticeWeek(List<CurrentChore> rows, DateTime now) {
    final gid = _groupId;
    if (gid == null || !mounted) return;
    final weekStart = _weekStart(now);
    final open = _openThisWeek(rows, now, addDays(weekStart, 7));
    final last = _weekGroup == gid ? _weekOpen : null;
    _weekGroup = gid;
    _weekOpen = open;
    if (open.isNotEmpty) {
      _weekClosing = null;
      _weekClosingOwed = false;
      return;
    }
    if (last == null || last.isEmpty || _weekClosing != null) return;
    // Put off, skipped or deleted leaves the week empty too, but not done.
    final byId = {for (final entry in rows) entry.chore.id: entry};
    if (!last.entries.every((e) => _turnDone(byId[e.key], e.value))) return;
    _weekClosingOwed = true;
    if (_crossed.isEmpty && !(_rewrite?.isActive ?? false)) _playWeekClosing();
  }

  void _playWeekClosing() {
    final gid = _groupId;
    if (!_weekClosingOwed || gid == null || !mounted) return;
    _weekClosingOwed = false;
    final weekStart = _weekStart(DateTime.now());
    final play = MomentDirector.of(context).play(
      ChoresWeekDone(gid, DateFormat('yyyy-MM-dd').format(weekStart)),
      reduceMotion: !MitlistAnimations.enabled(context),
      own: _lastDoneBy == _myUserId,
    );
    // Words are the moment here: without them the queue says enough.
    if (!play.words) return;
    _weekClosing = (
      maker: _lastDoneBy,
      words: _l10n.momentChoresWeekDone,
      play: play.motion,
    );
  }

  DateTime _weekStart(DateTime now) {
    final first = MaterialLocalizations.of(context).firstDayOfWeekIndex;
    final today = DateTime(now.year, now.month, now.day);
    // DateTime.weekday: Monday 1 … Sunday 7; firstDayOfWeekIndex: Sunday 0.
    final back = (today.weekday % 7 - first) % 7;
    return addDays(today, -back);
  }

  /// Turns due before [weekEnd] that are still to do, the household's, not
  /// only the reader's. A turn done here and not sent yet counts as the
  /// turn the server will make. Each chore's id with its open turn's.
  Map<String, String?> _openThisWeek(
      List<CurrentChore> rows, DateTime now, DateTime weekEnd) {
    final open = <String, String?>{};
    for (final entry in rows) {
      if (!entry.chore.isActive) continue;
      final pending = entry.pendingAssignment;
      final status = pending?.status.toLowerCase();
      DateTime? due;
      if (entry.isArea) {
        // Theirs to do this week, on whatever day the household swaps; one of
        // four weeks counts in its last.
        if (!entry.turnOpen) continue;
        due = _plan?.everyWeeks == 1 ? now : pending!.dueDate;
      } else if (status == 'completed') {
        final recurs = entry.chore.frequency != 'none' &&
            entry.chore.frequency != 'adaptive';
        due = recurs
            ? nextChoreDue((pending!.completedAt ?? now).toLocal(), entry.chore,
                turnDue: pending.dueDate)
            : null;
      } else {
        due = pending?.dueDate ?? nextChoreDue(now, entry.chore);
      }
      if (due == null) continue;
      final day = DateTime(due.year, due.month, due.day);
      if (day.isBefore(weekEnd)) open[entry.chore.id] = pending?.id;
    }
    return open;
  }

  /// Whether the turn [turnId] of [entry]'s chore, open when last read, was
  /// done.
  static bool _turnDone(CurrentChore? entry, String? turnId) {
    bool completed(ChoreAssignment? a) =>
        a != null && a.status.toLowerCase() == 'completed';
    if (entry == null) return false;
    return completed(entry.pendingAssignment) ||
        (completed(entry.lastAssignment) && entry.lastAssignment!.id == turnId);
  }

  // ---- The first chores ------------------------------------------------------

  /// The common chores by room. The page confirms what it added; the queue
  /// redraws from the local writes.
  Future<void> _openStarter() async {
    final gid = _groupId;
    if (gid == null) return;
    final plans = _plansOffered;
    final answer = await ChoreStarterScreen.open(
      context,
      groupId: gid,
      existingChoreNames: [for (final c in _current) c.chore.name],
      order: _order,
      away: _away ?? const [],
      offersPlan: plans,
    );
    if (answer == ChoreStarterScreen.plan && mounted) await _writePlan();
  }

  /// Who lives here, in the order a rotation goes.
  List<String> get _order => [
        for (final m in _members)
          if (m.isActive) m.userId,
      ];

  /// What nearly every home does, to press in one without chores.
  static const _common = [
    'bins',
    'dishes',
    'bathroom',
    'kitchen',
    'vacuum',
    'laundry',
    'plants',
  ];

  List<ChoreKind> _suggestions() {
    if (!_suggests) return const [];
    final there =
        ChoreStarter.alreadyThere([for (final c in _current) c.chore.name]);
    return [
      for (final id in _common)
        if (!there.contains(id))
          if (ChoreCatalog.kinds.firstWhereOrNull((k) => k.id == id)
              case final kind?)
            kind,
    ];
  }

  /// Writes a common chore into the note: with whoever has the least so far,
  /// on their first day without one, so that a home set up in a minute does
  /// not have everything to do today.
  Future<void> _write(ChoreKind kind) async {
    final gid = _groupId;
    if (gid == null) return;
    MomentDirector.of(context).touch();
    final now = DateTime.now();
    final code = Localizations.localeOf(context).languageCode;
    final lang = ChoreCatalog.languages.contains(code) ? code : 'en';
    final who = whoStarts(
      _current,
      order: _order,
      due: now,
      away: _away ?? const [],
    );
    final taken = {
      for (final row in _current)
        if (_turnOf(_shown(row), now) case final turn
            when turn.holder == who && turn.due != null)
          math.max(0, turn.ahead!),
    };
    var ahead = 0;
    while (taken.contains(ahead) && ahead < 6) {
      ahead++;
    }
    final day = addDays(now, ahead);
    final zone = ChoreCatalog.zoneFor(kind.room, _activeZones() ?? const []);
    final request = CreateChoreRequest(
      groupId: gid,
      name: kind.nameIn(lang),
      frequency: kind.cadence.frequency,
      periodInterval: kind.cadence.interval,
      periodConfig: [
        if (kind.cadence.frequency == 'weekly') choreWeekdays[day.weekday - 1],
      ],
      category: zone,
      effort: kind.effort,
    );
    try {
      final repo = await ref.read(choreRepositoryProvider.future);
      final made = await repo.createOfflineFirst(
        request,
        startsWith: who,
        // Its plan alone would begin on its day after today.
        startsOn: DateTime(day.year, day.month, day.day, 23, 59),
      );
      await _paintCreated();
      if (!mounted) return;
      AppToast.undo(
        context,
        message: _l10n.choreCreationChoreAdded,
        onUndo: () => unawaited(repo.deleteOfflineFirst(made.chore.id,
            groupId: gid, name: made.chore.name)),
      );
    } catch (e) {
      if (mounted) AppToast.error(context, friendlyErrorMessage(e, _l10n));
    }
  }

  // ---- Threads and ripples (plan 072) ----------------------------------------

  /// The ripple told on this visit, so the away line does not say it twice.
  Ripple? _rippleShown;

  /// The chores whose supply lines on the lists are all ticked (thread 5).
  /// Redraws only when that set changes.
  Set<String> _watchSuppliesIn(String groupId) {
    final withSupplies = [
      for (final c in _current)
        if (c.chore.supplies.isNotEmpty) c.chore.id,
    ];
    if (withSupplies.isEmpty) return const {};
    final resolve = ref.read(choreRepositoryProvider).valueOrNull?.resolveId;
    final key = ref.watch(threadTalliesProvider(groupId).select((value) {
      final tallies = value.valueOrNull;
      if (tallies == null) return '';
      return [
        for (final id in withSupplies)
          if (tallies.chore(id, resolveId: resolve).allTicked) id,
      ].join('\n');
    }));
    return key.isEmpty ? const {} : key.split('\n').toSet();
  }

  /// A household change in the rota's own words (law 9), or null while it
  /// cannot be said yet; [RippleWords.drop] once it no longer holds.
  RippleWords? _rippleWords(Ripple ripple, AppLocalizations l10n) {
    // A merge is told by its re-ink (ReInkHost), never in words here.
    if (ripple.kind == RippleKind.merge) return null;
    final name = _firstName(ripple.personName) ??
        _firstName(_people.names[ripple.personId ?? '']);
    if (name == null || _current.isEmpty) return RippleWords.drop;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final today = DateUtils.dateOnly(DateTime.now());
    switch (ripple.kind) {
      case RippleKind.join:
        final person = ripple.personId;
        if (person == null ||
            !_members.any((m) => m.userId == person && m.isActive)) {
          return RippleWords.drop;
        }
        // Said once they have a turn: before that the rota has not changed.
        DateTime? first;
        for (final turn in _turns(DateTime.now())) {
          final due = turn.due;
          if (due == null || turn.holder != person) continue;
          if (first == null || due.isBefore(first)) first = due;
        }
        if (first == null) return null;
        final days = daysBetween(today, first);
        return RippleWords(days >= 1 && days <= 6
            ? l10n.momentRippleRotaFrom(
                name, DateFormat.EEEE(locale).format(first))
            : l10n.momentRippleRotaNow(name));
      case RippleKind.leave:
        return RippleWords(l10n.momentRippleTurnsPassed(name));
      case RippleKind.away:
        final until = ripple.until;
        if (until == null || DateUtils.dateOnly(until).isBefore(today)) {
          return RippleWords.drop;
        }
        final away = _away;
        if (away == null) return null;
        // Taken back, cut short or changed since: these dates are not true
        // any more (a change of dates is a ripple of its own).
        final from = ripple.from;
        if (!away.any((a) =>
            a.userId == ripple.personId &&
            DateUtils.isSameDay(a.endsOn, until) &&
            (from == null || DateUtils.isSameDay(a.startsOn, from)))) {
          return RippleWords.drop;
        }
        final day = DateFormat.MMMd(locale).format;
        return RippleWords(from != null && from.isAfter(today)
            ? l10n.momentRippleAwayLater(name, day(from), day(until))
            : l10n.momentRippleAway(name, day(until)));
      case RippleKind.merge ||
            RippleKind.rename ||
            RippleKind.currency ||
            RippleKind.timeZone:
        return null;
    }
  }

  /// The reader's own time away that is not over yet.
  MemberAway? get _myAway {
    final me = _myUserId;
    if (me == null) return null;
    final today = DateUtils.dateOnly(DateTime.now());
    return _away
        ?.where((a) => a.userId == me && !a.endsOn.isBefore(today))
        .firstOrNull;
  }

  /// Who is away today, in one quiet line: your own time away (with a way
  /// to end it), else the housemates away now whom the [note] does not name
  /// as away itself. Nothing when nobody is.
  ({String text, bool mine})? _awayLine(AppLocalizations l10n, ChoreNote note) {
    final away = _away;
    if (away == null || _people.names.length < 2) return null;
    final locale = Localizations.localeOf(context).toLanguageTag();
    String day(DateTime d) => DateFormat.MMMd(locale).format(d);
    final today = DateUtils.dateOnly(DateTime.now());
    if (_myAway case final mine?) {
      return (
        mine: true,
        text: mine.covers(today)
            ? l10n.choreAwayYouUntil(day(mine.endsOn))
            : l10n.choreAwayYouFrom(day(mine.startsOn), day(mine.endsOn)),
      );
    }
    final told = {
      for (final p in note.paragraphs)
        for (final s in p.sentences)
          if (s.says == NoteSays.away) s.who,
    };
    final now = [
      for (final a in away)
        if (a.covers(today) && !told.contains(a.userId))
          if (_firstName(_people.names[a.userId]) case final name?)
            (name: name, until: a.endsOn),
    ];
    if (now.isEmpty) return null;
    if (now.length == 1) {
      return (
        mine: false,
        text: l10n.choreAwayOne(now.single.name, day(now.single.until)),
      );
    }
    // Three by name, then how many more, unless that is only one.
    final named = now.length <= 4 ? now : now.take(3);
    return (
      mine: false,
      text: l10n.choreAwayMany([
        for (final p in named) p.name,
        if (named.length < now.length)
          l10n.choreMorePeople(now.length - named.length),
      ].join(', ')),
    );
  }

  /// Thread 6, back: time away of the reader's that passed turns on is
  /// over. The away line says "Your turns are yours again." once, on the
  /// first visit after; nothing while they are away again.
  Future<void> _lookForAwayBack() async {
    final gid = _groupId;
    final ended = _awayEnded.firstOrNull;
    if (gid == null || ended == null) return;
    if (_awayBackLine != null || _myAway != null) return;
    // The server sends ended time away only for the reader.
    final me = _myUserId ?? await ref.read(currentUserIdProvider.future);
    if (me == null || !mounted) return;
    final key = _awayBackKey(gid, ended);
    final prefs = await SharedPreferences.getInstance();
    if (ThreadLedger.toldOf(prefs, me, [key]).isNotEmpty) return;
    if (!mounted || _groupId != gid) return;
    await ThreadLedger.markTold(prefs, me, [key]);
    if (!mounted || _groupId != gid) return;
    final play = MomentDirector.of(context)
        .play(AwayBack(key), reduceMotion: !MitlistAnimations.enabled(context));
    if (!play.words) return;
    setState(
        () => _awayBackLine = AppLocalizations.of(context)!.momentAwayBack);
  }

  static String _awayBackKey(String groupId, MemberAway away) =>
      'away_back:$groupId:${DateFormat('yyyy-MM-dd').format(away.startsOn)}';

  /// "I'm away…": the dates, then the server passes the turns due then to
  /// housemates. Needs the server (it moves turns), so offline it says so.
  Future<void> _setAway() async {
    final gid = _groupId;
    if (gid == null) return;
    final l10n = AppLocalizations.of(context)!;
    final today = DateUtils.dateOnly(DateTime.now());
    final mine = _myAway;
    final range = await showDateRangePicker(
      context: context,
      firstDate: today,
      lastDate: addDays(today, 365),
      initialDateRange: mine == null
          ? null
          : DateTimeRange(
              start: mine.startsOn.isBefore(today) ? today : mine.startsOn,
              end: mine.endsOn,
            ),
      helpText: l10n.choreAwayPickerTitle,
    );
    if (range == null || !mounted) return;
    try {
      final service = await ref.read(choreServiceProviderAsync.future);
      // The server keeps the days already away and replaces the rest.
      await service.setAway(gid, range.start, range.end);
      if (!mounted) return;
      AppToast.success(context, l10n.choreAwaySaved);
      unawaited(_afterAwayChange(gid));
    } catch (e) {
      if (!mounted) return;
      if (isConnectionTrouble(e)) {
        AppToast.info(context, l10n.choreAwayOffline);
      } else {
        AppToast.error(context, friendlyErrorMessage(e, l10n));
      }
    }
  }

  Future<void> _endAway() async {
    final gid = _groupId;
    if (gid == null) return;
    final l10n = AppLocalizations.of(context)!;
    try {
      final service = await ref.read(choreServiceProviderAsync.future);
      final ended = _myAway;
      await service.clearAway(gid);
      if (!mounted) return;
      // Back early (or not going after all): what was passed on stays with
      // whoever has it, so "Your turns are yours again." is not said now or
      // on a later visit. The line going and "I'm away" returning say it.
      final me = _myUserId ?? ended?.userId;
      if (ended != null && me != null) {
        unawaited(SharedPreferences.getInstance().then((prefs) =>
            ThreadLedger.markTold(prefs, me, [_awayBackKey(gid, ended)])));
      }
      setState(() {
        _away = [
          for (final a in _away ?? const <MemberAway>[])
            if (a.userId != me) a,
        ];
      });
      unawaited(_afterAwayChange(gid));
    } catch (e) {
      if (!mounted) return;
      if (isConnectionTrouble(e)) {
        AppToast.info(context, l10n.choreAwayOffline);
      } else {
        AppToast.error(context, friendlyErrorMessage(e, l10n));
      }
    }
  }

  /// Turns may have moved on the server: read them and the time away again.
  Future<void> _afterAwayChange(String gid) async {
    await Future.wait([
      _refreshQuietly(),
      _loadAway(gid),
    ]);
  }

  /// The active household's zones, or null while the household cache has
  /// not resolved yet (distinct from a household that simply has none).
  List<String>? _activeZones() {
    final groups = ref.watch(cachedGroupsProvider).valueOrNull;
    if (groups == null) return null;
    final groupId = _groupId;
    if (groupId == null) return const [];
    return groups.firstWhereOrNull((g) => g.id == groupId)?.choreZones ??
        const [];
  }

  // ---- Drawing ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final l10n = _l10n;

    ref.listen(shellVisitedTabsProvider, (previous, next) {
      _activateTabIfNeeded();
    });
    // A household switch reloads this tab now only while it is the one on
    // screen; a hidden tab reloads when it is shown again ([cameOnScreen]).
    ref.listen<String?>(currentGroupIdProvider, (previous, next) {
      if (previous == next) return;
      if (onScreen) {
        _loadChores();
      } else {
        _householdChangedWhileHidden = true;
      }
    });

    final ready =
        _hasHousehold && !_isLoading && !_hasError && _groupId != null;
    return Scaffold(
      appBar: MitlistAppBar.titleText(
        l10n.choreAppBarTitle,
        showHousehold: true,
        actions: [if (ready) _menu(l10n)],
      ),
      floatingActionButton: _hasHousehold && !_isLoading && _groupId != null
          ? AddButton(label: l10n.choreAddChore, onPressed: _addChore)
          : null,
      body: ReInkHost(
        groupId: _groupId,
        feature: RippleFeature.chores,
        ready: !_isLoading,
        child: AppRefresh(
          onRefresh: _onRefresh,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              if (_isLoading)
                const SliverToBoxAdapter(child: ChoreNoteSkeleton())
              else if (_hasError)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: LoadErrorState(
                    title: l10n.loadErrorChores,
                    onRetry: () => _loadChores(),
                  ),
                )
              else if (!ready)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(MitlistSpacing.md),
                      child: AppEmptyState(
                        title: l10n.choreNoHouseholdTitle,
                        description: l10n.choreNoHouseholdDesc,
                        action: AppButton(
                          text: l10n.choreGoToHouseholds,
                          onPressed: () => context.goNamed('groupsList'),
                        ),
                      ),
                    ),
                  ),
                )
              else
                ..._page(l10n),
              const SliverToBoxAdapter(
                child: SizedBox(height: MitlistSpacing.fabClearance),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _menu(AppLocalizations l10n) => PopupMenuButton<_ChoreMenuAction>(
        icon: const AppIcon(name: 'ellipsisVertical'),
        tooltip: l10n.commonOptions,
        onSelected: (action) {
          switch (action) {
            case _ChoreMenuAction.starter:
              _openStarter();
            case _ChoreMenuAction.plan:
              _writePlan();
            case _ChoreMenuAction.away:
              _setAway();
            case _ChoreMenuAction.manageZones:
              ChoreZonesSheet.show(context, groupId: _groupId!);
          }
        },
        itemBuilder: (context) => [
          PopupMenuItem(
            value: _ChoreMenuAction.starter,
            child: Text(l10n.choreStarterOpen),
          ),
          if (_plan != null || _plansOffered)
            PopupMenuItem(
              value: _ChoreMenuAction.plan,
              child: Text(_plan == null ? l10n.planMake : l10n.planChange),
            ),
          // Only on a server with away mode, and with someone to pass turns
          // to.
          if (_away != null && _people.names.length > 1)
            PopupMenuItem(
              value: _ChoreMenuAction.away,
              child: Text(l10n.choreAwayMenu),
            ),
          PopupMenuItem(
            value: _ChoreMenuAction.manageZones,
            child: Text(l10n.choreManageZones),
          ),
        ],
      );

  /// The note, and under it what comes up or what was done.
  List<Widget> _page(AppLocalizations l10n) {
    final now = DateTime.now();
    final turns = _turns(now);
    _watchTheClock(turns, now);
    final note = writeChoreNote(
      turns: turns,
      people: _people,
      now: now,
      about: _about,
      thanks: _thanks,
      gone: {
        for (final a in _away ?? const <MemberAway>[])
          if (a.covers(now)) a.userId,
      },
    );
    _named = {
      for (final p in note.paragraphs)
        for (final c in p.chores)
          if (c.turn != null) c.id,
    };
    final any = turns.isNotEmpty;
    final under = switch (_under) {
      _Under.plan || null => _plan == null ? _Under.coming : _Under.plan,
      final picked => picked,
    };
    final zones = [
      for (final zone in _activeZones() ?? const <String>[])
        if (turns.any((t) => t.chore.category == zone)) zone,
    ];
    final filters = zones.length > 1 &&
        (_people.living.length > 3 || turns.length >= _enoughToFilter);
    // A zone that was taken away, or that no chip can clear any more, does
    // not narrow the tab.
    final zone = filters && zones.contains(_zoneFilter) ? _zoneFilter : null;
    final about = note.crowd ? _about : null;
    final shown = [
      for (final t in turns)
        if (zone == null || t.chore.category == zone) t,
    ];
    return [
      SteadySliver(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            MitlistSpacing.md,
            MitlistSpacing.md,
            MitlistSpacing.md,
            MitlistSpacing.md,
          ),
          child: _note(l10n, note, turns),
        ),
      ),
      if (any) ...[
        const SliverToBoxAdapter(child: Divider(height: 1)),
        SliverToBoxAdapter(
          child: _Chips(
            under: under,
            plan: _plan != null,
            onUnder: (picked) => setState(() => _under = picked),
            zone: zone,
            // The plan is whole.
            onZone: filters && under != _Under.plan
                ? () => _pickZone(zones, zone)
                : null,
          ),
        ),
        MovingRows(
          view: (_groupId, under, zone, about),
          rows: switch (under) {
            _Under.lately => _latelyRows(l10n, shown, about, now),
            _Under.plan => [_planTable(l10n, _plan!, turns)],
            _Under.coming => _comingRows(l10n, shown, about),
          },
        ),
      ],
    ];
  }

  Widget _note(AppLocalizations l10n, ChoreNote note, List<ChoreTurn> turns) {
    final open = turns.firstWhereOrNull((t) => t.id == _open);
    return ChoreNoteView(
      note: note,
      people: _people,
      keyOf: (id) => _names[id] ?? id,
      onPress: _press,
      onOpen: (chore) => _openTurn(chore.id),
      onGive: _people.together ? _give : null,
      onThanks: _thanksTaken
          ? (chores) => _thank([
                for (final chore in chores)
                  if (turns.firstWhereOrNull((t) => t.id == chore.id)
                      case final turn?)
                    (turn: turn, time: chore.done!),
              ], true)
          : null,
      crossed: {for (final id in _crossed.keys) id: _penOf(id)!},
      partsOf: open?.id,
      parts: open == null ? null : _parts(l10n, open),
      about: _about,
      onAbout: (who) => setState(() => _about = who),
      onTouch: _touch,
      under: [
        ..._quietLines(l10n, note),
        if (_people.living.isNotEmpty)
          if (_ask(turns, l10n) case final ask?) ask,
        if (_suggests) _starting(l10n),
        if (_saysHow(note))
          Padding(
            padding: const EdgeInsets.only(top: MitlistSpacing.space3),
            child: Text(
              l10n.choreNoteTapHint,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }

  /// The server keeps thanks.
  bool get _thanksTaken => _current.any((c) => c.sharesSubtasks);

  /// Whose pen crossed [id] off, for as long as it stands crossed.
  LineInk? _penOf(String id) {
    final crossed = _crossed[id];
    if (crossed == null) return null;
    return LineInk.of(
      makerId: crossed.by.isEmpty ? _myUserId : crossed.by,
      meId: _myUserId,
      roster: _people.names.keys,
      theme: Theme.of(context),
      own: crossed.own,
      // A housemate's hand takes its time: the reader is not waiting for it.
      speed: crossed.own ? 1 : 0.6,
      former: _people.former,
    );
  }

  /// What opens under the sentence: the subtasks, and the two ways on.
  Widget _parts(AppLocalizations l10n, ChoreTurn turn) {
    final row = _row(turn.id) ?? turn.current;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ChoreParts(
          parts: row.subtasks ?? const [],
          people: _people,
          onTick: (part, ticked, {required all}) =>
              _tick(turn, part, ticked, all: all),
          noteOf: (part) => turn.area?.leftOver(part) ?? false
              ? areaLeftWords(l10n, turn.area!)
              : null,
        ),
        const SizedBox(height: MitlistSpacing.sm),
        Wrap(
          spacing: MitlistSpacing.sm,
          runSpacing: MitlistSpacing.xs,
          children: [
            AppButton(
              text: l10n.choreDetailMarkDone,
              variant: AppButtonVariant.outline,
              onPressed:
                  _crossed.containsKey(turn.id) ? null : () => _done(turn.id),
            ),
            AppButton(
              text: l10n.choreNoteOpen,
              variant: AppButtonVariant.ghost,
              color: AppButtonColor.neutral,
              onPressed: () => _openTurn(turn.id),
            ),
          ],
        ),
        const SizedBox(height: MitlistSpacing.sm),
      ],
    );
  }

  /// In a home without chores: what most have, to press into the note, and
  /// the longer list.
  Widget _starting(AppLocalizations l10n) {
    final code = Localizations.localeOf(context).languageCode;
    final lang = ChoreCatalog.languages.contains(code) ? code : 'en';
    return Padding(
      padding: const EdgeInsets.only(top: MitlistSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: MitlistSpacing.sm,
            runSpacing: MitlistSpacing.sm,
            children: [
              for (final kind in _suggestions())
                AppChip(
                  key: ValueKey('chores-start-${kind.id}'),
                  label: kind.nameIn(lang),
                  leading: const AppIcon(name: 'plus', size: 16),
                  onSelected: (_) => _write(kind),
                ),
            ],
          ),
          const SizedBox(height: MitlistSpacing.md),
          Wrap(
            spacing: MitlistSpacing.sm,
            runSpacing: MitlistSpacing.sm,
            children: [
              AppButton(
                text: l10n.choreStarterOpen,
                variant: AppButtonVariant.outline,
                onPressed: _openStarter,
              ),
              if (_plansOffered)
                AppButton(
                  text: l10n.planMake,
                  variant: AppButtonVariant.outline,
                  onPressed: _writePlan,
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// What the household should know beside the chores: one line each, only
  /// while there is something to say.
  List<Widget> _quietLines(AppLocalizations l10n, ChoreNote note) => [
        if (_refreshFailed)
          ChoreNoteLine(
            text: l10n.choreRefreshFailed,
            yes: l10n.commonRetry,
            onYes: _refreshQuietly,
          ),
        // Every turn of the week done (plan 072, Closed): one ink line in the
        // hand that finished it, one line.
        if (_weekClosing case final closing?)
          Padding(
            padding: const EdgeInsets.only(top: MitlistSpacing.xs),
            child: Builder(builder: (context) {
              final LineInk ink = LineInk.of(
                makerId: closing.maker,
                meId: _myUserId,
                roster: _people.names.keys,
                theme: Theme.of(context),
                former: _people.former,
              );
              return ClosingLine(
                key: const ValueKey('chores-week-closing'),
                hand: ink.hand,
                ink: ink.ink,
                text: closing.words,
                play: closing.play,
                indented: false,
              );
            }),
          ),
        RippleLine(
          key: const ValueKey('chores-ripple'),
          padding: EdgeInsets.zero,
          groupId: _groupId,
          feature: RippleFeature.chores,
          ready: !_isLoading && _members.isNotEmpty && _awayReadFor == _groupId,
          wordsFor: (r) => _rippleWords(r, l10n),
          onTold: (r) {
            if (mounted) setState(() => _rippleShown = r);
          },
        ),
        if (_awayBackLine case final back? when _myAway == null)
          ChoreNoteLine(text: back)
        else if (_awayLine(l10n, note) case final away?
            when away.mine || _rippleShown?.kind != RippleKind.away)
          ChoreNoteLine(
            text: away.text,
            yes: away.mine
                ? (_myAway?.covers(DateTime.now()) ?? false)
                    ? l10n.choreAwayBack
                    : l10n.commonCancel
                : null,
            onYes: away.mine ? _endAway : null,
          ),
        if (_people.names.length >= 2)
          if (stayLine(l10n: l10n, members: _members, myUserId: _myUserId)
              case final leaving?)
            ChoreNoteLine(text: leaving),
      ];

  /// From how many chores even a small household with several zones can
  /// narrow the tab to one of them.
  static const _enoughToFilter = 12;

  Future<void> _pickZone(List<String> zones, String? zone) async {
    MomentDirector.of(context).touch();
    final picked = await showAppBottomSheet<({String? zone})>(
      context: context,
      title: _l10n.choreCreationZoneLabel,
      body: Builder(
        builder: (context) => Wrap(
          spacing: MitlistSpacing.sm,
          runSpacing: MitlistSpacing.sm,
          children: [
            for (final one in [null, ...zones])
              AppChip(
                label: one ?? _l10n.choreZoneAll,
                selected: one == zone,
                onSelected: (_) => Navigator.of(context).pop((zone: one)),
              ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _zoneFilter = picked.zone);
  }

  /// The week ahead, and in one fold every other chore there is, today's
  /// too: whatever is done with a chore, a press on its row gets there.
  List<MovingRow> _comingRows(
      AppLocalizations l10n, List<ChoreTurn> turns, String? about) {
    final supplies = _watchSuppliesIn(_groupId!);
    final coming = <ChoreTurn>[];
    final rest = <ChoreTurn>[];
    for (final t in turns) {
      if (t.over || t.area != null) continue;
      if (t.place == ChorePlace.putAway) {
        // What went into the plan is there.
        if (about == null && t.chore.restsInPlan == null) rest.add(t);
      } else if (t.due == null) {
        if (about == null) rest.add(t);
      } else if (t.isNow) {
        // Of one person only what comes: the note has what is theirs today.
        if (about == null) rest.add(t);
      } else if (about == null || t.holder == about) {
        (t.place == ChorePlace.later ? rest : coming).add(t);
      }
    }
    // Today's, then by their day, then what has none, then what is put away.
    int order(ChoreTurn t) => t.place == ChorePlace.putAway
        ? 3
        : t.due == null
            ? 2
            : t.isNow
                ? 0
                : 1;
    int byDay(ChoreTurn a, ChoreTurn b) {
      final kind = order(a) - order(b);
      if (kind != 0) return kind;
      if (order(a) == 1) {
        final day = a.ahead!.compareTo(b.ahead!);
        if (day != 0) return day;
      }
      if (order(a) < 2 && a.mine != b.mine) return a.mine ? -1 : 1;
      return _byName(a, b);
    }

    coming.sort(byDay);
    rest.sort(byDay);
    MovingRow row(ChoreTurn t) => (
          id: 'chore-${_names[t.id] ?? t.id}',
          build: () => _kept(
                t.id,
                (t, _people, supplies.contains(t.id), _penOf(t.id)),
                () => ChoreComingRow(
                  turn: t,
                  people: _people,
                  suppliesIn: supplies.contains(t.id),
                  crossed: _penOf(t.id),
                  onOpen: () => _openTurn(t.id),
                ),
              ),
        );

    return [
      if (coming.isEmpty && rest.isEmpty)
        _nothingHere('chores-coming-empty', l10n.choreComingEmpty),
      ...coming.map(row),
      if (rest.isNotEmpty) ...[
        (
          id: 'chores-rest',
          build: () => ChoreFoldHead(
                title: coming.isEmpty && about == null
                    ? l10n.choreAll
                    : l10n.choreRest,
                count: rest.length,
                open: _restOpen,
                onToggle: () => setState(() => _restOpen = !_restOpen),
              ),
        ),
        if (_restOpen) ...rest.map(row),
      ],
      if (about == null) ...[
        if (_plansOffered)
          (
            id: 'chores-make-plan',
            build: () => LinkRow(
                  label: l10n.planMake,
                  subtitle: l10n.planWhy,
                  chevron: false,
                  padding:
                      const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
                  onTap: _writePlan,
                ),
          ),
      ],
    ];
  }

  /// Who has what of the cleaning plan, this week and the next three.
  MovingRow _planTable(
          AppLocalizations l10n, CleaningPlan plan, List<ChoreTurn> turns) =>
      (
        id: 'plan',
        build: () {
          final areas = {
            for (final t in turns)
              if (t.area != null) t.id: t,
          };
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
            child: PlanTable(
              plan: plan,
              people: _people,
              names: {
                for (final t in areas.values) t.id: t.name,
              },
              now: {
                for (final MapEntry(key: id, value: t) in areas.entries)
                  id: (
                    who: t.area!.holders,
                    doneBy: _crossed[id]?.by ?? t.area!.done?.by,
                  ),
              },
              corner: PlanWord(l10n.commonChange,
                  label: l10n.planChange, onTap: _writePlan),
              onCell: (area, ahead) => unawaited(_openArea(
                areas[area]!,
                on: ahead == 0 ? null : plan.week(ahead).on,
              )),
            ),
          );
        },
      );

  MovingRow _nothingHere(String id, String words) => (
        id: id,
        build: () => Padding(
              padding: const EdgeInsets.all(MitlistSpacing.md),
              child: Text(
                words,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
      );

  static int _byName(ChoreTurn a, ChoreTurn b) =>
      a.name.toLowerCase().compareTo(b.name.toLowerCase());

  /// What was done, when and by whom, four weeks back.
  List<MovingRow> _latelyRows(AppLocalizations l10n, List<ChoreTurn> turns,
      String? about, DateTime now) {
    final done = [
      for (final one in doneLately(turns, now: now))
        if (about == null || one.time.by == about) one,
    ];
    if (done.isEmpty) {
      return [_nothingHere('chores-lately-empty', l10n.choreLatelyEmpty)];
    }
    final rows = <MovingRow>[];
    final seen = <String, int>{};
    for (final one in done) {
      // Done twice on one day, and an older server names no turn.
      final name = '${one.turn.id}-${one.time.on.toIso8601String()}';
      final nth = seen[name] = (seen[name] ?? 0) + 1;
      final id = 'done-$name-$nth';
      final thanks = one.time.turnId != null &&
          one.turn.current.sharesSubtasks &&
          !_people.former.contains(one.time.by);
      rows.add((
        id: id,
        build: () => _kept(
              id,
              (one, _people, thanks),
              () => ChoreDoneRow(
                done: one,
                people: _people,
                onOpen: () => _openTurn(one.turn.id),
                onThanks: thanks ? (thanks) => _thank([one], thanks) : null,
              ),
            ),
      ));
    }
    return rows;
  }

  /// The row built last for [id], while what it draws has not changed.
  Widget _kept(String id, Object from, Widget Function() build) {
    final kept = _rows[id];
    if (kept != null && kept.$1 == from) return kept.$2;
    final row = build();
    _rows[id] = (from, row);
    return row;
  }
}

/// What the rows under the note show, and where in the home.
class _Chips extends StatefulWidget {
  const _Chips({
    required this.under,
    required this.plan,
    required this.onUnder,
    required this.zone,
    required this.onZone,
  });

  final _Under under;

  /// The household has a cleaning plan.
  final bool plan;
  final ValueChanged<_Under> onUnder;
  final String? zone;

  /// Null where there is nothing to narrow.
  final VoidCallback? onZone;

  @override
  State<_Chips> createState() => _ChipsState();
}

class _ChipsState extends State<_Chips> {
  final _chips = {for (final under in _Under.values) under: GlobalKey()};

  @override
  void initState() {
    super.initState();
    _show();
  }

  @override
  void didUpdateWidget(_Chips old) {
    super.didUpdateWidget(old);
    if (old.under != widget.under) _show();
  }

  /// What is on is in sight, on a narrow phone too.
  void _show() => WidgetsBinding.instance.addPostFrameCallback((_) {
        final at = _chips[widget.under]!.currentContext;
        final chip = at?.findRenderObject();
        if (!mounted || at == null || chip == null) return;
        final position = Scrollable.of(at).position;
        final line = RenderAbstractViewport.of(chip);
        final last = line.getOffsetToReveal(chip, 1).offset + MitlistSpacing.md;
        final first =
            line.getOffsetToReveal(chip, 0).offset - MitlistSpacing.md;
        final to = math
            .min(math.max(position.pixels, last), first)
            .clamp(position.minScrollExtent, position.maxScrollExtent);
        if (to != position.pixels) position.jumpTo(to);
      });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(
        MitlistSpacing.md,
        MitlistSpacing.space3,
        MitlistSpacing.md,
        MitlistSpacing.sm,
      ),
      child: Row(
        spacing: MitlistSpacing.sm,
        children: [
          for (final (under, label) in [
            (_Under.coming, l10n.choreComingTitle),
            (_Under.lately, l10n.choreDoneLatelyTitle),
            if (widget.plan) (_Under.plan, l10n.planTab),
          ])
            KeyedSubtree(
              key: _chips[under],
              child: AppChip(
                label: label,
                selected: under == widget.under,
                onSelected: (_) => widget.onUnder(under),
              ),
            ),
          if (widget.onZone case final pick?)
            AppChip(
              label: widget.zone ?? l10n.choreZoneAll,
              selected: widget.zone != null,
              onSelected: (_) => pick(),
            ),
        ],
      ),
    );
  }
}

/// "Aylin" from "Aylin Demir"; null when there is no name.
String? _firstName(String? name) {
  final trimmed = name?.trim() ?? '';
  if (trimmed.isEmpty) return null;
  return trimmed.split(RegExp(r'\s+')).first;
}
