import 'package:collection/collection.dart' hide mergeSort;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:logger/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';

import 'package:intl/intl.dart';
import '../../models/chore_models.dart';
import '../../models/group_models.dart' show GroupMemberProfile;
import '../../providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import '../../providers/chore_provider.dart';
import '../../providers/group_provider.dart';
import '../../providers/grocery_provider.dart'
    show canonicalLinkServiceProvider;
import '../../providers/list_provider.dart';
import '../../models/list_models.dart'
    show CreateListItemRequest, ListItem, UpdateListItemRequest;
import '../../router.dart' show BottomNavScaffold, currentGroupIdProvider;
import '../../services/group_id_validator.dart';
import '../../services/scan/resolution/string_sim.dart' show normaliseText;
import '../../services/sse_service.dart' show SseEvent;
import '../../sheets/chore_creation_sheet.dart';
import 'chore_starter_screen.dart';
import '../../sheets/chore_detail_sheet.dart';
import '../../sheets/chore_load_sheet.dart';
import '../../sheets/chore_zones_sheet.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../theme/typography.dart';
import '../../utils/loaded_prefs.dart';
import '../../utils/calendar_days.dart';
import '../../utils/coalesced_refresh.dart';
import '../../utils/live_events.dart';
import '../../utils/chore_catalog.dart';
import '../../utils/chore_next_due.dart';
import '../../utils/chore_rhythm_label.dart';
import '../../utils/chore_starter.dart';
import '../../utils/hub_helpers.dart' show choreLedgerWhen;
import '../../utils/shell_tab_load.dart';
import '../../utils/active_group_context.dart';
import '../../utils/friendly_error.dart';
import '../../utils/member_stays.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/chip.dart';
import '../../widgets/chore_icon.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/load_error_state.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/tab_intro_line.dart';
import '../../widgets/list/list_settle_collapse.dart';
import '../../widgets/list_entrance.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../widgets/odometer.dart';
import '../../l10n/app_localizations.dart';
import '../../moments/line_ink.dart';
import '../../moments/moment.dart';
import '../../moments/moment_director.dart';
import '../../moments/pieces/closing_line.dart';
import '../../moments/pieces/ink_arrival.dart';
import '../../moments/pieces/ink_check.dart';
import '../../moments/pieces/ink_strike_text.dart';
import '../../moments/pieces/ink_stroke.dart';
import '../../moments/ripple_line.dart';
import '../../providers/thread_provider.dart';
import '../../utils/ripples.dart';

import '../../widgets/app_toast.dart';
import '../../theme/theme.dart';
import '../../utils/connection_trouble.dart';
import '../../utils/silent_failure.dart';
import '../../utils/thread_ledger.dart';
import '../../moments/re_ink_host.dart';

enum _ChoreMenuAction { starter, howItSplits, away, manageZones }

class ChoresScreen extends ConsumerStatefulWidget {
  const ChoresScreen({super.key});

  @override
  ConsumerState<ChoresScreen> createState() => _ChoresScreenState();
}

class _ChoresScreenState extends ConsumerState<ChoresScreen> {
  bool _isLoading = true;
  bool _hasError = false;
  bool _refreshFailed = false;
  final List<_Chore> _chores = [];

  /// Occurrences completed in the last 48h — the accountability ledger shown
  /// at the bottom ("who did what, when"), separate from the open-turn queue.
  final List<_DoneEntry> _recentlyDone = [];

  /// Rows held at their place while their moment plays (plan 072): the
  /// person's own done (stamped, the next turn sliding in, then settling
  /// out) or a housemate's arriving. Fresh data does not move them until
  /// the row lets go ([_releaseHeld]).
  final Map<String, _Chore> _held = {};

  /// Lets a held row go even if it never finishes its moment (scrolled
  /// away, the screen hidden).
  final Map<String, Timer> _heldFallback = {};

  void _holdRow(String id, _Chore row) {
    _held[id] = row;
    _heldFallback[id]?.cancel();
    _heldFallback[id] =
        Timer(MitlistAnimations.inkArrivalName * 3, () => _releaseHeld(id));
  }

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

  /// Folded at first: the queue is what a visit is for, and to someone new
  /// the ledger is rows of other people's work. One tap opens it.
  bool _doneSectionExpanded = false;

  /// The chore that just settled into the ledger, so its new row can land
  /// visibly (grow + highlight fade) instead of popping in.
  String? _justLandedChoreId;

  AppLocalizations get _l10n => AppLocalizations.of(context)!;
  StreamSubscription<List<CurrentChore>>? _sub;
  StreamSubscription<SseEvent>? _groupEventsSub;
  late final CoalescedRefresh<String> _membersLive =
      CoalescedRefresh(_loadMemberNames);
  late final CoalescedRefresh<String> _splitLive = CoalescedRefresh(_loadSplit);
  bool _filterMe = true;

  /// True once the person picked Me or Everyone on this visit. Until then a
  /// "Me" with nothing on it opens on the whole house instead (plans/051).
  bool _filterChosen = false;

  /// Household zone the queue is narrowed to, on top of Me/Everyone.
  /// Session-only: a zone is a momentary "what's left in the kitchen"
  /// question, not a standing preference like whose queue to show.
  String? _zoneFilter;
  bool _isMutating = false;
  bool _hasHousehold = false;
  String? _groupId;
  final Logger _logger = Logger();
  Map<String, String> _memberNames = {};

  /// The household's members as last read, for whose stay ends soon (D-62).
  List<GroupMemberProfile> _members = const [];

  /// The rows last applied, kept to relabel them when member names arrive.
  List<CurrentChore> _current = const [];
  bool _householdChangedWhileHidden = false;
  List<ChoreLoadEntry> _load = const [];
  String? _myUserId;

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

  // Baseline line height for the pinned section header's labelMedium text; the
  // actual header extent is scaled by the user's text scale in build().
  static const double _labelMediumLineHeight = 16.0;

  bool _tabLoadStarted = false;

  /// The first-visit line's chore is being written.
  bool _introSaving = false;

  @override
  void initState() {
    super.initState();
    withPrefs((prefs) {
      final saved = prefs.getBool('chores_filter_me');
      if (!mounted) return;
      if (saved != null) setState(() => _filterMe = saved);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _activateTabIfNeeded());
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
    for (final timer in _heldFallback.values) {
      timer.cancel();
    }
    _sub?.cancel();
    _groupEventsSub?.cancel();
    _membersLive.cancel();
    _splitLive.cancel();
    super.dispose();
  }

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
          _chores.clear();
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
      }
      _sub = repo.watchCurrentChores(gid).listen((currentChores) {
        if (!mounted) return;
        _applyCurrentChores(currentChores);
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
        // A turn done or taken back, here or by a housemate, counts at once.
        if (event.isResync ||
            event.type.startsWith('chore:') &&
                !event.type.startsWith('chore:subtask')) {
          _splitLive.schedule(gid);
        }
      });

      final cached = await repo.getCurrentChoresOnce(gid);
      if (!mounted) return;
      _applyCurrentChores(cached, allowSkeleton: cached.isEmpty);

      // Names only label rows the cache already painted.
      unawaited(_loadMemberNames(gid));

      // Background refresh; keep cache if it fails, but surface that the list
      // may be stale so the user isn't acting on silently-old data.
      unawaited(repo.refreshCurrentChores(gid).then((_) {
        if (mounted && _refreshFailed) setState(() => _refreshFailed = false);
      }).catchError((Object e) {
        _logger.w('Background chores refresh failed', error: e);
        if (!mounted) return;
        final offline = _isOffline(e);
        setState(() {
          // Offline is not news: the app-wide banner already says so, and the
          // cache is all there is to show.
          if (!offline) _refreshFailed = true;
          // Nothing cached and nothing fetched: stop the skeleton. Offline
          // that is an empty queue the user can still add to; a server error
          // gets the retry state.
          if (_isLoading) {
            _isLoading = false;
            _hasError = !offline;
          }
        });
      }));

