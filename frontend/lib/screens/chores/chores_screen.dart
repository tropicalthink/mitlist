import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:logger/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../l10n/app_localizations.dart';
import '../../models/chore_models.dart';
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
import '../../providers/thread_provider.dart';
import '../../router.dart' show BottomNavScaffold, currentGroupIdProvider;
import '../../services/chore_actions.dart';
import '../../services/group_id_validator.dart';
import '../../services/sse_service.dart' show SseEvent;
import '../../sheets/chore_creation_sheet.dart';
import '../../sheets/chore_turn_sheet.dart';
import '../../sheets/chore_weeks_sheet.dart';
import '../../sheets/chore_zones_sheet.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../utils/active_group_context.dart';
import '../../utils/calendar_days.dart';
import '../../utils/chore_catalog.dart';
import '../../utils/chore_day.dart';
import '../../utils/chore_next_due.dart';
import '../../utils/chore_starter.dart';
import '../../utils/chore_turn.dart';
import '../../utils/chore_words.dart';
import '../../utils/coalesced_refresh.dart';
import '../../utils/connection_trouble.dart';
import '../../utils/friendly_error.dart';
import '../../utils/live_events.dart';
import '../../utils/member_stays.dart';
import '../../utils/on_screen.dart';
import '../../utils/ripples.dart';
import '../../utils/shell_tab_load.dart';
import '../../utils/silent_failure.dart';
import '../../utils/thread_ledger.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_refresh.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/chip.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/fitting_title.dart';
import '../../widgets/load_error_state.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/tab_intro_line.dart';
import 'chore_lines.dart';
import 'chore_row.dart';
import 'chore_starter_screen.dart';

enum _ChoreMenuAction { starter, weeks, away, manageZones }

/// The household's chores as one rhythm: a line for each, with today at the
/// same place on all of them. Who did it when lies to its left, whose turn
/// it is now stands on it, what comes is on its way from the right.
class ChoresScreen extends ConsumerStatefulWidget {
  const ChoresScreen({super.key});

  @override
  ConsumerState<ChoresScreen> createState() => _ChoresScreenState();
}

/// Where a row stands while its moment plays: the part of the tab, and the
/// day it is sorted by.
typedef _Place = ({ChorePlace part, DateTime? day, bool mine});

class _ChoresScreenState extends ConsumerState<ChoresScreen> with OnScreen {
  bool _isLoading = true;
  bool _hasError = false;
  bool _refreshFailed = false;
  bool _hasHousehold = false;
  String? _groupId;

  /// The household's chores as the device has them.
  List<CurrentChore> _current = const [];

  /// Chores done or taken back on this screen, shown so until the device's
  /// own copy says it.
  final Map<String, CurrentChore> _here = {};

  /// Rows that keep their place while their moment plays (plan 072): done
  /// here or by a housemate, moved, handed on. What they show is always the
  /// chore as it now is; only where they stand waits.
  final Map<String, _Place> _held = {};

  /// Held rows that make room now, before they stand where they belong.
  final Set<String> _leaving = {};

  /// Lets the held rows go, together, once nothing has moved for a moment:
  /// a row someone is about to press never slides away under them.
  Timer? _letGo;

  /// The housemate whose done turn arrived now, by chore.
  final Map<String, String> _arrived = {};

  /// Chores whose last change was made here: the pen's haptic is theirs.
  final Set<String> _own = {};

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

  /// Parts of the tab the person opened on this visit.
  bool _allComing = false;
  bool _laterOpen = false;
  bool _putAwayOpen = false;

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

  /// The first-visit line's chore is being written.
  bool _introSaving = false;