      // Best-effort context for the fairness strip: who I am (to highlight my
      // share) and how the load has been split over the last 30 days. The UI
      // is already rendered from cache, so these only enrich it.
      unawaited(_loadFairnessContext(gid));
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
    _load = const [];
    _weekClosing = null;
    _weekClosingOwed = false;
    _lastDoneBy = null;
    _memberNames = {};
    _members = const [];
  }

  /// Member display names, so assignee avatars and turn labels show real
  /// names. Re-applies the rows already on screen once they arrive.
  Future<void> _loadMemberNames(String gid) async {
    try {
      final groupService = await ref.read(groupServiceProviderAsync.future);
      final members = await groupService.listMembers(gid);
      if (!mounted || _groupId != gid) return;
      _memberNames = {for (final m in members) m.userId: m.displayName};
      _members = members;
      _applyCurrentChores(_current, allowSkeleton: _isLoading);
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
  }

  /// Who did how much in the last 30 days.
  Future<void> _loadSplit(String gid) async {
    try {
      final choreService = await ref.read(choreServiceProviderAsync.future);
      final load = await choreService.getChoreLoad(gid, days: 30);
      if (mounted && _groupId == gid) setState(() => _load = load);
    } catch (e) {
      _logger.w('Chore load fetch failed', error: e);
    }
  }

  Future<void> _loadFairnessContext(String gid) async {
    try {
      final me = await ref.read(currentUserIdProvider.future);
      if (mounted && me != null) setState(() => _myUserId = me);
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
    try {
      final choreService = await ref.read(choreServiceProviderAsync.future);
      await Future.wait([
        _loadSplit(gid),
        () async {
          try {
            final away = await choreService.listAway(gid);
            final today = DateUtils.dateOnly(DateTime.now());
            if (mounted && _groupId == gid) {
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
            }
          } catch (e) {
            _logger.w('Away fetch failed', error: e);
            if (mounted && _groupId == gid) {
              setState(() => _awayReadFor = gid);
            }
          }
        }(),
      ]);
    } catch (e) {
      _logger.w('Chore service unavailable', error: e);
    }
  }

  void _applyCurrentChores(List<CurrentChore> currentChores,
      {bool allowSkeleton = false, String? landed}) {
    final sameGroup = _weekGroup == _groupId;
    _noticeArrivals(currentChores, baseline: !sameGroup || _current.isEmpty);
    _current = currentChores;
    final now = DateTime.now();
    final chores = <_Chore>[];
    final done = <_DoneEntry>[];
    final ledgerCutoff = now.subtract(const Duration(hours: 48));

    for (final entry in currentChores) {
      if (!entry.chore.isActive) continue;
      // Still playing its moment: it stays where it was, and lands in the
      // ledger when it lets go.
      if (_held[entry.chore.id] case final held?) {
        chores.add(held);
        continue;
      }

      // The pending occurrence is still marked completed/skipped until the
      // server rotates the turn (optimistic cache state). Treat it as a
      // ledger entry rather than a struck row in the queue.
      final pendingStatus = entry.pendingAssignment?.status.toLowerCase();
      final pendingDone =
          const {'completed', 'skipped'}.contains(pendingStatus);
      final nextName = entry.nextAssigneeUserId != null
          ? _memberNames[entry.nextAssigneeUserId]
          : null;
      final nextIsMine = entry.nextAssigneeUserId != null &&
          entry.nextAssigneeUserId == _myUserId;
      final recurs = entry.chore.frequency != 'none' &&
          entry.chore.frequency != 'adaptive';

      if (pendingStatus == 'skipped') {
        // Skipped here and not sent yet: the row shows the turn the server
        // will make (the next person's; the cache holds its day), so the
        // chore and its sheet stay on screen.
        final skippedTurnDue =
            entry.pendingAssignment?.dueDate ?? _nextDue(now, entry.chore);
        chores.add(_Chore(
          id: entry.chore.id,
          title: entry.chore.name,
          assigneeInitials:
              _initialsFor(entry.nextAssigneeUserId, _memberNames),
          assigneeName: nextName,
          hasAssignee: entry.nextAssigneeUserId != null ||
              entry.pendingAssignment?.userId != null,
          dueDate: skippedTurnDue,
          turnDue: skippedTurnDue,
          frequency: entry.chore.frequency,
          schedule: entry.chore,
          periodInterval: entry.chore.periodInterval,
          category: entry.chore.category,
          isMine: nextIsMine,
          supplies: entry.chore.supplies,
        ));
      } else if (!pendingDone) {
        // Passed to the reader because a housemate is away now (plan 072,
        // thread 6): the row says whose and till when.
        final turn = entry.pendingAssignment;
        final handedFrom = turn != null &&
                entry.assignedToMe &&
                turn.handedForAway &&
                !turn.awayEndsOn!.isBefore(DateUtils.dateOnly(now))
            ? _firstName(_memberNames[turn.handedFrom])
            : null;
        chores.add(_Chore(
          assignmentId: entry.pendingAssignment?.id,
          id: entry.chore.id,
          title: entry.chore.name,
          assigneeInitials:
              _initialsFor(entry.pendingAssignment?.userId, _memberNames),
          assigneeName: _memberNames[entry.pendingAssignment?.userId ?? ''],
          hasAssignee: entry.pendingAssignment?.userId != null,
          dueDate:
              entry.pendingAssignment?.dueDate ?? _nextDue(now, entry.chore),
          frequency: entry.chore.frequency,
          schedule: entry.chore,
          turnDue: entry.pendingAssignment?.dueDate,
          hasPastTurn: entry.lastAssignment != null,
          periodInterval: entry.chore.periodInterval,
          category: entry.chore.category,
          isMine: entry.assignedToMe,
          supplies: entry.chore.supplies,
          assigneeId: entry.pendingAssignment?.userId,
          nextTurnUserId: entry.nextAssigneeUserId,
          nextTurnName: entry.nextAssigneeUserId != null
              ? _memberNames[entry.nextAssigneeUserId]
              : null,
          nextTurnIsMine: entry.nextAssigneeUserId != null &&
              entry.nextAssigneeUserId == _myUserId,
          handedFromName: handedFrom,
          awayEndsOn:
              handedFrom == null ? null : entry.pendingAssignment?.awayEndsOn,
        ));
      }

      // Ledger: the last completed occurrence, so the household can see who
      // did what without asking. A chore legitimately appears in BOTH lists
      // (Sam did it 2h ago, Alex's turn is already pending).
      final last = pendingDone ? entry.pendingAssignment : entry.lastAssignment;
      final lastDoneAt = last?.completedAt;
      if (last != null &&
          last.status.toLowerCase() == 'completed' &&
          lastDoneAt != null &&
          lastDoneAt.isAfter(ledgerCutoff)) {
        // Credit whoever did it; a housemate's turn done for them says so.
        final doer = last.completedBy ?? last.userId;
        final coveredFor = last.completedBy != null &&
                last.userId.isNotEmpty &&
                last.completedBy != last.userId
            ? last.userId
            : null;
        done.add(_DoneEntry(
          choreId: entry.chore.id,
          title: entry.chore.name,
          completedAt: lastDoneAt,
          byUserId: doer,
          byLabel: _memberNames[doer],
          // An empty doer is the repository's placeholder for a chore this
          // device completed before the server assigned it: that was us.
          byIsMe: doer == _myUserId || doer.isEmpty,
          coveredForName:
              coveredFor == null ? null : _firstName(_memberNames[coveredFor]),
          coveredForIsMe: coveredFor != null &&
              (coveredFor == _myUserId || entry.assignedToMe && pendingDone),
          // Done here and not sent yet: the next turn the server will make
          // (the next person, due by the chore's rule from when it was done).
          nextDueDate: pendingDone
              ? (recurs
                  ? nextChoreDue(lastDoneAt.toLocal(), entry.chore,
                      turnDue: entry.pendingAssignment?.dueDate)
                  : null)
              : entry.pendingAssignment?.dueDate,
          nextTurnName: pendingDone
              ? (recurs ? nextName : null)
              : _memberNames[entry.pendingAssignment?.userId ?? ''],
          nextTurnIsMine:
              pendingDone ? recurs && nextIsMine : entry.assignedToMe,
        ));
      }
    }
    done.sort((a, b) => b.completedAt.compareTo(a.completedAt));

    setState(() {
      _chores
        ..clear()
        ..addAll(chores);
      _recentlyDone
        ..clear()
        ..addAll(done);
      _justLandedChoreId = landed;
      _hasHousehold = true;
      _isLoading = allowSkeleton && chores.isEmpty && done.isEmpty;
      _hasError = false;
      // Fresh data landed (cache write follows a successful refresh), so any
      // earlier stale-data notice no longer applies.
      _refreshFailed = false;
      _noticeWeek(currentChores, now);
    });
  }

  /// A housemate marked a turn done that this screen shows open (plan 072,
  /// Together): their stroke draws on the row in their ink and their first
  /// name shows for a moment; no haptic. A burst lands without motion.
  void _noticeArrivals(List<CurrentChore> next, {required bool baseline}) {
    if (baseline || !mounted) return;
    final arrived = <String, ({_Chore row, String by})>{};
    for (final entry in next) {
      final id = entry.chore.id;
      if (_held.containsKey(id)) continue;
      final row = _chores.firstWhereOrNull((c) => c.id == id && !c.completed);
      final turn = row?.assignmentId;
      if (row == null || turn == null) continue;
      final done = [
        entry.pendingAssignment,
        entry.lastAssignment
      ].firstWhereOrNull((a) =>
          a != null && a.id == turn && a.status.toLowerCase() == 'completed');
      if (done == null) continue;
      final by = done.completedBy ?? done.userId;
      if (by.isEmpty || by == _myUserId) continue;
      arrived[id] = (row: row, by: by);
    }
    if (arrived.isEmpty) return;
    final director = MomentDirector.of(context);
    for (final e in arrived.entries) {
      director.play(HousemateChoreDone(e.key, e.value.by));
      _lastDoneBy = e.value.by;
    }
    if (!director.arrivalsMove(arrived.length,
        reduceMotion: !MitlistAnimations.enabled(context))) {
      return;
    }
    for (final e in arrived.entries) {
      _holdRow(
        e.key,
        e.value.row
          ..completed = true
          ..doneBy = e.value.by
          ..arriving = true,
      );
    }
  }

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
        due = pending?.dueDate ?? _nextDue(now, entry.chore);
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

  /// A held row finished its moment: it settles into the ledger, or, for a
  /// housemate's, the row shows the turn as it now is.
  void _releaseHeld(String id) {
    _heldFallback.remove(id)?.cancel();
    final held = _held.remove(id);
    if (held == null || !mounted) return;
    final entry = _current.firstWhereOrNull((e) => e.chore.id == id);
    final stillOpen = entry == null ||
        (held.assignmentId != null &&
            entry.turnOpen &&
            entry.pendingAssignment?.id == held.assignmentId);
    if (!held.arriving && stillOpen) {
      // The write has not reached the cache yet: move it by hand; the next
      // read replaces the estimate.
      _finishSettle(id, held);
    } else {
      _applyCurrentChores(_current, landed: held.arriving ? null : id);
    }
    if (_held.isEmpty && _weekClosingOwed) setState(_playWeekClosing);
  }

  /// The ink a mark by [userId] is drawn in, and their hand.
  LineInk _inkOf(String? userId) => LineInk.of(
        makerId: userId == null || userId.isEmpty ? null : userId,
        meId: _myUserId,
        roster: _memberNames.keys,
        theme: Theme.of(context),
        former: {
          for (final m in _members)
            if (!m.isActive) m.userId,
        },
      );

  /// The line that slides into a done row: who has the turn next and when.
  ({String text, Color? ink})? _nextLineFor(_Chore chore) {
    if (!chore.recurs) return null;
    final l10n = _l10n;
    final due =
        _nextDue(DateTime.now(), chore.schedule, turnDue: chore.turnDue);
    final day = _dayWords(l10n, due);
    if (chore.nextTurnIsMine) {
      return (text: l10n.momentChoreNextYou(day), ink: _inkOf(_myUserId).ink);
    }
    final name = _firstName(chore.nextTurnName);
    if (name == null) return (text: l10n.momentChoreNextDay(day), ink: null);
    return (
      text: l10n.momentChoreNext(name, day),
      ink: _inkOf(chore.nextTurnUserId).ink,
    );
  }

  /// Pull to refresh keeps the rows on screen and asks the server again;
  /// only a screen with nothing to keep reloads from scratch.
  Future<void> _onRefresh() async {
    final gid = _groupId;
    if (gid == null || _hasError || !_hasHousehold) return _loadChores();
    unawaited(_loadMemberNames(gid));
    unawaited(_loadFairnessContext(gid));
    await _refreshQuietly();
  }

  /// True for failures that only say the connection is bad.
  static bool _isOffline(Object e) => isConnectionTrouble(e);

  Future<void> _addChore({String? initialTitle}) async {
    MomentDirector.of(context).touch();
    final created =
        await ChoreCreationSheet.show(context, initialTitle: initialTitle);
    if (created != true || !mounted) return;

    // A queued or household-assigned chore may not be "Mine" yet, so a filtered
    // list would swallow the row the user just watched themselves create. This
    // is the system widening the view for one moment, not the user changing
    // their mind, so it must not overwrite their saved filter preference.
    if (_filterMe) _setFilterMe(false, persist: false);
    if (_zoneFilter != null) _setZoneFilter(null);

    // Keep the live subscription and paint the local create immediately.
    // Restarting the entire load waits for member lookup and resubscription
    // before the user can see the chore they just saved.
    final groupId = _groupId;
    if (groupId == null) return;
    final repo = await ref.read(choreRepositoryProvider.future);
    final current = await repo.getCurrentChoresOnce(groupId);
    if (!mounted || _groupId != groupId) return;
    _applyCurrentChores(current);

    // The local row carries no assignment yet: the server picks the turn. Until
    // it lands the row renders bare (no avatar, no assignee, no next-turn line)
    // beside fully dressed neighbours. Refreshing feeds the watch stream, which
    // repaints the row complete. Best-effort: offline it simply stays queued.
    unawaited(repo.refreshCurrentChores(groupId).then((_) {
      if (mounted && _refreshFailed) setState(() => _refreshFailed = false);
    }).catchError((Object e) {
      _logger.w('Post-create chores refresh failed', error: e);
    }));
  }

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

  /// "Last 30 days, in points: Aylin 14 · You 9 · Theo 6", busiest first;
  /// only people who did something, so nobody is listed with a zero. Points
  /// weigh each chore by its effort; an older server only counts chores.
  /// A big house names the top three (and you), then "12 more".
  String? _splitLine(AppLocalizations l10n) {
    if (_memberNames.length < 2) return null;
    final inPoints = _load.isNotEmpty && _load.every((e) => e.points != null);
    int score(ChoreLoadEntry e) => inPoints ? e.points! : e.completedCount;
    final done = [
      for (final e in _load)
        if (score(e) > 0) e,
    ]..sort((a, b) => score(b).compareTo(score(a)));
    final people = [
      for (final e in done)
        if (e.userId == _myUserId)
          (mine: true, text: '${l10n.choreLedgerYou} ${score(e)}')
        else if (_firstName(_memberNames[e.userId]) case final name?)
          (mine: false, text: '$name ${score(e)}'),
    ];
    if (people.isEmpty) return null;
    final line = _fewNamed(people, l10n);
    return inPoints
        ? l10n.choreSplitLinePoints(line.join(' · '))
        : l10n.choreSplitLine(line.join(' · '));
  }

  /// The first [shown] of [people], plus the reader when they come later,
  /// then "N more"; everyone when only one more would be left out.
  static List<String> _fewNamed(
    List<({bool mine, String text})> people,
    AppLocalizations l10n, {
    int shown = 3,
  }) {
    if (people.length <= shown + 1) return [for (final p in people) p.text];
    final named = [
      for (final (i, p) in people.indexed)
        if (i < shown || p.mine) p.text,
    ];
    final rest = people.length - named.length;
    if (rest <= 0) return named;
    return [...named, l10n.choreMorePeople(rest)];
  }

  // ---- Threads and ripples (plan 072) --------------------------------------

  /// The ripple told on this visit, so the away line does not say it twice.
  Ripple? _rippleShown;

  /// The chores whose supply lines on the lists are all ticked (thread 5).
  /// Redraws only when that set changes.
  Set<String> _watchSuppliesIn(String groupId) {
    final withSupplies = [
      for (final c in _chores)
        if (c.supplies.isNotEmpty && !c.completed) c.id,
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
        _firstName(_memberNames[ripple.personId ?? '']);
    if (name == null || _chores.isEmpty) return RippleWords.drop;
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
        for (final c in _chores) {
          if (c.completed || c.assigneeId != person) continue;
          if (first == null || c.dueDate.isBefore(first)) first = c.dueDate;
        }
        if (first == null) return null;
        final days = DateUtils.dateOnly(first).difference(today).inDays;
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
    if (away == null || _memberNames.length < 2) return null;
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
          if (_firstName(_memberNames[a.userId]) case final name?)
            (name: name, until: a.endsOn),
    ];
    if (now.isEmpty) return null;
    if (now.length == 1) {
      return (
        mine: false,
        text: l10n.choreAwayOne(now.single.name, day(now.single.until)),
      );
    }
    final names = _fewNamed(
      [for (final p in now) (mine: false, text: p.name)],
      l10n,
    );
    return (mine: false, text: l10n.choreAwayMany(names.join(', ')));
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
      lastDate: today.add(const Duration(days: 365)),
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
      _loadFairnessContext(gid),
    ]);
  }

  Future<void> _openLoadSheet() async {
    MomentDirector.of(context).touch();
    await ChoreLoadSheet.show(
      context,
      entries: _load,
      memberNames: _memberNames,
      days: 30,
      myUserId: _myUserId,
    );
  }

  /// Opens the prefilled edit sheet for a chore. The full chore comes from
  /// the cache, which carries edits still queued offline; the server is only
  /// asked when the chore is not cached.
  Future<void> _editChore(String id, {Chore? chore}) async {
    final gid = _groupId;
    if (chore == null && gid != null) {
      final repo = await ref.read(choreRepositoryProvider.future);
      chore = (await repo.getCachedChore(gid, id))?.chore;
    }
    if (chore == null) {
      try {
        final service = await ref.read(choreServiceProviderAsync.future);
        chore = (await service.getChoreDetails(id)).chore;
      } catch (e) {
        if (!mounted) return;
        _showChoreActionError(friendlyErrorMessage(e, _l10n));
        return;
      }
    }
    if (!mounted) return;
    // The save patches the cache, so the live subscription repaints the row;
    // nothing to reload here.
    await ChoreCreationSheet.show(context, existingChore: chore);
  }

  Future<void> _openChoreDetail(String id) async {
    // The press, in the frame of the tap, before anything is read.
    MomentDirector.of(context).touch();
    var chore = _chores.firstWhereOrNull((item) => item.id == id);
    if (chore == null) {
      // Opened from the "Done recently" ledger: the queue row is gone, so
      // synthesize the fallbacks the sheet needs; the service fetch below
      // supplies the real details.
      final entry = _recentlyDone.firstWhereOrNull((e) => e.choreId == id);
      if (entry == null) {
        _logger.w('openChoreDetail: chore $id not in local list');
        return;
      }
      chore = _Chore(
        id: entry.choreId,
        title: entry.title,
        assigneeInitials: '',
        hasAssignee: entry.nextTurnName != null,
        dueDate: entry.nextDueDate ?? DateTime.now(),
        completed: true,
      );
    }
    final repo = await ref.read(choreRepositoryProvider.future);
    final gid = _groupId;
    // The cached entry is what the row shows, queued offline edits included,
    // so it leads; the details fetch only adds the stats. Offline that fetch
    // is answered from the response cache when it can be, and a chore still
    // waiting for its create has no server details at all.
    final cached = gid == null ? null : await repo.getCachedChore(gid, id);
    // The cache already swapped in the server id if the create has synced.
    final serverId = cached?.chore.id ?? id;
    Future<ChoreDetails?> fetchDetails() async {
      if (serverId.startsWith('local-')) return null;
      try {
        final service = await ref.read(choreServiceProviderAsync.future);
        return await service.getChoreDetails(serverId);
      } catch (_) {
        // Keep the sheet available offline or when an older API does not
        // expose details yet.
        return null;
      }
    }

    Future<List<ChoreSubtask>?> fetchSubtasks() async {
      try {
        return await repo.loadSubtasks(id);
      } catch (_) {
        return null;
      }
    }

    ChoreDetails? details;
    List<ChoreSubtask> subtasks = const [];
    Future<ChoreDetailStats?>? statsLater;
    Future<List<ChoreSubtask>?>? subtasksLater;
    if (cached != null) {
      // Everything the sheet leads with is cached: open it now and let the
      // server's stats and subtasks fill in.
      try {
        subtasks = await repo.getCachedSubtasks(id);
      } catch (e, st) {
        reportSilentFailure(e, st);
      }
      statsLater = fetchDetails().then((d) => d == null
          ? null
          : ChoreDetailStats(
              trackedCount: d.stats.trackedCount,
              lastTrackedAt: d.stats.lastTrackedAt,
              lastDoneByLabel: d.stats.lastDoneByUserId != null
                  ? _shortUserLabel(d.stats.lastDoneByUserId!)
                  : null,
              averageFrequencyHours: d.stats.averageFrequencyHours,
            ));
      subtasksLater = fetchSubtasks();
    } else {
      details = await fetchDetails();
      subtasks = await fetchSubtasks() ?? const [];
    }
    if (!mounted) return;
    // Editing needs the full chore to prefill the sheet; the cache has it even
    // offline.
    final choreForEdit = cached?.chore ?? details?.chore;
    final pending = cached?.pendingAssignment ?? details?.pendingAssignment;
    final nextAssigneeId =
        cached?.nextAssigneeUserId ?? details?.nextAssigneeUserId;
    // Skipped here and not sent yet: the sheet shows the turn the row shows
    // (the next person's, due by the chore's rule), not the skipped one.
    final skippedHere = pending?.status.toLowerCase() == 'skipped';
    final supplies = choreForEdit?.supplies ?? chore.supplies;
    final choreTitle = choreForEdit?.name ?? chore.title;
    await ChoreDetailSheet.show(
      context,
      choreId: id,
      title: choreTitle,
      statusLabel: _statusLabel(
          skippedHere ? null : cached?.dueStatus ?? details?.dueStatus,
          chore.completed),
      // A placeholder assignment (completed before the create synced) has no
      // assignee yet.
      assignee: skippedHere
          ? (nextAssigneeId != null ? _shortUserLabel(nextAssigneeId) : '')
          : pending != null && pending.userId.isNotEmpty
              ? _shortUserLabel(pending.userId)
              : chore.assigneeInitials,
      nextAssignee: skippedHere
          ? null
          : nextAssigneeId != null
              ? _shortUserLabel(nextAssigneeId)
              : chore.nextTurnName,
      frequencyLabel: choreForEdit != null
          ? choreRhythmLabel(
              _l10n, choreForEdit.frequency, choreForEdit.periodInterval)
          : choreRhythmLabel(_l10n, chore.frequency, chore.periodInterval),
      zone: choreForEdit?.category ?? chore.category,
      dueDate: skippedHere ? chore.dueDate : pending?.dueDate ?? chore.dueDate,
      trackedCount: details?.stats.trackedCount,
      lastTrackedAt: details?.stats.lastTrackedAt,
      lastDoneByLabel: details?.stats.lastDoneByUserId != null
          ? _shortUserLabel(details!.stats.lastDoneByUserId!)
          : null,
      averageFrequencyHours: details?.stats.averageFrequencyHours,
      subtasks: subtasks,
      statsLater: statsLater,
      subtasksLater: subtasksLater,
      supplies: supplies,
      onMarkDone: chore.completed
          ? null
          : () async {
              Navigator.of(context).pop();
              await _toggleComplete(id);
            },
      onSkip: chore.completed
          ? null
          : (reason) async {
              Navigator.of(context).pop();
              await _skipChore(id, choreTitle, reason: reason);
            },
      onRescheduleTomorrow: chore.completed
          ? null
          : () async {
              Navigator.of(context).pop();
              await _rescheduleTomorrow(id, choreTitle);
            },
      onUndo: chore.completed || chore.hasPastTurn
          ? () async {
              Navigator.of(context).pop();
              await _undoLastExecution(id, announce: choreTitle);
            }
          : null,
      // Subtask edits are local + queued, so they work offline; a failure
      // here is a local storage error, not the network.
      onToggleSubtask: (subtaskId, completed) async {
        try {
          await repo.toggleSubtaskOfflineFirst(id, subtaskId, completed);
        } catch (e) {
          if (!mounted) return;
          _showChoreActionError(_l10n.choreFailedUpdateSubtask);
        }
      },
      onAddSubtask: (title) async {
        try {
          final created = await repo.addSubtaskOfflineFirst(id, title);
          return created.id;
        } catch (e) {
          if (!mounted) return null;
          _showChoreActionError(_l10n.choreFailedAddSubtask);
          return null;
        }
      },
      onDeleteSubtask: (subtaskId) async {
        try {
          await repo.deleteSubtaskOfflineFirst(id, subtaskId);
        } catch (e) {
          if (!mounted) return;
          _showChoreActionError(
              friendlyErrorMessage(e, AppLocalizations.of(context)!));
        }
      },
      onAddSuppliesToList: () async {
        await _addSuppliesToList(repo.resolveId(id), supplies);
      },
      onEdit: choreForEdit == null
          ? null
          : () async {
              Navigator.of(context).pop();
              await _editChore(id, chore: choreForEdit);
            },
      onDelete: () => _deleteChore(id, name: choreTitle),
    );
  }

  String _statusLabel(String? dueStatus, bool completed) {
    if (completed) return _l10n.choreStatusDone;
    return switch (dueStatus) {
      'overdue' => _l10n.choreStatusOverdue,
      'due_today' => _l10n.choreStatusDueToday,
      'due_soon' => _l10n.choreStatusDueSoon,
      'later' => _l10n.choreStatusScheduled,
      _ => _l10n.choreStatusPending,
    };
  }

  /// A member's name for the detail sheet. Without the roster (offline on a
  /// cold start) it is "You" or "Someone", never an id.
  String _shortUserLabel(String userId) {
    final name = _memberNames[userId];
    if (name != null && name.isNotEmpty) return name;
    if (userId == _myUserId) return _l10n.activityYou;
    return _l10n.choreLedgerSomeone;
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
      if (mounted) setState(() => _refreshFailed = !_isOffline(e));
    }
  }

  /// Marking done is a *turn passing*, not a strike-through: the card settles
  /// out of the queue and lands in the "Done recently" ledger with who/when,
  /// while the snackbar says when the chore comes back. The server rotates the
  /// real next turn; a later refresh replaces the optimistic estimate.
  Future<void> _toggleComplete(String id) async {
    if (_isMutating) return;
    _isMutating = true;
    final l10n = AppLocalizations.of(context)!;
    try {
      final chore = _chores.firstWhereOrNull((c) => c.id == id);
      if (chore == null || chore.completed || _held.containsKey(id)) {
        return;
      }
      // Done (plan 072): the row stamps the turn in the person's ink and
      // their haptic plays as the pen lifts; the next turn slides into the
      // slot and the row settles out (_releaseHeld). Only the row redraws.
      final still = !MitlistAnimations.enabled(context);
      MomentDirector.of(context).play(ChoreDone(id), reduceMotion: still);
      chore.completed = true; // guards re-taps while the card settles
      chore.doneBy = _myUserId;
      _lastDoneBy = _myUserId;
      if (still) {
        _finishSettle(id);
      } else {
        _holdRow(id, chore);
      }

      final repo = await ref.read(choreRepositoryProvider.future);
      await repo.completeOfflineFirst(id, groupId: _groupId);
      if (!mounted) return;
      // Says where the turn went, so the rotation moving on is confirmed
      // where the person is looking.
      final back = _formatDate(
          _nextDue(DateTime.now(), chore.schedule, turnDue: chore.turnDue));
      final next = _nextTurnFirstName(chore);
      // With motion the row says who is next; the toast carries Undo.
      final backLabel = !chore.recurs || MitlistAnimations.enabled(context)
          ? l10n.choreDoneSnackbar(chore.title)
          : next != null
              ? l10n.choreDoneNextSnackbar(chore.title, next, back)
              : l10n.choreDoneBackSnackbar(chore.title, back);
      AppToast.undo(
        context,
        message: backLabel,
        onUndo: () => _undoComplete(id),
      );
    } catch (e) {
      if (!mounted) return;
      _restoreToQueue(id);
      _showChoreActionError(_l10n.choreFailedComplete);
    } finally {
      _isMutating = false;
    }
  }

  /// Moves a just-completed chore from the queue into the ledger (optimistic
  /// "You · just now" entry). Called when its settle animation finishes.
  void _finishSettle(String id, [_Chore? held]) {
    if (!mounted) return;
    setState(() {
      final idx = _chores.indexWhere((c) => identical(c, held) || c.id == id);
      if (idx == -1) return;
      _justLandedChoreId = id;
      final chore = _chores.removeAt(idx);
      _recentlyDone.insert(
        0,
        _DoneEntry(
          choreId: chore.id,
          title: chore.title,
          completedAt: DateTime.now(),
          byUserId: _myUserId ?? '',
          byLabel: null, // null + byIsMe renders as "You"
          byIsMe: true,
          // Ticking a housemate's turn is covering for them.
          coveredForName: !chore.isMine && chore.hasAssignee
              ? _firstName(chore.assigneeName)
              : null,
          // The server rotates the real turn; until it answers, the ledger
          // shows the turn the queue row already named as next.
          nextDueDate: chore.recurs
              ? _nextDue(DateTime.now(), chore.schedule, turnDue: chore.turnDue)
              : null,
          nextTurnName: chore.recurs ? chore.nextTurnName : null,
          nextTurnIsMine: chore.recurs && chore.nextTurnIsMine,
          restoreChore: chore,
        ),
      );
    });
  }

  /// Puts a chore back in the queue (failed complete, or user tapped Undo).
  void _restoreToQueue(String id) {
    if (!mounted) return;
    _heldFallback.remove(id)?.cancel();
    setState(() {
      _held.remove(id);
      if (_justLandedChoreId == id) _justLandedChoreId = null;
      final entryIdx = _recentlyDone
          .indexWhere((e) => e.choreId == id && e.restoreChore != null);
      if (entryIdx != -1) {
        final entry = _recentlyDone.removeAt(entryIdx);
        entry.restoreChore!.completed = false;
        _chores.add(entry.restoreChore!);
      } else {
        final chore = _chores.firstWhereOrNull((c) => c.id == id);
        chore?.completed = false;
      }
    });
  }

  Future<void> _undoComplete(String id) async {
    try {
      MomentDirector.of(context).touch();
      _restoreToQueue(id);
      final repo = await ref.read(choreRepositoryProvider.future);
      await repo.undoOfflineFirst(id, groupId: _groupId);
    } catch (e) {
      if (!mounted) return;
      _showChoreActionError(_l10n.choreFailedUndo);
    }
  }

  /// The first name the turn passes to next, or null when it is mine or
  /// unknown.
  String? _nextTurnFirstName(_Chore? chore) {
    if (chore == null || chore.nextTurnIsMine) return null;
    return _firstName(chore.nextTurnName);
  }

  Future<void> _skipChore(String id, String title, {String? reason}) async {
    if (_isMutating) return;
    _isMutating = true;
    try {
      final next = _nextTurnFirstName(
          _chores.firstWhereOrNull((c) => c.id == id && c.hasAssignee));
      final repo = await ref.read(choreRepositoryProvider.future);
      await repo.skipOfflineFirst(
        id,
        reason: reason != null && reason.isNotEmpty ? reason : null,
        groupId: _groupId,
      );
      if (!mounted) return;
      AppToast.undo(
        context,
        message: next != null
            ? _l10n.choreSkippedNextSnackbar(title, next)
            : _l10n.choreSkippedSnackbar(title),
        onUndo: () => _undoLastExecution(id),
      );
    } catch (e) {
      if (!mounted) return;
      _showChoreActionError(_l10n.choreFailedSkip);
    } finally {
      _isMutating = false;
    }
  }

  /// Adds the chore's [supplies] to a list the user picks, as ordinary queued
  /// list items: the same result as the server's add-supplies endpoint, but
  /// it works offline and the items show on the list at once. Each line says
  /// it is for chore [choreId] (plans/072 threads); one already there for
  /// nothing in particular becomes for it.
  Future<void> _addSuppliesToList(String choreId, List<String> supplies) async {
    if (_isMutating) return;
    _isMutating = true;
    try {
      final names = [
        for (final s in supplies)
          if (s.trim().isNotEmpty) s.trim(),
      ];
      if (names.isEmpty) return;
      final groups = await ref.read(cachedGroupsProvider.future);
      final groupId = resolveActiveGroupId(
        groups,
        ref.read(currentGroupIdProvider),
      );
      if (groupId == null) return;
      final listRepo = await ref.read(listRepositoryProvider.future);
      var lists = await listRepo.getListsByGroupOnce(groupId);
      if (lists.isEmpty) {
        // Lists never opened on this device: ask the server once.
        try {
          await listRepo.refreshLists(groupId);
          lists = await listRepo.getListsByGroupOnce(groupId);
        } catch (e, st) {
          reportSilentFailure(e, st);
        }
      }
      final shoppingLists = lists
          .where((l) =>
              !l.isArchived && (l.type == 'shopping' || l.type == 'general'))
          .toList();
      if (shoppingLists.isEmpty) {
        if (!mounted) return;
        _showChoreActionError(_l10n.choreCreateListFirst);
        return;
      }
      if (!mounted) return;
      final selectedList = await showAppDialog<String>(
        context: context,
        title: _l10n.choreAddSuppliesToList,
        body: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: shoppingLists.length,
            itemBuilder: (_, idx) {
              final list = shoppingLists[idx];
              return ListTile(
                title: Text(
                  list.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () =>
                    Navigator.of(context, rootNavigator: true).pop(list.id),
              );
            },
          ),
        ),
      );
      if (selectedList == null) return;
      // Adding the same chore's supplies twice must not double the list: a
      // supply still waiting to be bought is left alone, and one checked off
      // last time is put back.
      final existing = await listRepo.getItemsByListOnce(selectedList);
      final byName = <String, ListItem>{};
      for (final row in existing) {
        final key = normaliseText(row.name);
        final current = byName[key];
        if (current == null || (current.checked && !row.checked)) {
          byName[key] = row;
        }
      }
      final links = ref.read(canonicalLinkServiceProvider);
      final toCreate = <String>[];
      for (final name in names) {
        final row = byName[normaliseText(name)];
        final link = row?.forChoreId == null ? choreId : null;
        if (row == null) {
          toCreate.add(name);
        } else if (row.checked) {
          await listRepo.updateItemOfflineFirst(
            selectedList,
            row.id,
            UpdateListItemRequest(checked: false, forChoreId: link),
          );
        } else if (link != null) {
          await listRepo.updateItemOfflineFirst(
            selectedList,
            row.id,
            UpdateListItemRequest(forChoreId: link),
          );
        }
      }
      for (var i = 0; i < toCreate.length; i++) {
        String? canonicalItemId;
        try {
          await ref.read(grocerySeedProvider.future);
          // Linked like a typed item, so supplies feed restock and aisles.
          canonicalItemId =
              await links.resolveHighConfidence(toCreate[i], groupId);
        } catch (e, st) {
          reportSilentFailure(e, st);
        }
        await listRepo.createItemOfflineFirst(
          selectedList,
          CreateListItemRequest(
            name: toCreate[i],
            canonicalItemId: canonicalItemId,
            forChoreId: choreId,
          ),
          // One sync for the batch, after the last item.
          deferImmediateSync: i < toCreate.length - 1,
          addedBy: _myUserId,
        );
      }
      if (!mounted) return;
      AppToast.success(context, _l10n.choreSuppliesAdded);
    } catch (e) {
      if (!mounted) return;
      _showChoreActionError(_l10n.choreFailedAddSupplies);
    } finally {
      _isMutating = false;
    }
  }

  Future<void> _rescheduleTomorrow(String id, String title) async {
    if (_isMutating) return;
    _isMutating = true;
    try {
      final now = DateTime.now();
      // Same time on the next calendar day (24 hours drifts by one where
      // clocks change).
      final tomorrow =
          DateTime(now.year, now.month, now.day + 1, now.hour, now.minute);
      final repo = await ref.read(choreRepositoryProvider.future);
      await repo.rescheduleOfflineFirst(id, tomorrow, groupId: _groupId);
      // The row moves to tomorrow where the person is looking: no toast.
      if (mounted) MomentDirector.of(context).contact();
    } catch (e) {
      if (!mounted) return;
      _showChoreActionError(_l10n.choreFailedReschedule);
    } finally {
      _isMutating = false;
    }
  }

  /// Takes back the chore's last completion or skip. [announce] is the
  /// chore's title when nothing else on screen confirms it (the detail
  /// sheet's button); a toast's own Undo needs no second toast.
  Future<void> _undoLastExecution(String id, {String? announce}) async {
    if (_isMutating) return;
    _isMutating = true;
    try {
      final repo = await ref.read(choreRepositoryProvider.future);
      await repo.undoOfflineFirst(id, groupId: _groupId);
      if (announce != null && mounted) {
        AppToast.success(context, _l10n.choreUndoneSnackbar(announce));
      }
    } catch (e) {
      if (!mounted) return;
      _showChoreActionError(_l10n.choreFailedUndo);
    } finally {
      _isMutating = false;
    }
  }

  /// Runs once the detail sheet has already confirmed the delete with the
  /// user, so it closes the sheet and deletes without asking again. The row
  /// leaves at once; the delete itself is queued, so it works offline.
  Future<void> _deleteChore(String id, {String? name}) async {
    if (_isMutating) return;
    _isMutating = true;
    Navigator.of(context).pop();
    try {
      final gid = _groupId;
      if (gid == null) return;
      final repo = await ref.read(choreRepositoryProvider.future);
      await repo.deleteOfflineFirst(id, groupId: gid, name: name);
    } catch (e) {
      if (!mounted) return;
      _showChoreActionError(
          friendlyErrorMessage(e, AppLocalizations.of(context)!));
    } finally {
      _isMutating = false;
    }
  }

  void _showChoreActionError(String message) {
    AppToast.error(context, message);
  }

  /// Whether the queue shows only my chores: the saved choice, except that a
  /// "Me" with nothing open on it shows everyone's until the person picks.
  bool get _showMine =>
      _filterMe &&
      (_filterChosen || _chores.any((c) => c.isMine && !c.completed));

  List<_Chore> get _filteredChores {
    final zone = _zoneFilter;
    return _chores
        .where((c) => !_showMine || c.isMine)
        .where((c) => zone == null || c.category == zone)
        .toList();
  }

  void _setZoneFilter(String? zone) {
    if (zone == _zoneFilter) return;
    setState(() => _zoneFilter = zone);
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

  void _setFilterMe(bool value, {bool persist = true}) {
    setState(() => _filterMe = value);
    // An automatic widening (see _addChore) is a transient view change, not a
    // preference the user expressed.
    if (!persist) return;
    MomentDirector.of(context).touch();
    setState(() => _filterChosen = true);
    SharedPreferences.getInstance()
        .then((p) => p.setBool('chores_filter_me', value));
  }

  Map<String, List<_Chore>> _groupBySection(List<_Chore> chores) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = addDays(today, 1);
    final weekLater = addDays(today, 7);

    final result = <String, List<_Chore>>{
      'Overdue': [],
      'Today': [],
      'This week': [],
      'Later': [],
    };

    for (final chore in chores) {
      final due = DateTime(
        chore.dueDate.year,
        chore.dueDate.month,
        chore.dueDate.day,
      );
      if (due.isBefore(today)) {
        result['Overdue']!.add(chore);
      } else if (due.isBefore(tomorrow)) {
        result['Today']!.add(chore);
      } else if (due.isBefore(weekLater)) {
        result['This week']!.add(chore);
      } else {
        result['Later']!.add(chore);
      }
    }
    // Soonest first; the same day keeps the household's order.
    for (final section in result.values) {
      mergeSort(section,
          compare: (a, b) => DateUtils.dateOnly(a.dueDate)
              .compareTo(DateUtils.dateOnly(b.dueDate)));
    }

    return result;
  }

  static const List<String> _dueOrder = [
    'Overdue',
    'Today',
    'This week',
    'Later',
  ];

  String _sectionTitle(String key) {
    final l10n = AppLocalizations.of(context)!;
    switch (key) {
      case 'Overdue':
        return l10n.choreSectionOverdue;
      case 'Today':
        return l10n.choreSectionToday;
      case 'This week':
        return l10n.choreSectionThisWeek;
      case 'Later':
        return l10n.choreSectionLater;
      default:
        return key;
    }
  }

  /// Chores assigned to me that need doing now (overdue or due today). This is
  /// the "your turn" set the hero leads with.
  List<_Chore> _myTurnNow() {
    final now = DateTime.now();
    final tomorrow = addDays(now, 1);
    return _chores.where((c) {
      if (!c.isMine || c.completed) return false;
      final due = DateTime(c.dueDate.year, c.dueDate.month, c.dueDate.day);
      return due.isBefore(tomorrow);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    ref.listen(shellVisitedTabsProvider, (previous, next) {
      _activateTabIfNeeded();
    });
    // A household switch reloads this tab now only while it is the one on
    // screen; a hidden tab (the shell keeps it alive with tickers off)
    // reloads when it is shown again.
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible && _householdChangedWhileHidden) {
      _householdChangedWhileHidden = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadChores();
      });
    }
    // Leaving the tab puts "Your turns are yours again." away.
    if (!visible && _awayBackLine != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _awayBackLine = null);
      });
    }
    ref.listen<String?>(currentGroupIdProvider, (previous, next) {
      if (previous == next) return;
      if (visible) {
        _loadChores();
      } else {
        _householdChangedWhileHidden = true;
      }
    });

    final loadedZones = _activeZones();
    final zones = loadedZones ?? const <String>[];
    // A zone removed in settings while it was the active filter would leave
    // the list pinned to something no chip can clear any more.
    if (_zoneFilter != null &&
        loadedZones != null &&
        !zones.contains(_zoneFilter)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _setZoneFilter(null);
      });
    }
    final filtered = _filteredChores;
    final sections = _groupBySection(filtered);
    final groupId = _groupId;
    final suppliesIn = groupId == null || groupId.isEmpty
        ? const <String>{}
        : _watchSuppliesIn(groupId);
    final myActive = _chores.where((c) => c.isMine && !c.completed).length;
    final totalActive = _chores.where((c) => !c.completed).length;
    final myTurn = _myTurnNow();
    // The house verdict: overdue across *everyone*, never filtered by
    // Me/Everyone — this is the from-bed "what state is the flat in" read.
    final today = DateTime.now();
    final todayDay = DateTime(today.year, today.month, today.day);
    final houseOverdue = _chores.where((c) {
      if (c.completed) return false;
      final due = DateTime(c.dueDate.year, c.dueDate.month, c.dueDate.day);
      return due.isBefore(todayDay);
    }).length;
    final hasAny = _chores.isNotEmpty || _recentlyDone.isNotEmpty;

    final showHeader = _hasHousehold && !_isLoading && !_hasError && hasAny;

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

    // Size the pinned section header against the user's actual text scale so
    // larger accessibility font settings don't clip the label.
    final sectionHeaderHeight = MitlistSpacing.sm * 2 +
        MediaQuery.textScalerOf(context).scale(_labelMediumLineHeight);

    return Scaffold(
      appBar: MitlistAppBar.titleText(
        l10n.choreAppBarTitle,
        showHousehold: true,
        actions: [
          // Nothing to split or file before the first chore.
          if (_hasHousehold && _groupId != null && hasAny)
            PopupMenuButton<_ChoreMenuAction>(
              icon: const AppIcon(name: 'ellipsisVertical'),
              tooltip: l10n.commonOptions,
              onSelected: (action) {
                switch (action) {
                  case _ChoreMenuAction.starter:
                    _openStarter();
                  case _ChoreMenuAction.howItSplits:
                    _openLoadSheet();
                  case _ChoreMenuAction.away:
                    _setAway();
                  case _ChoreMenuAction.manageZones:
                    ChoreZonesSheet.show(context, groupId: _groupId!);
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: _ChoreMenuAction.starter,
                  child: Row(
                    children: [
                      AppIcon(
                          name: 'listBullet',
                          size: 18,
                          color: Theme.of(context).colorScheme.onSurface),
                      const SizedBox(width: MitlistSpacing.sm),
                      Flexible(
                        child: Text(
                          l10n.choreStarterOpen,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: _ChoreMenuAction.howItSplits,
                  child: Row(
                    children: [
                      AppIcon(
                          name: 'chartBar',
                          size: 18,
                          color: Theme.of(context).colorScheme.onSurface),
                      const SizedBox(width: MitlistSpacing.sm),
                      Text(l10n.choreHowItSplits),
                    ],
                  ),
                ),
                // Only on a server with away mode, and with someone to
                // pass turns to.
                if (_away != null && _memberNames.length > 1)
                  PopupMenuItem(
                    value: _ChoreMenuAction.away,
                    child: Row(
                      children: [
                        AppIcon(
                            name: 'calendarDays',
                            size: 18,
                            color: Theme.of(context).colorScheme.onSurface),
                        const SizedBox(width: MitlistSpacing.sm),
                        Flexible(
                          child: Text(
                            l10n.choreAwayMenu,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                PopupMenuItem(
                  value: _ChoreMenuAction.manageZones,
                  child: Row(
                    children: [
                      AppIcon(
                          name: 'squares2x2',
                          size: 18,
                          color: Theme.of(context).colorScheme.onSurface),
                      const SizedBox(width: MitlistSpacing.sm),
                      Text(l10n.choreManageZones),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
      // Only over a list: the empty states carry their own button, and
      // while loading or failed the screen does not know which one applies.
      floatingActionButton: !showHeader
          ? null
          : AppButton(
              size: AppButtonSize.lg,
              onPressed: _addChore,
              icon: const AppIcon(name: 'plus'),
              text: l10n.choreAddChore,
              tooltip: l10n.choreAddChore,
            ),
      body: ReInkHost(
        groupId: _groupId,
        feature: RippleFeature.chores,
        ready: !_isLoading,
        child: RefreshIndicator(
          color: Theme.of(context).colorScheme.primary,
          onRefresh: _onRefresh,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              if (_isLoading) ...[
                const SliverToBoxAdapter(child: _HeaderSkeleton()),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: MitlistSpacing.md,
                  ),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        return const Padding(
                          padding: EdgeInsets.only(bottom: MitlistSpacing.sm),
                          child: _ChoreSkeletonItem(),
                        );
                      },
                      childCount: 5,
                    ),
                  ),
                ),
              ] else if (_hasError) ...[
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: LoadErrorState(
                    title: l10n.loadErrorChores,
                    onRetry: () => _loadChores(),
                  ),
                ),
              ] else if (!_hasHousehold) ...[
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
                ),
              ] else if (!hasAny) ...[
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
                        description: showIntro ? null : l10n.choreNoChoresDesc,
                        // The common chores by room, ticked: a home set up in
                        // two taps. Writing one's own stays one tap away.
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
                SliverToBoxAdapter(
                  child: RippleLine(
                    groupId: _groupId,
                    feature: RippleFeature.chores,
                    ready: !_isLoading &&
                        _members.isNotEmpty &&
                        _awayReadFor == _groupId,
                    visible: visible,
                    wordsFor: (r) => _rippleWords(r, l10n),
                    onTold: (r) {
                      if (mounted) setState(() => _rippleShown = r);
                    },
                  ),
                ),
                if (_awayBackLine case final back? when _myAway == null)
                  SliverToBoxAdapter(child: _AwayLine(text: back))
                else if (_awayLine(l10n) case final away?
                    when away.mine || _rippleShown?.kind != RippleKind.away)
                  SliverToBoxAdapter(
                    child: _AwayLine(
                      text: away.text,
                      actionLabel: away.mine
                          ? (_myAway?.covers(DateTime.now()) ?? false)
                              ? l10n.choreAwayBack
                              : l10n.commonCancel
                          : null,
                      onAction: away.mine ? _endAway : null,
                    ),
                  ),
                if (_memberNames.length >= 2)
                  if (stayLine(
                    l10n: l10n,
                    members: _members,
                    myUserId: _myUserId,
                  )
                      case final leaving?)
                    SliverToBoxAdapter(child: _AwayLine(text: leaving)),
                if (_refreshFailed)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        MitlistSpacing.md,
                        MitlistSpacing.md,
                        MitlistSpacing.md,
                        0,
                      ),
                      child: _StaleNotice(
                        message: l10n.choreRefreshFailed,
                        retryLabel: l10n.commonRetry,
                        onRetry: _refreshQuietly,
                      ),
                    ),
                  ),
                if (showHeader)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        MitlistSpacing.md,
                        MitlistSpacing.md,
                        MitlistSpacing.md,
                        MitlistSpacing.sm,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _TurnHero(
                            myTurn: myTurn,
                            myActiveCount: myActive,
                            totalActiveCount: totalActive,
                            houseOverdueCount: houseOverdue,
                            onTap: _openLoadSheet,
                          ),
                          const SizedBox(height: MitlistSpacing.sm),
                          // Whose queue you're looking at — a view control, so
                          // it lives with the list rather than inside the
                          // status hero.
                          Wrap(
                            spacing: MitlistSpacing.sm,
                            runSpacing: MitlistSpacing.sm,
                            children: [
                              AppChip(
                                label: l10n.choreMeLabel(myActive),
                                selected: _showMine,
                                onSelected: (_) => _setFilterMe(true),
                              ),
                              AppChip(
                                label: l10n.choreEveryoneLabel(totalActive),
                                selected: !_showMine,
                                onSelected: (_) => _setFilterMe(false),
                              ),
                            ],
                          ),
                          // Where in the home. The household's zones are a
                          // second cut across whichever queue is showing, and
                          // the same chips the chore editor files under.
                          if (zones.isNotEmpty) ...[
                            const SizedBox(height: MitlistSpacing.sm),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              clipBehavior: Clip.none,
                              child: Row(
                                children: [
                                  AppChip(
                                    label: l10n.choreZoneAll,
                                    selected: _zoneFilter == null,
                                    onSelected: (_) => _setZoneFilter(null),
                                  ),
                                  for (final zone in zones) ...[
                                    const SizedBox(width: MitlistSpacing.sm),
                                    AppChip(
                                      label: zone,
                                      leading: const AppIcon(
                                          name: 'tagOutline', size: 14),
                                      selected: _zoneFilter == zone,
                                      onSelected: (_) => _setZoneFilter(
                                          _zoneFilter == zone ? null : zone),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                // Every turn of the week done (plan 072, Closed): one ink line
                // over the queue in the hand that finished it, one line.
                if (_weekClosing case final closing?)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: MitlistSpacing.md,
                      ),
                      child: Builder(builder: (context) {
                        final ink = _inkOf(closing.maker);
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
                if (filtered.isEmpty && _zoneFilter != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        MitlistSpacing.md,
                        MitlistSpacing.xl,
                        MitlistSpacing.md,
                        MitlistSpacing.md,
                      ),
                      child: AppEmptyState(
                        title: l10n.choreZoneEmpty(_zoneFilter!),
                        description: l10n.choreZoneEmptyDesc,
                        action: AppButton(
                          text: l10n.choreZoneShowAll,
                          variant: AppButtonVariant.outline,
                          onPressed: () => _setZoneFilter(null),
                        ),
                      ),
                    ),
                  )
                else if (filtered.isEmpty && _showMine)
                  // One line: the Everyone chip right above is the way out.
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: MitlistSpacing.md,
                        vertical: MitlistSpacing.lg,
                      ),
                      child: Row(
                        children: [
                          AppIcon(
                            name: 'checkCircle',
                            size: 20,
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: MitlistSpacing.sm),
                          Expanded(
                            child: Text(
                              l10n.choreNothingOnYou,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  for (final section in _dueOrder)
                    if (sections[section]!.isNotEmpty) ...[
                      SliverPersistentHeader(
                        pinned: true,
                        delegate: _StickyHeaderDelegate(
                          height: sectionHeaderHeight,
                          child: Container(
                            decoration: BoxDecoration(
                              color: Theme.of(context)
                                  .colorScheme
                                  .surfaceContainerLow,
                              border: Border(
                                bottom: BorderSide(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .outlineVariant,
                                ),
                              ),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: MitlistSpacing.md,
                              vertical: MitlistSpacing.sm,
                            ),
                            alignment: Alignment.centerLeft,
                            child: Text(
                              _sectionTitle(section),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .labelMedium
                                  ?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                            ),
                          ),
                        ),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: MitlistSpacing.md,
                        ),
                        sliver: SliverList(
                          delegate: SliverChildBuilderDelegate(
                            (context, index) {
                              final chore = sections[section]![index];
                              return ListEntrance(
                                index: index,
                                child: _ChoreRow(
                                  key: ValueKey('chore-${chore.id}'),
                                  chore: chore,
                                  inkOf: _inkOf,
                                  nextLine: _nextLineFor,
                                  onToggle: () => _toggleComplete(chore.id),
                                  onTap: () => _openChoreDetail(chore.id),
                                  onLongPress: () {
                                    MomentDirector.of(context).press();
                                    _editChore(chore.id);
                                  },
                                  onRelease: () => _releaseHeld(chore.id),
                                  arrivalName: chore.arriving
                                      ? _firstName(_memberNames[chore.doneBy])
                                      : null,
                                  suppliesIn: suppliesIn.contains(chore.id),
                                ),
                              );
                            },
                            childCount: sections[section]!.length,
                          ),
                        ),
                      ),
                    ],
                // How the work splits, said in one line where the chores are
                // (it used to live only behind the options menu). Shown once
                // someone else lives here and something has been done.
                if (_splitLine(l10n) case final split?)
                  SliverToBoxAdapter(
                    child: _SplitLine(text: split, onTap: _openLoadSheet),
                  ),
                // The accountability ledger: who did what in the last 48h, and
                // when each chore comes back around. Deliberately unfiltered by
                // Me/Everyone — checking on the household is its whole point.
                if (_recentlyDone.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(top: MitlistSpacing.sm),
                      child: _DoneRecentlyHeader(
                        count: _recentlyDone.length,
                        expanded: _doneSectionExpanded,
                        onToggle: () {
                          MomentDirector.of(context).touch();
                          setState(() =>
                              _doneSectionExpanded = !_doneSectionExpanded);
                        },
                      ),
                    ),
                  ),
                  if (_doneSectionExpanded)
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(
                        MitlistSpacing.md,
                        MitlistSpacing.sm,
                        MitlistSpacing.md,
                        0,
                      ),
                      sliver: SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (context, index) {
                            final entry = _recentlyDone[index];
                            final row = _DoneEntryRow(
                              entry: entry,
                              onTap: () => _openChoreDetail(entry.choreId),
                            );
                            // The just-completed chore lands visibly — the other
                            // half of the queue card's settle-out.
                            if (entry.choreId == _justLandedChoreId) {
                              return _LedgerLanding(
                                key: ValueKey('landed-${entry.choreId}'),
                                child: row,
                              );
                            }
                            return row;
                          },
                          childCount: _recentlyDone.length,
                        ),
                      ),
                    ),
                ],
              ],
              SliverToBoxAdapter(
                child: SizedBox(height: MitlistSpacing.fabClearanceOf(context)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StickyHeaderDelegate extends SliverPersistentHeaderDelegate {
  final Widget child;
  final double height;

  _StickyHeaderDelegate({required this.child, required this.height});

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    // The child provides its own opaque background and divider, so no wrapping
    // surface is needed here.
    return child;
  }

  @override
  bool shouldRebuild(covariant _StickyHeaderDelegate oldDelegate) {
    return oldDelegate.child != child || oldDelegate.height != height;
  }
}

class _Chore {
  final String id;
  final String? assignmentId;
  final String title;
  final String assigneeInitials;
  final String? assigneeName;

  /// False for `no-assignment` chores — rendered as "Up for grabs" rather
  /// than a "?" avatar.
  final bool hasAssignee;

  /// Nobody's turn on purpose. A chore that goes round and has not reached
  /// the server yet has nobody only until the server says who starts: the
  /// row leaves that out rather than offer it to everyone for a moment.
  bool get isUpForGrabs =>
      !hasAssignee &&
      !(id.startsWith('local-') &&
          schedule != null &&
          schedule!.assignmentType != 'no-assignment');
  final DateTime dueDate;
  final String frequency;
  final int periodInterval;

  /// The chore as the server has it, for its schedule (interval, weekdays,
  /// start date); null for a ledger row opened on its own.
  final Chore? schedule;

  /// The open turn's own due day, when it has one: done early, the next
  /// turn counts from it.
  final DateTime? turnDue;

  /// Whether a turn of it was ever finished (done or skipped): the one
  /// "Undo last round" would take back.
  final bool hasPastTurn;
  final String? category;
  final bool isMine;
  bool completed;
  final List<String> supplies;

  /// Display name of who the turn passes to next, when the rotation is
  /// deterministic — the wheel's "whose turn is coming" read, as a label.
  final String? nextTurnName;
  final bool nextTurnIsMine;

  /// Whose turn it is and whose comes next, for their inks.
  final String? assigneeId;
  final String? nextTurnUserId;

  /// The reader's turn came from [handedFromName], who is away until
  /// [awayEndsOn] (plan 072, thread 6); null for any other turn.
  final String? handedFromName;
  final DateTime? awayEndsOn;

  /// Who marked it done while it is held on screen (plan 072), and whether
  /// that was a housemate arriving.
  String? doneBy;
  bool arriving = false;

  /// Comes back after it is done, so finishing it passes a turn on.
  bool get recurs => frequency != 'none' && frequency != 'adaptive';

  /// "Sam's away, this one's yours till Thursday.": the weekday within the
  /// week ahead, else the date. Null for a turn not passed on for time away.
  String? handedLine(AppLocalizations l10n) {
    final name = handedFromName;
    final until = awayEndsOn;
    if (name == null || until == null) return null;
    final ahead = DateUtils.dateOnly(until)
        .difference(DateUtils.dateOnly(DateTime.now()));
    return ahead.inDays < 7
        ? l10n.momentAwayHandedDay(
            name, DateFormat.EEEE(l10n.localeName).format(until))
        : l10n.momentAwayHandedDate(
            name, DateFormat.MMMd(l10n.localeName).format(until));
  }

  _Chore({
    required this.id,
    this.assignmentId,
    required this.title,
    required this.assigneeInitials,
    this.assigneeName,
    this.hasAssignee = true,
    required this.dueDate,
    this.frequency = 'none',
    this.periodInterval = 1,
    this.schedule,
    this.turnDue,
    this.hasPastTurn = true,
    this.category,
    this.isMine = true,
    this.completed = false,
    this.supplies = const [],
    this.nextTurnName,
    this.nextTurnIsMine = false,
    this.assigneeId,
    this.nextTurnUserId,
    this.handedFromName,
    this.awayEndsOn,
  });

  /// Short label for whose turn it is: "Your turn", "Sam's turn", or null when
  /// unassigned.
  String? turnLabel(AppLocalizations l10n) {
    if (!hasAssignee) return null;
    if (isMine) return l10n.choreYourTurn;
    final name = assigneeName;
    if (name != null && name.isNotEmpty) return l10n.choreSomeonesTurn(name);
    return null;
  }
}

/// One row of the "Done recently" ledger: which occurrence got done, by whom,
/// when, and (once the server has rotated) whose turn comes next.
class _DoneEntry {
  final String choreId;
  final String title;
  final DateTime completedAt;
  final String byUserId;

  /// Display name of who did it; null with [byIsMe] true renders as "You".
  final String? byLabel;
  final bool byIsMe;
  final DateTime? nextDueDate;
  final String? nextTurnName;
  final bool nextTurnIsMine;

  /// First name of whose turn it was, when someone else did it for them.
  final String? coveredForName;

  /// The turn was the reader's and a housemate did it.
  final bool coveredForIsMe;

  /// Kept only on optimistic entries so Undo can put the exact queue row back.
  final _Chore? restoreChore;

  const _DoneEntry({
    required this.choreId,
    required this.title,
    required this.completedAt,
    required this.byUserId,
    required this.byLabel,
    required this.byIsMe,
    required this.nextDueDate,
    required this.nextTurnName,
    required this.nextTurnIsMine,
    this.coveredForName,
    this.coveredForIsMe = false,
    this.restoreChore,
  });
}

/// The people-first hero: leads with what's on *you* right now, and how much
/// of the household's open load you're carrying. Pure status — the
/// Me/Everyone view toggle lives with the list it filters.
class _TurnHero extends StatelessWidget {
  final List<_Chore> myTurn;
  final int myActiveCount;
  final int totalActiveCount;

  /// Overdue across the whole household, unfiltered: a line only when
  /// something is, since a quiet house needs no announcement.
  final int houseOverdueCount;

  /// Opens how the chores split between housemates.
  final VoidCallback onTap;

  const _TurnHero({
    required this.myTurn,
    required this.myActiveCount,
    required this.totalActiveCount,
    required this.houseOverdueCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final caughtUp = myTurn.isEmpty;

    final dueNowCount = myTurn.length;
    final shareLabel = totalActiveCount == 0
        ? l10n.choreNothingShare
        : l10n.choreCarryingShare(myActiveCount, totalActiveCount);
    final houseVerdict = houseOverdueCount > 0
        ? l10n.choreHouseOverdue(houseOverdueCount)
        : null;

    return Semantics(
      label: [
        caughtUp
            ? l10n.choreAllCaughtUp
            : '${dueNowCount == 1 ? l10n.choreHeroDescSingular(dueNowCount) : l10n.choreHeroDescPlural(dueNowCount)} $shareLabel',
        if (houseVerdict != null) houseVerdict,
      ].join(', '),
      child: AppCard(
        variant: caughtUp ? AppCardVariant.outlined : AppCardVariant.filled,
        tint: caughtUp ? AppCardTint.neutral : AppCardTint.primary,
        padding: AppCardPadding.md,
        interactive: true,
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: MitlistSpacing.space0_5),
                  child: AppIcon(
                    name: caughtUp ? 'checkCircle' : 'cleaningServices',
                    size: 24,
                    color: caughtUp
                        ? colorScheme.tertiary
                        : MitlistTones.of(context).primaryText,
                  ),
                ),
                const SizedBox(width: MitlistSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        caughtUp ? l10n.choreYoureClear : l10n.choreYourTurn,
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: MitlistSpacing.xs),
                      Text(
                        caughtUp
                            ? shareLabel
                            : '${dueNowCount == 1 ? l10n.choreHeroDescSingular(dueNowCount) : l10n.choreHeroDescPlural(dueNowCount)} $shareLabel.',
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      // The house verdict, only when the flat is behind:
                      // distinct from *my* verdict above.
                      if (houseVerdict != null) ...[
                        const SizedBox(height: MitlistSpacing.xs),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              color: colorScheme.error,
                            ),
                            const SizedBox(width: MitlistSpacing.space1),
                            Flexible(
                              child: Text(
                                houseVerdict,
                                style: MitlistTypography.labelXSmall(
                                  color: colorScheme.error,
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
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Quiet, dismissible-by-success notice shown when a background refresh fails
/// but cached chores are still on screen, so the user knows the list may be
/// stale and can retry without a full reload.
class _StaleNotice extends StatelessWidget {
  final String message;
  final String retryLabel;
  final VoidCallback onRetry;

  const _StaleNotice({
    required this.message,
    required this.retryLabel,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      decoration: BoxDecoration(
        color: colorScheme.secondaryContainer,
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      padding: const EdgeInsets.fromLTRB(
        MitlistSpacing.md,
        MitlistSpacing.sm,
        MitlistSpacing.sm,
        MitlistSpacing.sm,
      ),
      child: Row(
        children: [
          AppIcon(
            name: 'arrowPath',
            size: 16,
            color: colorScheme.onSecondaryContainer,
          ),
          const SizedBox(width: MitlistSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSecondaryContainer,
              ),
            ),
          ),
          const SizedBox(width: MitlistSpacing.sm),
          AppButton(
            text: retryLabel,
            size: AppButtonSize.sm,
            variant: AppButtonVariant.ghost,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}

class _HeaderSkeleton extends StatelessWidget {
  const _HeaderSkeleton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MitlistSpacing.md,
        MitlistSpacing.md,
        MitlistSpacing.md,
        MitlistSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) => AppSkeleton(
              width: constraints.maxWidth,
              height: MitlistSpacing.space20,
              borderRadius: AppSkeletonRadius.sm,
            ),
          ),
          const SizedBox(height: MitlistSpacing.sm),
          LayoutBuilder(
            builder: (context, constraints) => AppSkeleton(
              width: constraints.maxWidth,
              height: MitlistSpacing.space16,
              borderRadius: AppSkeletonRadius.sm,
            ),
          ),
          const SizedBox(height: MitlistSpacing.md),
          Row(
            children: [
              AppSkeleton(
                width: MitlistSpacing.space12,
                height: MitlistSpacing.space11,
                borderRadius: AppSkeletonRadius.sm,
              ),
              const SizedBox(width: MitlistSpacing.sm),
              AppSkeleton(
                width: MitlistSpacing.space20,
                height: MitlistSpacing.space11,
                borderRadius: AppSkeletonRadius.sm,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Collapsible header for the "Done recently" ledger — same grammar as the
/// lists' "Checked off" section, with a live count odometer.
class _SplitLine extends StatelessWidget {
  const _SplitLine({required this.text, required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: MitlistSpacing.md,
              vertical: MitlistSpacing.sm,
            ),
            child: Row(
              children: [
                AppIcon(
                  name: 'chartBar',
                  size: 18,
                  color: colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: MitlistSpacing.sm),
                Expanded(
                  child: Text(
                    text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                ),
                AppIcon(
                  name: 'chevronRight',
                  size: 16,
                  color: colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Who is away, said quietly above the chores: your own time away with a
/// way to end it, or the housemates away today.
class _AwayLine extends StatelessWidget {
  const _AwayLine({required this.text, this.actionLabel, this.onAction});

  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          MitlistSpacing.md,
          MitlistSpacing.sm,
          MitlistSpacing.sm,
          0,
        ),
        child: Row(
          children: [
            AppIcon(
              name: 'calendarDays',
              size: 18,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: MitlistSpacing.sm),
            Expanded(
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ),
            if (actionLabel case final label?)
              AppButton(
                text: label,
                variant: AppButtonVariant.ghost,
                color: AppButtonColor.neutral,
                size: AppButtonSize.sm,
                onPressed: onAction,
              ),
          ],
        ),
      ),
    );
  }
}

class _DoneRecentlyHeader extends StatelessWidget {
  final int count;
  final bool expanded;
  final VoidCallback onToggle;

  const _DoneRecentlyHeader({
    required this.count,
    required this.expanded,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final headerStyle = textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w700,
        ) ??
        const TextStyle(fontWeight: FontWeight.w700);
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: InkWell(
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: MitlistSpacing.md,
            vertical: MitlistSpacing.sm,
          ),
          child: Row(
            children: [
              Text(l10n.choreDoneRecently, style: headerStyle),
              const SizedBox(width: MitlistSpacing.sm),
              MitlistOdometer(value: count, textStyle: headerStyle),
              const Spacer(),
              AppIcon(
                name: expanded ? 'chevronUp' : 'chevronDown',
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One ledger row: `chore — who · when`, with the next turn on the right
/// once the server has rotated it. This is how a household checks that the
/// other person actually did their thing.
class _DoneEntryRow extends StatelessWidget {
  final _DoneEntry entry;
  final VoidCallback onTap;

  const _DoneEntryRow({required this.entry, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final who = entry.byIsMe
        ? l10n.choreLedgerYou
        : (entry.byLabel ?? l10n.choreLedgerSomeone);
    final when = choreLedgerWhen(l10n, entry.completedAt);
    final doneBy = entry.coveredForIsMe && !entry.byIsMe
        ? l10n.choreLedgerDoneForYou(who, when)
        : entry.coveredForName != null
            ? l10n.choreLedgerDoneFor(who, entry.coveredForName!, when)
            : l10n.choreLedgerDoneBy(who, when);

    final String? nextTurn;
    if (entry.nextTurnIsMine) {
      nextTurn = l10n.choreYourTurn;
    } else if (entry.nextTurnName != null && entry.nextTurnName!.isNotEmpty) {
      nextTurn = l10n.choreSomeonesTurn(entry.nextTurnName!);
    } else {
      nextTurn = null;
    }

    return Semantics(
      button: true,
      label: [
        entry.title,
        doneBy,
        if (entry.nextDueDate != null)
          l10n.choreBackOnDate(_formatDate(entry.nextDueDate!)),
        if (nextTurn != null) nextTurn,
      ].join(', '),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
          child: Row(
            children: [
              AppIcon(
                name: 'checkCircle',
                size: 18,
                color: colorScheme.tertiary,
              ),
              const SizedBox(width: MitlistSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodyMedium,
                    ),
                    const SizedBox(height: MitlistSpacing.space0_5),
                    Text(
                      doneBy,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MitlistTypography.labelXSmall(
                        color: colorScheme.onSurfaceVariant,
                      ).copyWith(
                        fontWeight:
                            entry.byIsMe ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              if (entry.nextDueDate != null) ...[
                const SizedBox(width: MitlistSpacing.sm),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      l10n.choreBackOnDate(_formatDate(entry.nextDueDate!)),
                      style: MitlistTypography.labelXSmall(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (nextTurn != null) ...[
                      const SizedBox(height: MitlistSpacing.space0_5),
                      Text(
                        nextTurn,
                        style: MitlistTypography.labelXSmall(
                          color: entry.nextTurnIsMine
                              ? MitlistTones.of(context).primaryText
                              : colorScheme.onSurfaceVariant,
                        ).copyWith(
                          fontWeight: entry.nextTurnIsMine
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Entrance for a chore that just settled into the "Done recently" ledger:
/// the row grows in and a brief highlight fades out, so completion reads as a
/// visible state change — the card moves *somewhere* — rather than a vanish.
class _LedgerLanding extends StatelessWidget {
  const _LedgerLanding({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final highlight = Theme.of(context).colorScheme.tertiaryContainer;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: MitlistAnimations.slow,
      curve: MitlistAnimations.easeEnter,
      child: child,
      builder: (context, t, child) {
        // Grow over the first half; let the highlight linger, fading over the
        // whole run so the eye can find where the chore landed.
        final grow = (t * 2).clamp(0.0, 1.0);
        return ClipRect(
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: grow,
            child: ColoredBox(
              color: highlight.withValues(alpha: (1.0 - t) * 0.7),
              child: Opacity(opacity: grow, child: child),
            ),
          ),
        );
      },
    );
  }
}

/// One queue row and its Done moment (plan 072): a tap stamps the turn in
/// the person's ink (the haptic plays as the pen lifts), the next person's
/// colour and "Next: Mira, Thursday" slide into the row's line, and after a
/// moment the row settles out into the ledger ([onRelease]). A housemate's
/// turn arriving done draws in their ink with their first name for a
/// moment. Only this row redraws while it plays.
class _ChoreRow extends StatefulWidget {
  const _ChoreRow({
    super.key,
    required this.chore,
    required this.inkOf,
    required this.nextLine,
    required this.onToggle,
    required this.onTap,
    required this.onRelease,
    this.onLongPress,
    this.arrivalName,
    this.suppliesIn = false,
  });

  /// Every supply line on the lists is ticked (plan 072, thread 5).
  final bool suppliesIn;

  final _Chore chore;
  final LineInk Function(String? userId) inkOf;
  final ({String text, Color? ink})? Function(_Chore chore) nextLine;
  final VoidCallback onToggle;
  final VoidCallback onTap;
  final VoidCallback onRelease;
  final VoidCallback? onLongPress;

  /// The housemate's first name while their done turn arrives.
  final String? arrivalName;

  @override
  State<_ChoreRow> createState() => _ChoreRowState();
}

class _ChoreRowState extends State<_ChoreRow> with TickerProviderStateMixin {
  ({String text, Color? ink})? _next;
  SpringMotion? _reveal;
  Timer? _hold;
  bool _leaving = false;
  late bool _done;

  @override
  void initState() {
    super.initState();
    _done = widget.chore.completed;
  }

  void _toggle() {
    widget.onToggle();
    // The parent marks it done without rebuilding the screen: this row
    // draws the stroke.
    if (widget.chore.completed != _done) {
      setState(() => _done = widget.chore.completed);
    }
  }

  @override
  void didUpdateWidget(_ChoreRow old) {
    super.didUpdateWidget(old);
    final done = widget.chore.completed;
    if (done == _done) return;
    _done = done;
    // Undone (Undo, a failed write): the moment runs back.
    if (!done) _reset();
  }

  void _reset() {
    _hold?.cancel();
    _hold = null;
    _reveal?.dispose();
    _reveal = null;
    _next = null;
    _leaving = false;
  }

  /// The pen lifted: the contact frame. Then the next turn, then away.
  void _lifted() {
    final chore = widget.chore;
    if (!mounted || !chore.completed || _leaving || _hold != null) return;
    if (!MitlistAnimations.enabled(context)) {
      _leave();
      return;
    }
    final next = chore.arriving ? null : widget.nextLine(chore);
    if (next != null) {
      setState(() {
        _next = next;
        _reveal = SpringMotion(vsync: this, spring: MitlistSprings.settle)
          ..to(1);
      });
    }
    _hold = Timer(
      chore.arriving || next != null
          ? MitlistAnimations.inkArrivalName
          : MitlistAnimations.medium,
      _leave,
    );
  }

  void _leave() {
    _hold = null;
    if (!mounted || !widget.chore.completed) return;
    setState(() => _leaving = true);
  }

  @override
  void dispose() {
    _hold?.cancel();
    _reveal?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chore = widget.chore;
    final ink = widget.inkOf(chore.doneBy);
    Widget row = _ChoreItem(
      chore: chore,
      ink: LineInk(
        hand: ink.hand,
        ink: ink.ink,
        own: !chore.arriving,
      ),
      next: _next,
      reveal: _reveal,
      onLifted: _lifted,
      onToggle: _toggle,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      suppliesIn: widget.suppliesIn,
    );
    final name = widget.arrivalName;
    if (chore.arriving && chore.completed && name != null) {
      row = InkArrival(
        name: name,
        ink: ink.ink,
        show: true,
        announcement:
            AppLocalizations.of(context)!.momentChoreDoneBy(chore.title, name),
        child: row,
      );
    }
    return SettleCollapse(
      collapsed: _leaving,
      onCollapsed: widget.onRelease,
      child: row,
    );
  }
}

class _ChoreItem extends StatelessWidget {
  final _Chore chore;
  final VoidCallback onToggle;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// Whose hand and ink the stamp is drawn in.
  final LineInk ink;

  /// The next turn, sliding into the line once the stamp has lifted.
  final ({String text, Color? ink})? next;
  final ValueListenable<double>? reveal;
  final VoidCallback? onLifted;

  const _ChoreItem({
    required this.chore,
    required this.onToggle,
    required this.onTap,
    required this.ink,
    this.onLongPress,
    this.next,
    this.reveal,
    this.onLifted,
    this.suppliesIn = false,
  });

  /// Every supply line on the lists is ticked: the row says so in place of
  /// the supplies count (plan 072, thread 5).
  final bool suppliesIn;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final isComplete = chore.completed;
    final turnLabel = chore.turnLabel(l10n);

    // A linear screen-reader pass doesn't get the visual cues (section header,
    // turn pill, supplies icon, due-date column), so fold them into the row's
    // accessible name. Order: what it is, its state, whose turn, when it's due.
    final zone = (chore.category ?? '').isEmpty ? null : chore.category;
    // Why this turn is the reader's (plan 072, thread 6).
    final handedLine = isComplete ? null : chore.handedLine(l10n);
    final suppliesLabel = chore.supplies.isEmpty
        ? null
        : suppliesIn && !isComplete
            ? l10n.momentSuppliesIn
            : (chore.supplies.length == 1
                ? l10n.choreSupplySingular(chore.supplies.length)
                : l10n.choreSupplyPlural(chore.supplies.length));
    final semanticLabel = <String>[
      chore.title,
      if (isComplete) l10n.choreStatusDone,
      if (turnLabel != null && !isComplete) turnLabel,
      if (chore.nextTurnName != null && !isComplete)
        l10n.choreNextInRotation(chore.nextTurnName!),
      if (chore.isUpForGrabs && !isComplete) l10n.choreUpForGrabs,
      choreRhythmLabel(l10n, chore.frequency, chore.periodInterval),
      if (zone != null) zone,
      if (suppliesLabel != null) suppliesLabel,
      _dueWords(l10n, chore.dueDate),
      if (handedLine != null) handedLine,
    ].join(', ');

    // One line under the name: whose turn (first name inside a household),
    // when it's due, and supplies when there are any. Frequency, next up and
    // zone live in the detail sheet (plans/051 finding 6).
    final today = DateUtils.dateOnly(DateTime.now());
    final overdue =
        !isComplete && DateUtils.dateOnly(chore.dueDate).isBefore(today);
    final dueToday = DateUtils.dateOnly(chore.dueDate) == today;
    final who = !chore.hasAssignee
        ? (chore.isUpForGrabs ? l10n.choreUpForGrabs : null)
        : chore.isMine
            ? l10n.activityYou
            : _firstName(chore.assigneeName) ?? l10n.choreLedgerSomeone;
    final rowLine = [
      if (!isComplete && who != null) who,
      _dueWords(l10n, chore.dueDate),
      if (suppliesLabel != null) suppliesLabel,
    ].join(' · ');

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colorScheme.outlineVariant)),
      ),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Semantics(
          button: true,
          label: semanticLabel,
          onLongPressHint: onLongPress != null ? l10n.choreEditTitle : null,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              InkCheck(
                value: isComplete,
                onChanged: (_) => onToggle(),
                hand: ink.hand,
                ink: ink.ink,
                own: ink.own,
                onLifted: onLifted,
                semanticLabelOn: l10n.choreMarkNotDone(chore.title),
                semanticLabelOff: l10n.choreMarkDone(chore.title),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: MitlistSpacing.sm,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkStrikeText(
                        text: chore.title,
                        struck: isComplete,
                        style: Theme.of(context).textTheme.bodyMedium,
                        hand: ink.hand,
                        ink: ink.ink,
                        delay: InkStroke.strokeTime(ink.speed) * 0.55,
                      ),
                      const SizedBox(height: MitlistSpacing.space1),
                      _nextSlot(
                        context,
                        Text(
                          rowLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          // Colour means "act now": red when overdue, the
                          // accent only when due today. Mine reads bold, not
                          // orange.
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(
                                color: overdue
                                    ? colorScheme.error
                                    : dueToday && !isComplete
                                        ? MitlistTones.of(context).primaryText
                                        : colorScheme.onSurfaceVariant,
                                fontWeight:
                                    overdue || (chore.isMine && !isComplete)
                                        ? FontWeight.w600
                                        : null,
                              ),
                        ),
                      ),
                      if (handedLine != null)
                        Padding(
                          padding: const EdgeInsets.only(
                            top: MitlistSpacing.space1,
                          ),
                          child: Text(
                            handedLine,
                            key: ValueKey('chore-handed-${chore.id}'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(
                  left: MitlistSpacing.sm,
                  right: MitlistSpacing.xs,
                ),
                child: ChoreIcon(name: chore.title, zone: chore.category),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

extension on _ChoreItem {
  /// The row's line, and once a done turn's stamp has lifted, the next turn
  /// sliding into it on the settle spring: the next person's colour, then
  /// the words. Paint only: the line keeps its place and size.
  Widget _nextSlot(BuildContext context, Widget line) {
    final next = this.next;
    final reveal = this.reveal;
    if (next == null || reveal == null) return line;
    final scheme = Theme.of(context).colorScheme;
    final colour = next.ink;
    final incoming = Row(
      children: [
        if (colour != null) ...[
          SizedBox.square(
            dimension: MitlistSpacing.sm,
            child: DecoratedBox(
              decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
            ),
          ),
          const SizedBox(width: MitlistSpacing.xs),
        ],
        Flexible(
          child: Text(
            next.text,
            key: const ValueKey('chore-next-line'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
    // The slot spans the row, so the incoming line is not cut to the width
    // of the one it replaces.
    return Stack(
      children: [
        AnimatedBuilder(
          animation: reveal,
          builder: (context, child) => Opacity(
            opacity: (1 - reveal.value).clamp(0.0, 1.0),
            child: child,
          ),
          child: SizedBox(width: double.infinity, child: line),
        ),
        Positioned.fill(
          child: AnimatedBuilder(
            animation: reveal,
            builder: (context, child) {
              final t = reveal.value.clamp(0.0, 1.0);
              return Transform.translate(
                offset: Offset(0, (1 - t) * MitlistSpacing.sm),
                child: Opacity(opacity: t, child: child),
              );
            },
            child: incoming,
          ),
        ),
      ],
    );
  }
}

class _ChoreSkeletonItem extends StatelessWidget {
  const _ChoreSkeletonItem();

  @override
  Widget build(BuildContext context) {
    return AppCard(
      variant: AppCardVariant.outlined,
      padding: AppCardPadding.sm,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const AppSkeleton(
            width: MitlistSpacing.space6,
            height: MitlistSpacing.space6,
          ),
          const SizedBox(width: MitlistSpacing.sm),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return AppSkeleton(
                  width: constraints.maxWidth,
                  height: MitlistSpacing.space4,
                );
              },
            ),
          ),
          const SizedBox(width: MitlistSpacing.sm),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppSkeleton(
                width: MitlistSpacing.space6,
                height: MitlistSpacing.space6,
                borderRadius: AppSkeletonRadius.sm,
              ),
              const SizedBox(height: MitlistSpacing.space1),
              AppSkeleton(
                width: MitlistSpacing.space8,
                height: MitlistSpacing.space3,
              ),
            ],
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

String _formatDate(DateTime date) {
  return DateFormat.MMMd().format(date);
}

/// The day a turn comes back, as said inside a line: "today", "tomorrow",
/// the weekday within the week ahead, else the short date.
String _dayWords(AppLocalizations l10n, DateTime date) {
  final today = DateUtils.dateOnly(DateTime.now());
  final day = DateUtils.dateOnly(date);
  final ahead = day.difference(today).inDays;
  if (ahead <= 0) return l10n.momentDayToday;
  if (ahead == 1) return l10n.momentDayTomorrow;
  if (ahead < 7) return DateFormat.EEEE(l10n.localeName).format(date);
  return DateFormat.MMMd(l10n.localeName).format(date);
}

/// When a row's turn is due: the day in words, a past one by its date.
String _dueWords(AppLocalizations l10n, DateTime due) =>
    DateUtils.dateOnly(due).isBefore(DateUtils.dateOnly(DateTime.now()))
        ? _formatDate(due)
        : _dayWords(l10n, due);

String _initialsFor(String? userId, Map<String, String> names) {
  if (userId == null || userId.isEmpty) return '?';
  final name = names[userId];
  if (name != null && name.isNotEmpty) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.length >= 2) {
      return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
    }
    return name[0].toUpperCase();
  }
  // Fall back to first alphabetic character in the userId.
  for (final c in userId.split('')) {
    if (RegExp(r'[a-zA-Z]').hasMatch(c)) return c.toUpperCase();
  }
  return '?';
}

/// The next turn's day by the chore's own rule; today for a chore with no
/// schedule.
DateTime _nextDue(DateTime now, Chore? schedule, {DateTime? turnDue}) =>
    (schedule == null ? null : nextChoreDue(now, schedule, turnDue: turnDue)) ??
    DateTime(now.year, now.month, now.day);