  /// The rows as last built, with what each was built from: a change to one
  /// chore builds that one.
  final Map<String, (Object, Widget)> _rows = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _activateTabIfNeeded());
  }

  @override
  void cameOnScreen() {
    if (!_householdChangedWhileHidden) return;
    _householdChangedWhileHidden = false;
    _loadChores();
  }

  /// Leaving the tab puts "Your turns are yours again." away.
  @override
  void leftScreen() {
    if (_awayBackLine != null) setState(() => _awayBackLine = null);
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
    _letGo?.cancel();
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
      _apply(cached, allowSkeleton: cached.isEmpty);

      // Names only label rows the cache already painted.
      unawaited(_loadMembers(gid));

      // Background refresh; keep cache if it fails, but surface that the list
      // may be stale so the user isn't acting on silently-old data.
      unawaited(repo.refreshCurrentChores(gid).then((_) {
        if (mounted && _refreshFailed) setState(() => _refreshFailed = false);
      }).catchError((Object e) {
        _logger.w('Background chores refresh failed', error: e);
        if (!mounted) return;
        final offline = isConnectionTrouble(e);
        setState(() {
          // Offline is not news: the app-wide banner already says so, and the
          // cache is all there is to show.
          if (!offline) _refreshFailed = true;
          // Nothing cached and nothing fetched: stop the skeleton. Offline
          // that is an empty tab the user can still add to; a server error
          // gets the retry state.
          if (_isLoading) {
            _isLoading = false;
            _hasError = !offline;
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
    _here.clear();
    _dropHolds();
    _allComing = _laterOpen = _putAwayOpen = _asked = false;
    _askShown = null;
    _startAgainQuiet = null;
    _zoneFilter = null;
    _rows.clear();
  }

  /// Who lives here, for the names on the rows and whom a turn can go to.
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

  void _apply(List<CurrentChore> next, {bool allowSkeleton = false}) {
    final baseline = _weekGroup != _groupId || _current.isEmpty;
    if (!baseline) _noticeArrivals(next);
    final now = DateTime.now();
    setState(() {
      _current = next;
      _hasHousehold = true;
      _isLoading = allowSkeleton && next.isEmpty;
      _hasError = false;
      // Fresh data landed (cache write follows a successful refresh), so any
      // earlier stale-data notice no longer applies.
      _refreshFailed = false;
      _noticeWeek(next, now);
    });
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

  // ---- The rows --------------------------------------------------------------

  /// Every chore as the tab shows it. One that was done and does not come
  /// back is only there until its moment is over.
  List<ChoreTurn> _turns(DateTime now) => [
        for (final row in _current)
          if (_turnOf(_here[row.chore.id] ?? row, now) case final turn
              when !turn.over || _held.containsKey(turn.id))
            turn,
      ];

  ChoreTurn _turnOf(CurrentChore row, DateTime now) =>
      ChoreTurn.of(row, me: _myUserId, now: now);

  ChoreTurn? _turn(String id) {
    final row = _current.firstWhereOrNull((c) => c.chore.id == id);
    return row == null ? null : _turnOf(_here[id] ?? row, DateTime.now());
  }

  static _Place _placeOf(ChoreTurn turn) =>
      (part: turn.place, day: turn.due, mine: turn.mine);

  /// The parts of the tab in the order they are read, what waits longest
  /// first in each. Held rows stand where [held] says.
  static Map<ChorePlace, List<ChoreTurn>> _parts(
      List<ChoreTurn> turns, Map<String, _Place> held) {
    final parts = {for (final part in ChorePlace.values) part: <ChoreTurn>[]};
    _Place place(ChoreTurn t) => held[t.id] ?? _placeOf(t);
    DateTime day(ChoreTurn t) {
      final due = place(t).day;
      return due == null ? DateTime(9999) : dateOnly(due);
    }

    for (final turn in turns) {
      parts[place(turn).part]!.add(turn);
    }
    for (final part in parts.values) {
      part.sort((a, b) {
        final byDay = day(a).compareTo(day(b));
        if (byDay != 0) return byDay;
        if (place(a).mine != place(b).mine) return place(a).mine ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    }
    return parts;
  }

  /// Keeps a row where it is while its chore moves on.
  void _hold(ChoreTurn turn) {
    if (!onScreen || !MitlistAnimations.enabled(context)) return;
    _held.putIfAbsent(turn.id, () => _placeOf(turn));
    _leaving.remove(turn.id);
    // Longer than any moment takes, for a row that is not on screen to say
    // it is over; [_moved] shortens it.
    _restThenLetGo(MitlistAnimations.inkArrivalName * 2);
  }

  /// A held row's chore has moved on: time to read it, then it goes.
  void _moved() {
    if (_held.isEmpty || !mounted) return;
    _restThenLetGo(MitlistAnimations.inkArrivalName);
  }

  void _restThenLetGo(Duration rest) {
    _letGo?.cancel();
    _letGo = Timer(rest, _release);
  }

  void _release() {
    if (!mounted || _held.isEmpty) return;
    List<String> order(Map<String, _Place> held) => [
          for (final part in _parts(_turns(DateTime.now()), held).values)
            for (final turn in part) turn.id,
        ];
    final from = order(_held);
    final to = order(const {});
    setState(() {
      for (final id in _held.keys.toList()) {
        final turn = _turn(id);
        if (turn == null ||
            !turn.over &&
                turn.place == _held[id]!.part &&
                from.indexOf(id) == to.indexOf(id)) {
          _letIn(id);
        } else {
          _leaving.add(id);
        }
      }
    });
    if (_held.isEmpty) return _afterMoments();
    // Rows that are not on screen do not say when they have made room.
    _letGo = Timer(MitlistAnimations.slow * 2, () {
      if (!mounted) return;
      setState(() => _held.keys.toList().forEach(_letIn));
      _afterMoments();
    });
  }

  void _gone(String id) {
    if (!mounted || !_leaving.contains(id)) return;
    setState(() => _letIn(id));
    if (_held.isEmpty) _afterMoments();
  }

  void _letIn(String id) {
    _held.remove(id);
    _leaving.remove(id);
    _arrived.remove(id);
    _own.remove(id);
  }

  void _afterMoments() {
    _letGo?.cancel();
    if (_weekClosingOwed) setState(_playWeekClosing);
  }

  void _dropHolds() {
    _letGo?.cancel();
    _held.clear();
    _leaving.clear();
    _arrived.clear();
    _own.clear();
  }

  // ---- Doing them ------------------------------------------------------------

  ChoreActions get _actions =>
      ChoreActions(context, ref, groupId: _groupId!, people: _people);

  /// Done, by the reader or by a housemate they name: the stroke is drawn on
  /// today's line, the turn moves on to its next day and its next person,
  /// and the row then goes where it belongs. A second press while it does is
  /// not a second time.
  Future<void> _done(String id, {String? by}) async {
    if (_held.containsKey(id) || _here.containsKey(id)) return;
    final row = _current.firstWhereOrNull((c) => c.chore.id == id);
    final turn = _turn(id);
    if (row == null || turn == null) return;
    final who = by ?? _myUserId;
    MomentDirector.of(context).play(
      ChoreDone(id),
      reduceMotion: !MitlistAnimations.enabled(context),
      own: _people.isMe(who),
    );
    _lastDoneBy = who;
    setState(() {
      _hold(turn);
      if (_people.isMe(who)) _own.add(id);
      _here[id] = doneNow(row, by: who, now: DateTime.now());
    });
    final ok =
        await _actions.done(turn, by: by, onUndo: () => _undo(id, row, turn));
    await _settle(id, failed: !ok);
  }

  Future<void> _undo(String id, CurrentChore before, ChoreTurn turn) async {
    MomentDirector.of(context).touch();
    setState(() {
      _letIn(id);
      _here[id] = before;
    });
    await _actions.undoLast(turn);
    await _settle(id);
  }

  /// The change is written, or it failed: the device's copy says which from
  /// here on.
  Future<void> _settle(String id, {bool failed = false}) async {
    final gid = _groupId;
    if (!mounted || gid == null) return;
    final repo = await ref.read(choreRepositoryProvider.future);
    final rows = await repo.getCurrentChoresOnce(gid);
    if (!mounted || _groupId != gid) return;
    _here.remove(id);
    if (failed) _letIn(id);
    _apply(rows);
  }

  /// A housemate marked a turn done that this screen shows open (plan 072,
  /// Together): their stroke is drawn in their ink and their first name shows
  /// for a moment; no haptic. A burst lands without motion.
  void _noticeArrivals(List<CurrentChore> next) {
    final before = {for (final row in _current) row.chore.id: row};
    final arrived = <String, String>{};
    for (final row in next) {
      final id = row.chore.id;
      final open = before[id];
      if (open == null || !open.turnOpen) continue;
      if (_held.containsKey(id) || _here.containsKey(id)) continue;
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
      _hold(_turnOf(before[id]!, DateTime.now()));
      if (_held.containsKey(id)) _arrived[id] = by;
    }
  }

  Future<void> _openTurn(String id) async {
    // The press, in the frame of the tap, before anything is read.
    MomentDirector.of(context).touch();
    final gid = _groupId;
    final turn = _turn(id);
    if (gid == null || turn == null) return;
    await openChoreTurn(
      context,
      ref,
      groupId: gid,
      turn: turn,
      people: _people,
      onDone: ({by}) => _done(id, by: by),
      beforeChange: () {
        _hold(turn);
        _moved();
      },
    );
  }

  Future<void> _edit(String id) async {
    final chore = _turn(id)?.chore;
    if (chore == null) return;
    // The save patches the cache, so the live subscription repaints the row;
    // nothing to reload here.
    await ChoreCreationSheet.show(context, existingChore: chore);
  }

  Future<void> _addChore({String? initialTitle}) async {
    MomentDirector.of(context).touch();
    final created =
        await ChoreCreationSheet.show(context, initialTitle: initialTitle);
    if (created != true || !mounted) return;
    // The new one is on screen, wherever it is filed.
    if (_zoneFilter != null) setState(() => _zoneFilter = null);
    // Keep the live subscription and paint the local create immediately.
    final groupId = _groupId;
    if (groupId == null) return;
    final repo = await ref.read(choreRepositoryProvider.future);
    final current = await repo.getCurrentChoresOnce(groupId);
    if (!mounted || _groupId != groupId) return;
    _apply(current);

    // The local row carries no turn yet: the server picks whose it is.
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
    if (shown != null && _held.isNotEmpty) return shown;
    return _askShown = _askNow(turns, l10n);
  }

  Widget? _askNow(List<ChoreTurn> turns, AppLocalizations l10n) {
    final waiting = waitedAWhile(turns);
    final now = DateTime.now();
    final asking = _askShown?.key == const ValueKey('chores-start-again');
    if (waiting.length >= (asking ? 1 : kChoresPiledUp) &&
        !(_startAgainQuiet?.isAfter(now) ?? false)) {
      return ChoreAsk(
        key: const ValueKey('chores-start-again'),
        text: l10n.chorePiledUp(waiting.length),
        yes: l10n.choreStartAgain,
        no: l10n.choreOfferNo,
        onYes: () {
          setState(() => _asked = true);
          // One done a moment ago has started again already.
          unawaited(_actions.startAgain([
            for (final t in waiting)
              if (!_held.containsKey(t.id)) t,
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
      if (offer == null || _held.containsKey(turn.id)) continue;
      final words = choreOfferWords(l10n, turn.chore, offer);
      if (words == null) continue;
      void answer(bool yes) {
        setState(() => _asked = true);
        unawaited(_actions.answer(turn.chore, offer, yes: yes));
      }

      return ChoreAsk(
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
    if (_held.isEmpty) _playWeekClosing();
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
      if (status == 'completed') {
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
    await ChoreStarterScreen.open(
      context,
      groupId: gid,
      existingChoreNames: [for (final c in _current) c.chore.name],
    );
  }

  /// The Chores tab's first-visit line (D-79): with housemates, "whose turn
  /// is the bins?" and each of them as a choice; alone, the bins in one tap.
  /// Either way a real weekly chore, written offline-first.
  Widget _intro(AppLocalizations l10n, TabIntroScope scope) {
    final me = ref.watch(currentUserIdProvider).valueOrNull ?? _myUserId;
    final active = _members.where((m) => m.isActive).toList();
    // The reader first: "You" is the quickest yes.
    active.sortBy<num>((m) => m.userId == me ? 0 : 1);
    final solo = active.length < 2;
    return TabIntroLine(
      key: const ValueKey('chores-tab-intro'),
      text: solo ? l10n.tabIntroChoresSolo : l10n.tabIntroChoresTurns,
      onDismiss: () => unawaited(markTabIntroDone(ref, scope)),
      action: solo
          ? AppButton(
              key: const ValueKey('chores-tab-intro-bins'),
              text: l10n.tabIntroChoresSoloAction,
              variant: AppButtonVariant.outline,
              size: AppButtonSize.sm,
              icon: AppIcon(
                name: 'plus',
                size: 16,
                color: Theme.of(context).colorScheme.onSurface,
              ),
              isLoading: _introSaving,
              onPressed: _introSaving
                  ? null
                  : () => _startRotation(scope, first: null, active: active),
            )
          : Wrap(
              spacing: MitlistSpacing.sm,
              runSpacing: MitlistSpacing.sm,
              children: [
                for (final m in active)
                  AppChip(
                    key: ValueKey('chores-tab-intro-${m.userId}'),
                    label: m.userId == me
                        ? l10n.activityYou
                        : _firstName(m.displayName) ?? m.displayName,
                    onSelected: _introSaving
                        ? null
                        : (_) => _startRotation(
                              scope,
                              first: m,
                              active: active,
                              me: me,
                            ),
                  ),
              ],
            ),
    );
  }

  /// Adds the weekly bins, taking turns among [active] starting with
  /// [first] (everyone, whoever the server starts with, when null).
  Future<void> _startRotation(
    TabIntroScope scope, {
    required GroupMemberProfile? first,
    required List<GroupMemberProfile> active,
    String? me,
  }) async {
    if (_introSaving) return;
    setState(() => _introSaving = true);
    final l10n = _l10n;
    final code = Localizations.localeOf(context).languageCode;
    final lang = ChoreCatalog.languages.contains(code) ? code : 'en';
    try {
      // The starter's own bins: its name in the household's language, its
      // rhythm and effort, its day spread from today.
      final bins = ChoreStarter.build(
        groupId: scope.groupId,
        chosen: const {'bins'},
        lang: lang,
        existingZones: const [],
        today: DateTime.now(),
      ).chores.single;
      final repo = await ref.read(choreRepositoryProvider.future);
      await repo.createOfflineFirst(CreateChoreRequest(
        groupId: scope.groupId,
        name: bins.name,
        frequency: bins.frequency,
        periodInterval: bins.periodInterval,
        periodConfig: bins.periodConfig,
        assignmentType: 'round-robin',
        // The rotation in the order it goes round: the chosen person, then
        // the others as the household lists them.
        assignmentConfig: first == null
            ? const []
            : [
                first.userId,
                for (final m in active)
                  if (m.userId != first.userId) m.userId,
              ],
        effort: bins.effort,
      ));
      await markTabIntroDone(ref, scope);
      if (!mounted) return;
      AppToast.success(
        context,
        first == null
            ? l10n.choreCreationChoreAdded
            : first.userId == me
                ? l10n.tabIntroChoresAddedYou(bins.name)
                : l10n.tabIntroChoresAdded(
                    bins.name,
                    _firstName(first.displayName) ?? first.displayName,
                  ),
      );
    } catch (e) {
      if (!mounted) return;
      AppToast.error(context, friendlyErrorMessage(e, l10n));
    } finally {
      if (mounted) setState(() => _introSaving = false);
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
  /// to end it), else the housemates away now. Nothing when nobody is.
  ({String text, bool mine})? _awayLine(AppLocalizations l10n) {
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
    final now = [
      for (final a in away)
        if (a.covers(today))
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
    final l10n = AppLocalizations.of(context)!;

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

    final loadedZones = _activeZones();
    final hasAny = _current.isNotEmpty;
    final ready = _hasHousehold && !_isLoading && !_hasError && hasAny;

    // The first-visit line waits for the roster: its choices are the
    // household's members.
    final introScope =
        _groupId == null ? null : (tab: TabIntro.chores, groupId: _groupId!);
    final showIntro = watchTabIntro(
      ref,
      introScope,
      areaEmpty: !_hasHousehold || _isLoading || _hasError
          ? null
          : hasAny
              ? false
              : _members.isEmpty
                  ? null
                  : true,
    );
    final suppliesIn = ready ? _watchSuppliesIn(_groupId!) : const <String>{};

    return Scaffold(
      appBar: MitlistAppBar(
        // Smaller where large text and the buttons leave it too little room.
        title: FittingTitle(l10n.choreAppBarTitle, style: null, maxLines: 1),
        showHousehold: true,
        actions: [
          // Not a button floating over the chores: it would stand on the very
          // turns people come to press. The empty states carry their own, and
          // while loading or failed the screen does not know which applies.
          if (ready)
            IconButton(
              icon: const AppIcon(name: 'plus'),
              tooltip: l10n.choreAddChore,
              onPressed: _addChore,
            ),
          // Nothing to look back on or file before the first chore.
          if (_hasHousehold && _groupId != null && hasAny) _menu(l10n),
        ],
      ),
      body: ReInkHost(
        groupId: _groupId,
        feature: RippleFeature.chores,
        ready: !_isLoading,
        child: AppRefresh(
          onRefresh: _onRefresh,
          child: LayoutBuilder(builder: (context, box) {
            final layout = ChoreRowLayout(
              box.maxWidth,
              textScale: MediaQuery.textScalerOf(context).scale(1),
            );
            return CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                if (_isLoading)
                  SliverPadding(
                    padding: const EdgeInsets.only(top: MitlistSpacing.xl),
                    sliver: SliverList.builder(
                      itemCount: 6,
                      itemBuilder: (_, __) => ChoreRowSkeleton(layout: layout),
                    ),
                  )
                else if (_hasError)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: LoadErrorState(
                      title: l10n.loadErrorChores,
                      onRetry: () => _loadChores(),
                    ),
                  )
                else if (!_hasHousehold)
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
                else if (!hasAny) ...[
                  if (showIntro)
                    SliverToBoxAdapter(child: _intro(l10n, introScope!)),
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(MitlistSpacing.md),
                        child: AppEmptyState(
                          // The line above says what chores are for; the
                          // empty state keeps only its ways in.
                          title: showIntro ? '' : l10n.choreNoChoresTitle,
                          description:
                              showIntro ? null : l10n.choreNoChoresDesc,
                          // The common chores by room, ticked: a home set up
                          // in two taps. Writing one's own stays one tap away.
                          action: AppButton(
                            text: l10n.choreStarterOpen,
                            onPressed: _openStarter,
                          ),
                          secondaryAction: AppButton(
                            text: l10n.choreAddAChore,
                            variant: AppButtonVariant.outline,
                            icon: AppIcon(
                              name: 'plus',
                              size: 16,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                            onPressed: _addChore,
                          ),
                        ),
                      ),
                    ),
                  ),
                ] else ...[
                  ..._quietLines(l10n),
                  ..._rhythm(l10n, layout, loadedZones, suppliesIn),
                ],
                const SliverToBoxAdapter(
                  child: SizedBox(height: MitlistSpacing.xl),
                ),
              ],
            );
          }),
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
            case _ChoreMenuAction.weeks:
              _openWeeks();
            case _ChoreMenuAction.away:
              _setAway();
            case _ChoreMenuAction.manageZones:
              ChoreZonesSheet.show(context, groupId: _groupId!);
          }
        },
        itemBuilder: (context) => [
          PopupMenuItem(
            value: _ChoreMenuAction.starter,
            child: _MenuRow(icon: 'listBullet', text: l10n.choreStarterOpen),
          ),
          if (_knowsPlan)
            PopupMenuItem(
              value: _ChoreMenuAction.weeks,
              child: _MenuRow(icon: 'chartBar', text: l10n.choreWeeksTitle),
            ),
          // Only on a server with away mode, and with someone to pass turns
          // to.
          if (_away != null && _people.names.length > 1)
            PopupMenuItem(
              value: _ChoreMenuAction.away,
              child: _MenuRow(icon: 'calendarDays', text: l10n.choreAwayMenu),
            ),
          PopupMenuItem(
            value: _ChoreMenuAction.manageZones,
            child: _MenuRow(icon: 'squares2x2', text: l10n.choreManageZones),
          ),
        ],
      );

  /// The server tells who did what over the last weeks.
  bool get _knowsPlan => _current.any((c) => c.marks != null);

  void _openWeeks() {
    MomentDirector.of(context).touch();
    unawaited(ChoreWeeksSheet.show(
      context,
      rows: [for (final c in _current) _here[c.chore.id] ?? c],
      people: _people,
    ));
  }

  /// What the household should know before the chores: one line each, only
  /// while there is something to say.
  List<Widget> _quietLines(AppLocalizations l10n) => [
        SliverToBoxAdapter(
          child: RippleLine(
            groupId: _groupId,
            feature: RippleFeature.chores,
            ready:
                !_isLoading && _members.isNotEmpty && _awayReadFor == _groupId,
            wordsFor: (r) => _rippleWords(r, l10n),
            onTold: (r) {
              if (mounted) setState(() => _rippleShown = r);
            },
          ),
        ),
        if (_awayBackLine case final back? when _myAway == null)
          SliverToBoxAdapter(child: ChoreAwayLine(text: back))
        else if (_awayLine(l10n) case final away?
            when away.mine || _rippleShown?.kind != RippleKind.away)
          SliverToBoxAdapter(
            child: ChoreAwayLine(
              text: away.text,
              actionLabel: away.mine
                  ? (_myAway?.covers(DateTime.now()) ?? false)
                      ? l10n.choreAwayBack
                      : l10n.commonCancel
                  : null,
              onAction: away.mine ? _endAway : null,
            ),
          ),
        if (_people.names.length >= 2)
          if (stayLine(l10n: l10n, members: _members, myUserId: _myUserId)
              case final leaving?)
            SliverToBoxAdapter(child: ChoreAwayLine(text: leaving)),
        if (_refreshFailed)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                MitlistSpacing.md,
                MitlistSpacing.md,
                MitlistSpacing.md,
                0,
              ),
              child: ChoreStaleNotice(
                message: l10n.choreRefreshFailed,
                retryLabel: l10n.commonRetry,
                onRetry: _refreshQuietly,
              ),
            ),
          ),
        // Every turn of the week done (plan 072, Closed): one ink line over
        // the chores in the hand that finished it, one line.
        if (_weekClosing case final closing?)
          SliverToBoxAdapter(
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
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
                  pictures: false,
                );
              }),
            ),
          ),
      ];

  /// From how many open chores a household with several zones can narrow the
  /// tab to one of them: below that everything is in sight anyway.
  static const _enoughToFilter = 12;

  /// How many coming turns stand open.
  static const _comingShown = 10;

  List<Widget> _rhythm(
    AppLocalizations l10n,
    ChoreRowLayout layout,
    List<String>? loadedZones,
    Set<String> suppliesIn,
  ) {
    final now = DateTime.now();
    final all = _turns(now);
    final open = all.where((t) => t.place != ChorePlace.putAway).length;
    final zones = [
      for (final zone in loadedZones ?? const <String>[])
        if (all.any((t) => t.chore.category == zone)) zone,
    ];
    final filters = zones.length > 1 && open >= _enoughToFilter;
    // A zone that was taken away, or that no chip can clear any more, does
    // not narrow the tab.
    final zone = filters && zones.contains(_zoneFilter) ? _zoneFilter : null;
    final turns = zone == null
        ? all
        : [
            for (final t in all)
              if (t.chore.category == zone) t,
          ];
    final parts = _parts(turns, _held);
    final yours = parts[ChorePlace.yours]!;
    final anyone = parts[ChorePlace.anyone]!;
    final coming = parts[ChorePlace.coming]!;
    final later = parts[ChorePlace.later]!;
    final putAway = parts[ChorePlace.putAway]!;
    final cut = !_allComing && coming.length > _comingShown + 1;
    final today = dateOnly(now);
    final did = !_people.together
        ? const <PersonDid>[]
        : whoDidWhat(
            [for (final c in _current) _here[c.chore.id] ?? c],
            me: _myUserId ?? '',
            from: addDays(today, -6),
            people: _people.living,
          );

    final items = <(Key, Widget Function())>[
      if (yours.isNotEmpty)
        (
          const ValueKey('chores-yours'),
          () => ChoreSectionHead(title: l10n.choreYourTurn, layout: layout),
        )
      else if (anyone.isEmpty)
        (
          const ValueKey('chores-nothing'),
          () => NothingForYou(layout: layout, next: _nextForYou(turns, l10n)),
        ),
      for (final t in yours) _row(t, layout, suppliesIn),
      if (anyone.isNotEmpty) ...[
        (
          const ValueKey('chores-anyone'),
          () => ChoreSectionHead(title: l10n.choreAnyoneTitle, layout: layout),
        ),
        for (final t in anyone) _row(t, layout, suppliesIn),
      ],
      if (coming.isNotEmpty) ...[
        (
          const ValueKey('chores-coming'),
          () => ChoreSectionHead(
                title: _people.together
                    ? l10n.choreAroundTitle
                    : l10n.choreComingTitle,
                layout: layout,
              ),
        ),
        for (final t in cut ? coming.take(_comingShown) : coming)
          _row(t, layout, suppliesIn),
        if (cut)
          (
            const ValueKey('chores-coming-all'),
            () => _Quiet(
                  text: l10n.choreShowAll(coming.length),
                  onPressed: () => setState(() => _allComing = true),
                ),
          ),
      ],
      if (later.isNotEmpty) ...[
        (
          const ValueKey('chores-later'),
          () => ChoreFoldHead(
                title: l10n.choreSectionLater,
                count: later.length,
                open: _laterOpen,
                onToggle: () => setState(() => _laterOpen = !_laterOpen),
              ),
        ),
        if (_laterOpen)
          for (final t in later) _row(t, layout, suppliesIn),
      ],
      if (putAway.isNotEmpty) ...[
        (
          const ValueKey('chores-put-away'),
          () => ChoreFoldHead(
                title: l10n.chorePutAwayTitle,
                count: putAway.length,
                open: _putAwayOpen,
                onToggle: () => setState(() => _putAwayOpen = !_putAwayOpen),
              ),
        ),
        if (_putAwayOpen)
          for (final t in putAway) _row(t, layout, suppliesIn),
      ],
      if (did.isNotEmpty)
        (
          const ValueKey('chores-done-lately'),
          () => DoneLately(
                did: did,
                people: _people,
                onOpen: _knowsPlan ? _openWeeks : null,
              ),
        ),
    ];
    final index = {for (final (i, item) in items.indexed) item.$1: i};
    final ask = zone == null ? _ask(all, l10n) : null;

    return [
      if (filters)
        SliverToBoxAdapter(
          child: _ZoneChips(
            zones: zones,
            selected: zone,
            onSelected: (z) => setState(() => _zoneFilter = z),
          ),
        ),
      if (ask != null) SliverToBoxAdapter(child: ask),
      SliverPersistentHeader(
        pinned: true,
        delegate: RhythmAxis(
          layout: layout,
          height: MitlistSpacing.sm +
              MediaQuery.textScalerOf(context).scale(MitlistSpacing.space5),
          back: l10n.choreAxisWeeks((layout.scale.back / 7).round()),
          today: l10n.choreAxisToday,
        ),
      ),
      SliverList.builder(
        itemCount: items.length,
        findChildIndexCallback: (key) => index[key],
        addAutomaticKeepAlives: false,
        itemBuilder: (context, i) =>
            KeyedSubtree(key: items[i].$1, child: items[i].$2()),
      ),
    ];
  }

  (Key, Widget Function()) _row(
    ChoreTurn turn,
    ChoreRowLayout layout,
    Set<String> suppliesIn,
  ) {
    final id = turn.id;
    return (
      ValueKey('chore-$id'),
      () {
        final held = _held.containsKey(id);
        final own = _own.contains(id);
        final arrived = _arrived[id];
        final leaving = _leaving.contains(id);
        final supplies = suppliesIn.contains(id);
        final from = (
          turn,
          layout,
          _people,
          held,
          own,
          arrived,
          leaving,
          supplies,
        );
        final built = _rows[id];
        if (built != null && built.$1 == from) return built.$2;
        final row = ChoreRow(
          turn: turn,
          people: _people,
          layout: layout,
          onOpen: () => _openTurn(id),
          onEdit: () => _edit(id),
          onDone: held ? null : () => _done(id),
          own: own,
          // Only what happens in front of the person moves.
          moves: held,
          arrivalOf: arrived,
          leaving: leaving,
          onMoved: _moved,
          onGone: () => _gone(id),
          suppliesIn: supplies,
        );
        _rows[id] = (from, row);
        return row;
      },
    );
  }

  /// "Next for you: Bathroom, Thursday".
  String? _nextForYou(List<ChoreTurn> turns, AppLocalizations l10n) {
    final mine = turns
        .where((t) => t.mine && t.due != null && t.place != ChorePlace.putAway)
        .sortedBy((t) => t.due!)
        .firstOrNull;
    return mine == null
        ? null
        : l10n.choreNothingTodayNext(mine.name, choreDay(l10n, mine.due!));
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon, required this.text});

  final String icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          AppIcon(
            name: icon,
            size: 18,
            color: Theme.of(context).colorScheme.onSurface,
          ),
          const SizedBox(width: MitlistSpacing.sm),
          Flexible(
            child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
        ],
      );
}

/// Shows the rest of a part.
class _Quiet extends StatelessWidget {
  const _Quiet({required this.text, required this.onPressed});

  final String text;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: AppButton(
          text: text,
          variant: AppButtonVariant.ghost,
          color: AppButtonColor.neutral,
          onPressed: onPressed,
        ),
      );
}

/// The parts of a big home, to look at one of them.
class _ZoneChips extends StatelessWidget {
  const _ZoneChips({
    required this.zones,
    required this.selected,
    required this.onSelected,
  });

  final List<String> zones;
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(
          MitlistSpacing.md,
          MitlistSpacing.sm,
          MitlistSpacing.md,
          MitlistSpacing.xs,
        ),
        child: Row(
          children: [
            AppChip(
              label: AppLocalizations.of(context)!.choreZoneAll,
              selected: selected == null,
              onSelected: (_) => onSelected(null),
            ),
            for (final zone in zones)
              Padding(
                padding: const EdgeInsets.only(left: MitlistSpacing.sm),
                child: AppChip(
                  label: zone,
                  selected: selected == zone,
                  onSelected: (_) => onSelected(selected == zone ? null : zone),
                ),
              ),
          ],
        ),
      );
}

/// "Aylin" from "Aylin Demir"; null when there is no name.
String? _firstName(String? name) {
  final trimmed = name?.trim() ?? '';
  if (trimmed.isEmpty) return null;
  return trimmed.split(RegExp(r'\s+')).first;
}
