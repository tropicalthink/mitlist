import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent, ScrollDirection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../moments/line_ink.dart';
import '../../moments/moment_director.dart';
import '../../moments/pieces/ink_marker.dart';
import '../../models/calendar_models.dart';
import '../../models/meal_plan_models.dart';
import '../../models/group_models.dart';
import '../../providers/calendar_provider.dart';
import '../../providers/external_calendar_provider.dart';
import '../../providers/list_provider.dart' show sseServiceProvider;
import '../../providers/presence_provider.dart' show boardMembersProvider;
import '../../services/sse_service.dart';
import '../../utils/loaded_prefs.dart';
import '../../utils/calendar_days.dart';
import '../../utils/household_availability.dart';
import '../../utils/member_names.dart' show badgeLetters;
import '../../providers/chore_provider.dart';
import '../../providers/finance_provider.dart' show financeServiceProviderAsync;
import '../../providers/group_provider.dart';
import '../../router.dart' show currentGroupIdProvider;
import '../../services/group_id_validator.dart';
import '../../theme/animations.dart';
import '../../theme/colors.dart';
import '../../theme/spacing.dart';
import '../../theme/typography.dart';
import '../../theme/theme.dart';
import '../../l10n/app_localizations.dart';
import '../../utils/active_group_context.dart';
import '../../utils/format_currency.dart';
import '../../utils/friendly_error.dart';
import '../../widgets/member_badge.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_tap.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/load_error_state.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/mitlist_app_bar.dart';
import '../../sheets/expense_creation_sheet.dart';
import '../money/receipt_scan.dart';
import '../../sheets/chore_creation_sheet.dart';
import '../../sheets/chore_turn_sheet.dart';
import '../../utils/chore_turn.dart';
import '../../utils/chore_words.dart';
import '../../sheets/create_household_sheet.dart';

import '../../widgets/app_toast.dart';
import '../../widgets/calendar_tour.dart';
import '../../widgets/tab_intro_line.dart';
import '../../widgets/member_search.dart' show isBigHousehold;
import '../../services/calendar_tour.dart' show calendarTourProvider;
import '../../widgets/money_text.dart';
import '../../moments/pieces/ink_ring.dart';
import '../../moments/pieces/marked_words.dart';
import '../../moments/re_ink_host.dart';
import '../../providers/ripple_provider.dart';
import '../../utils/calendar_window.dart';
import '../../utils/ripples.dart';
import '../../widgets/app_refresh.dart';

/// Single source of truth for how each event type is drawn (icon + accent).
/// Shared by the month dots, the agenda rows, and the week-view event rows so
/// the three never drift apart.
({IconData icon, Color color}) _eventVisual(
    BuildContext context, CalendarEventType type) {
  final cs = Theme.of(context).colorScheme;
  return switch (type) {
    CalendarEventType.mealPlan => (
        icon: Icons.restaurant,
        color: MitlistTones.of(context).primaryText
      ),
    CalendarEventType.chore => (
        icon: Icons.cleaning_services,
        color: cs.secondary
      ),
    CalendarEventType.recurringExpense => (
        icon: Icons.repeat,
        color: cs.tertiary
      ),
    CalendarEventType.expense => (
        icon: Icons.receipt_outlined,
        color: cs.secondary
      ),
    CalendarEventType.pinwallReminder => (
        icon: Icons.push_pin_outlined,
        color: cs.error
      ),
    CalendarEventType.listReminder => (
        icon: Icons.notifications_active_outlined,
        color: cs.error
      ),
    CalendarEventType.externalEvent => (
        icon: Icons.event_available_outlined,
        color: cs.tertiary
      ),
  };
}

/// The title an event shows: as the server wrote it, except leftovers and
/// eating out, which say what they are in the reader's language.
String _eventTitle(CalendarEvent event, AppLocalizations l10n) =>
    switch (event.mealPlan?.entry) {
      EatingOut() => l10n.mealEntryEatingOut,
      Leftovers(recipeId: null) => l10n.mealEntryLeftovers,
      Leftovers() when event.title.isEmpty => l10n.mealEntryLeftovers,
      _ => event.title,
    };

/// What an event is, in the reader's language: a meal says which meal.
/// Shown when it has no title, and under the title in the agenda.
String _eventLabel(CalendarEvent event, AppLocalizations l10n) =>
    switch (event.type) {
      CalendarEventType.mealPlan => switch (event.mealPlan?.slot) {
          'breakfast' => l10n.mealPlanBreakfast,
          'lunch' => l10n.mealPlanLunch,
          'dinner' => l10n.mealPlanDinner,
          _ => l10n.calendarEventMeal,
        },
      CalendarEventType.chore => l10n.calendarEventChore,
      CalendarEventType.recurringExpense => l10n.calendarEventRecurring,
      CalendarEventType.expense => l10n.calendarEventExpense,
      CalendarEventType.pinwallReminder => l10n.calendarEventReminder,
      CalendarEventType.listReminder => l10n.calendarEventListReminder,
      CalendarEventType.externalEvent => l10n.calendarExternalBusy,
    };

/// The words a housemate's shared event shows: its title when the household
/// may see it, otherwise the localized "Busy". Never anything else.
String _externalEventText(CalendarEvent event, AppLocalizations l10n) {
  final busyOnly = event.external?.busyOnly ?? true;
  if (busyOnly || event.title.trim().isEmpty) return l10n.calendarExternalBusy;
  return event.title;
}

/// When a shared event happens on [day]: "All day", a time range, or "from"
/// / "until" for the first and last day of an event that spans midnight.
String _externalTimeLabel(
  CalendarExternalEvent x,
  DateTime day,
  String localeName,
  AppLocalizations l10n,
) {
  if (x.allDay) return l10n.calendarExternalAllDay;
  final dayStart = DateTime(day.year, day.month, day.day);
  final dayEnd = DateTime(day.year, day.month, day.day + 1);
  final start = x.startsAt.toLocal();
  final end = x.endsAt.toLocal();
  final startsBefore = start.isBefore(dayStart);
  final endsAfter = end.isAfter(dayEnd);
  final fmt = DateFormat.jm(localeName);
  if (startsBefore && (endsAfter || end == dayEnd)) {
    return l10n.calendarExternalAllDay;
  }
  if (startsBefore) return l10n.calendarExternalUntil(fmt.format(end));
  if (endsAfter || (end == dayEnd && end.isAfter(start))) {
    return l10n.calendarExternalFrom(fmt.format(start));
  }
  return l10n.calendarExternalTimeRange(fmt.format(start), fmt.format(end));
}

class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  CalendarView _viewMode = CalendarView.week;

  // Navigation anchors. `_weekAnchor` is any day in the viewed week; the actual
  // week start is derived from the locale's first-day-of-week at build time so
  // it stays correct if the locale changes. `_agendaAnchor` is captured once so
  // the agenda range key is stable across rebuilds (using DateTime.now() in the
  // provider key would refetch every frame).
  late DateTime _weekAnchor;
  late DateTime _monthStart;
  late final DateTime _agendaAnchor;

  // Derived, memoized from the last successfully-loaded events. Rebuilt only
  // when the events list identity changes — not on every cell access.
  List<CalendarEvent>? _lastEvents;
  List<CalendarEvent>? _indexedFrom;
  Map<DateTime, List<CalendarEvent>> _eventsByDay = const {};
  List<MapEntry<DateTime, List<CalendarEvent>>> _sortedDays = const [];
  Object? _lastErrorShown;

  /// The day the "who's around" summary describes (week view).
  late DateTime _selectedDay;

  // Live updates: a housemate's shared calendar changed.
  StreamSubscription<SseEvent>? _liveSub;
  String? _liveGroupId;
  Timer? _liveDebounce;
  bool _shareHintDismissed = true;

  static const _shareHintPref = calendarShareHintPref;

  final _shareButtonKey = GlobalKey(debugLabel: 'calendar-share-button');
  bool _tourChecked = false;

  /// Picks up the tour when Home just handed it over.
  void _maybeContinueTour() {
    if (_tourChecked) return;
    _tourChecked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(continueCalendarTourOnCalendar(context, ref,
          shareButton: _shareButtonKey));
    });
  }

  // Who is who, for housemates' shared events (refreshed every build).
  Map<String, String> _memberNames = const {};

  /// Who lives here now: someone who has left keeps a name for old events
  /// but is no longer one of the people around.
  List<String> _activeMemberIds = const [];
  bool _rangePending = false;
  String? _meId;

  String _personName(String userId, AppLocalizations l10n) {
    if (userId == _meId) return l10n.calendarExternalYou;
    final name = _memberNames[userId];
    return name == null || name.isEmpty ? l10n.calendarExternalSomeone : name;
  }

  /// What each person's badge says; the reader's own carries their name's
  /// letter like everywhere else, not the "Y" of "You".
  Map<String, String> _badgeLetters = const {};

  /// Members who share a calendar with this household, in roster order.
  /// Who moved in since this person last opened the calendar and is on the
  /// who's-around card: drawn in their ink there, once (plan 072).
  Set<String> _drawIn = const {};
  final Set<String> _ripplesHandled = {};

  /// The calendar's part of a join: the newcomer's colour drawn onto the
  /// who's-around card ([onCard]: who it shows). Without the card, or for a
  /// rejoin, there is nothing new to show, and the ripple is told as seen.
  void _reviewRipples(String groupId, Set<String> onCard) {
    final unseen = ref
        .read(unseenRipplesProvider(
            (groupId: groupId, feature: RippleFeature.calendar)))
        .valueOrNull;
    if (unseen == null) return;
    final joins = [
      for (final r in unseen)
        if (r.kind == RippleKind.join && _ripplesHandled.add(r.id)) r,
    ];
    if (joins.isEmpty) return;
    final draw = {
      for (final r in joins)
        if (!r.rejoined && r.personId != null && onCard.contains(r.personId))
          r.personId!,
    };
    unawaited(ref
        .read(rippleLedgerProvider(groupId).notifier)
        .markSeen(RippleFeature.calendar, joins));
    if (draw.isNotEmpty) setState(() => _drawIn = {..._drawIn, ...draw});
  }

  List<String> _sharers(String? groupId) {
    final ids = <String>{
      for (final e in _lastEvents ?? const <CalendarEvent>[])
        if (e.type == CalendarEventType.externalEvent && e.external != null)
          e.external!.userId,
    };
    if (groupId != null && _meId != null && _iShareWith(groupId) == true) {
      ids.add(_meId!);
    }
    final ordered = <String>[
      for (final id in _memberNames.keys)
        if (ids.contains(id)) id,
    ];
    for (final id in ids) {
      if (!ordered.contains(id)) ordered.add(id);
    }
    return ordered;
  }

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    _weekAnchor = today;
    _monthStart = DateTime(now.year, now.month, 1);
    _agendaAnchor = today;
    _selectedDay = today;
    withPrefs((prefs) {
      if (!mounted) return;
      final dismissed = prefs.getBool(_shareHintPref) ?? false;
      if (dismissed != _shareHintDismissed) {
        setState(() => _shareHintDismissed = dismissed);
      }
      final saved = calendarViewNamed(prefs.getString(calendarViewPref));
      if (saved != _viewMode) setState(() => _viewMode = saved);
    });
  }

  // ── First-day-of-week (locale-aware) ──────────────────────────────────────

  /// Locale's first weekday in DateTime numbering (1 = Mon .. 7 = Sun).
  int get _firstDow {
    // MaterialLocalizations: 0 = Sunday .. 6 = Saturday.
    final idx = MaterialLocalizations.of(context).firstDayOfWeekIndex;
    return idx == 0 ? DateTime.sunday : idx;
  }

  DateTime _weekStartForDay(DateTime day, int firstDow) {
    final base = DateTime(day.year, day.month, day.day);
    final diff = (base.weekday - firstDow) % 7; // Dart % is always non-negative
    return _plusDays(base, -diff);
  }

  /// [day] moved by [days] calendar days, at midnight: a fixed 24 hours
  /// lands on 23:00 or 01:00 across a clock change.
  static DateTime _plusDays(DateTime day, int days) =>
      DateTime(day.year, day.month, day.day + days);

  DateTime get _weekStart => _weekStartForDay(_weekAnchor, _firstDow);

  // ── Range + fetch ─────────────────────────────────────────────────────────

  CalendarRange _rangeFor(String groupId) {
    final days = calendarWindow(
        _viewMode,
        switch (_viewMode) {
          CalendarView.month => _monthStart,
          CalendarView.agenda => _agendaAnchor,
          CalendarView.week => _weekAnchor,
        },
        _firstDow);
    return (groupId: groupId, from: days.from, to: days.to);
  }

  Future<void> _refresh(CalendarRange range) =>
      ref.refresh(calendarEventsProvider(range).future);

  CalendarRange? _prefetchedAround;

  /// Starts fetching the week (or month) a swipe lands on next, on both
  /// sides, once the visible one has data, so paging shows its events at
  /// once. The provider keeps each window for a few minutes.
  void _prefetchNeighbours(CalendarRange range) {
    if (_viewMode == CalendarView.agenda || _prefetchedAround == range) {
      return;
    }
    _prefetchedAround = range;
    final from = range.from;
    final List<CalendarRange> around;
    if (_viewMode == CalendarView.week) {
      // Same arithmetic as [_rangeFor], so the keys match the swipe's.
      around = [
        for (final days in const [-7, 7])
          () {
            final ws = _plusDays(from, days);
            return (
              groupId: range.groupId,
              from: ws,
              to: _plusDays(ws, 6),
            );
          }(),
      ];
    } else {
      around = [
        for (final months in const [-1, 1])
          (
            groupId: range.groupId,
            from: DateTime(from.year, from.month + months, 1),
            to: DateTime(from.year, from.month + months + 1, 0),
          ),
      ];
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final r in around) {
        ref.read(calendarEventsProvider(r).future).ignore();
      }
    });
  }

  void _rebuildIndex(List<CalendarEvent> events) {
    final map = <DateTime, List<CalendarEvent>>{};
    for (final e in events) {
      // A housemate's shared event arrives once; it belongs on every day it
      // covers (a weekend away, an overnight shift).
      final x = e.external;
      if (e.type == CalendarEventType.externalEvent && x != null) {
        // Free time with no title (a public holiday shared as busy only)
        // would read "Busy · free": there is nothing to tell the household.
        if (x.free && (x.busyOnly || e.title.trim().isEmpty)) continue;
        for (final d in x.days) {
          map.putIfAbsent(d, () => []).add(e);
        }
        continue;
      }
      // Bucket by LOCAL day. The server sends full timestamps (often UTC), so
      // without toLocal() an event late in the day lands on the wrong calendar
      // day relative to the local "today".
      final local = e.date.toLocal();
      final d = DateTime(local.year, local.month, local.day);
      map.putIfAbsent(d, () => []).add(e);
    }
    _eventsByDay = map;
    _sortedDays = map.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
  }

  void _maybeShowErrorSnack(AppLocalizations l10n, Object? err) {
    if (err == null || identical(err, _lastErrorShown)) return;
    _lastErrorShown = err;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      AppToast.error(context, friendlyErrorMessage(err, l10n));
    });
  }

  @override
  void dispose() {
    _liveSub?.cancel();
    _liveDebounce?.cancel();
    super.dispose();
  }

  /// Refetch when a housemate's shared calendar changes for [groupId]. The
  /// household's other changes, and a resync, each kept window follows on
  /// its own (`calendarEventsProvider`).
  void _attachLive(String groupId) {
    if (_liveGroupId == groupId) return;
    _liveGroupId = groupId;
    unawaited(_liveSub?.cancel());
    final sse = ref.read(sseServiceProvider);
    unawaited(sse.connect(groupId));
    _liveSub = sse.events.listen((event) {
      if (event.type != 'calendar:external_changed' ||
          event.groupId != groupId) {
        return;
      }
      // A sync can touch several households at once; refetch once.
      _liveDebounce?.cancel();
      _liveDebounce = Timer(const Duration(milliseconds: 100), () {
        if (!mounted) return;
        // Drop what the cache knows about shared calendars first, so a
        // refetch that fails (offline) cannot fall back to stale events.
        final repo = ref.read(calendarRepositoryProvider).valueOrNull;
        final forget = repo?.forgetExternal(groupId) ?? Future<void>.value();
        unawaited(forget.catchError((Object _) {}).whenComplete(() {
          if (mounted) ref.invalidate(calendarEventsProvider);
        }));
      });
    });
  }

  /// Whether the person shares any calendar with [groupId] (null: unknown).
  bool? _iShareWith(String groupId) {
    final connections = ref.watch(calendarConnectionsProvider).valueOrNull;
    if (connections == null) return null;
    for (final c in connections) {
      for (final cal in c.calendars) {
        if (cal.shareFor(groupId) != null) return true;
      }
    }
    return false;
  }

  Future<void> _dismissShareHint() async {
    setState(() => _shareHintDismissed = true);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_shareHintPref, true);
  }

  void _openSharedCalendars() {
    MomentDirector.of(context).touch();
    context.pushNamed('sharedCalendars');
  }

  // ── Navigation (no fetch — the watched provider re-keys and caches) ────────

  void _prevWeek() => _moveWeek(-7);
  void _nextWeek() => _moveWeek(7);

  /// Another week opens at its first day, and the current one on today.
  void _moveWeek(int days) => setState(() {
        _weekAnchor = _plusDays(_weekAnchor, days);
        _weekListHeight = null;
        _weekFollowsToday = true;
      });

  void _prevMonth() => setState(
      () => _monthStart = DateTime(_monthStart.year, _monthStart.month - 1, 1));
  void _nextMonth() => setState(
      () => _monthStart = DateTime(_monthStart.year, _monthStart.month + 1, 1));

  void _next() {
    MomentDirector.of(context).touch();
    if (_viewMode == CalendarView.week) {
      _nextWeek();
    } else if (_viewMode == CalendarView.month) {
      _nextMonth();
    }
  }

  void _prev() {
    MomentDirector.of(context).touch();
    if (_viewMode == CalendarView.week) {
      _prevWeek();
    } else if (_viewMode == CalendarView.month) {
      _prevMonth();
    }
  }

  void _goToToday() {
    MomentDirector.of(context).touch();
    final now = DateTime.now();
    setState(() {
      _weekAnchor = DateTime(now.year, now.month, now.day);
      _selectedDay = DateTime(now.year, now.month, now.day);
      _monthStart = DateTime(now.year, now.month, 1);
      _weekListHeight = null;
      _weekFollowsToday = true;
    });
  }

  void _setViewMode(CalendarView mode) {
    if (mode == _viewMode) return;
    MomentDirector.of(context).touch();
    setState(() {
      _viewMode = mode;
      // A new week list opens on today, as the first one did.
      _weekListHeight = null;
      _weekFollowsToday = true;
    });
    SharedPreferences.getInstance().then((prefs) {
      prefs.setString(calendarViewPref, mode.name);
    });
  }

  void _openWeekForDay(DateTime day) {
    final d = DateTime(day.year, day.month, day.day);
    setState(() {
      _weekAnchor = d;
      _selectedDay = d;
      _viewMode = CalendarView.week;
      // The person picked this day: open on it, not on today.
      _weekFollowsToday = false;
    });
    _scrollToDay(d);
  }

  /// Selects [day] for "who's around" (pinned above the week) and brings
  /// its card into view.
  void _selectDay(DateTime day) {
    MomentDirector.of(context).touch();
    setState(() => _selectedDay = day);
    _weekFollowsToday = false;
    _scrollToDay(day);
  }

  void _scrollToDay(DateTime day, {bool toTop = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _dayKeys[day]?.currentContext;
      if (ctx == null || !mounted) return;
      if (toTop) {
        // At the top, so what opens above the week later (a hint, who's
        // around) cannot push it out of sight.
        unawaited(Scrollable.ensureVisible(ctx, duration: Duration.zero));
        return;
      }
      unawaited(
        Scrollable.ensureVisible(
          ctx,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          duration: MediaQuery.of(context).disableAnimations
              ? Duration.zero
              : SpringCurve.settleTime(MitlistSprings.settle),
          curve: const SpringCurve(MitlistSprings.settle),
        ),
      );
      unawaited(
        Scrollable.ensureVisible(
          ctx,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
          duration: Duration.zero,
        ),
      );
    });
  }

  final Map<DateTime, GlobalKey> _dayKeys = {};
  GlobalKey _dayKey(DateTime day) => _dayKeys.putIfAbsent(day, GlobalKey.new);

  /// The week list's height when today's card was last brought to its top.
  /// Late in the week the card is below the fold, under days that say
  /// "Nothing planned", and whatever opens above the list later (a banner,
  /// the share hint, who's around) would push it back out of sight.
  double? _weekListHeight;

  /// Whether the week is still where it opened, on today: once the person
  /// scrolls it or picks a day, it stays where they put it.
  bool _weekFollowsToday = true;

  List<String> get _roster => _memberNames.keys.toList();

  // ── Labels ─────────────────────────────────────────────────────────────────

  String _weekLabel(AppLocalizations l10n) {
    final ws = _weekStart;
    final end = _plusDays(ws, 6);
    final weekStartStr = DateFormat.MMMd(_localeName).format(ws);
    final weekEndStr = DateFormat.yMMMd(_localeName).format(end);
    return l10n.calendarWeekHeader(weekStartStr, weekEndStr);
  }

  String _monthLabel(AppLocalizations l10n) {
    final months = _months(l10n);
    return l10n.calendarMonthHeader(
        months[_monthStart.month - 1], _monthStart.year);
  }

  List<String> _months(AppLocalizations l10n) => [
        l10n.calendarMonthJanuary,
        l10n.calendarMonthFebruary,
        l10n.calendarMonthMarch,
        l10n.calendarMonthApril,
        l10n.calendarMonthMay,
        l10n.calendarMonthJune,
        l10n.calendarMonthJuly,
        l10n.calendarMonthAugust,
        l10n.calendarMonthSeptember,
        l10n.calendarMonthOctober,
        l10n.calendarMonthNovember,
        l10n.calendarMonthDecember,
      ];

  List<String> _weekdayHeaders(AppLocalizations l10n) {
    final base = [
      l10n.calendarShortMon,
      l10n.calendarShortTue,
      l10n.calendarShortWed,
      l10n.calendarShortThu,
      l10n.calendarShortFri,
      l10n.calendarShortSat,
      l10n.calendarShortSun,
    ];
    final start = _firstDow - 1; // 0-based Monday index
    return [for (var i = 0; i < 7; i++) base[(start + i) % 7]];
  }

  String get _localeName => Localizations.localeOf(context).toString();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: MitlistAppBar.titleText(
        l10n.calendarAppBarTitle,
        showHousehold: true,
        showStandardActions: false,
        actions: [
          IconButton(
            key: _shareButtonKey,
            icon: const AppIcon(name: 'userGroup'),
            tooltip: l10n.sharedCalendarsTitle,
            onPressed: _openSharedCalendars,
          ),
          if (_barHoldsTodayInWords(l10n))
            TextButton(
              onPressed: _goToToday,
              child: Text(l10n.calendarToday),
            )
          else
            IconButton(
              icon: const AppIcon(name: 'today'),
              tooltip: l10n.calendarToday,
              onPressed: _goToToday,
            ),
        ],
      ),
      body: ReInkHost(
        groupId: _liveGroupId,
        feature: RippleFeature.calendar,
        child: _buildBody(),
      ),
    );
  }

  /// Whether the bar has room for "Today" in words beside its whole title. At
  /// a large text size on a phone it has not, and the button is an icon.
  bool _barHoldsTodayInWords(AppLocalizations l10n) {
    final theme = Theme.of(context);
    double width(String text, TextStyle? style, TextScaler scaler) {
      final painter = TextPainter(
        text: TextSpan(
            text: text, style: DefaultTextStyle.of(context).style.merge(style)),
        textDirection: Directionality.of(context),
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    final scaler = MediaQuery.textScalerOf(context);
    // Back, the title's spacing on both sides, the share button, the text
    // button's padding and the end gap.
    const chrome = kToolbarHeight +
        2 * NavigationToolbar.kMiddleSpacing +
        kMinInteractiveDimension +
        2 * 12 +
        MitlistSpacing.xs;
    // An app bar draws its title at no more than 1.34 times the text size.
    return chrome +
            width(l10n.calendarAppBarTitle, theme.textTheme.titleLarge,
                scaler.clamp(maxScaleFactor: 1.34)) +
            width(l10n.calendarToday, theme.textTheme.labelLarge, scaler) <=
        MediaQuery.sizeOf(context).width;
  }

  Widget _buildBody() {
    final l10n = AppLocalizations.of(context)!;
    final groupsAsync = ref.watch(cachedGroupsProvider);

    final groups = groupsAsync.valueOrNull;
    if (groups == null) {
      if (groupsAsync.hasError) return _errorState(l10n, groupsAsync.error);
      return _skeletonFor(_viewMode);
    }

    final groupId =
        resolveActiveGroupId(groups, ref.watch(currentGroupIdProvider));
    if (!isValidGroupId(groupId)) return _noHouseholdState(l10n);

    final range = _rangeFor(groupId!);
    final eventsAsync = ref.watch(calendarEventsProvider(range));
    _attachLive(groupId);
    final members = ref.watch(boardMembersProvider(groupId)).valueOrNull ??
        const <GroupMemberProfile>[];
    _memberNames = {for (final m in members) m.userId: m.displayName};
    _badgeLetters = badgeLetters(_memberNames);
    _activeMemberIds = [
      for (final m in members)
        if (m.isActive) m.userId,
    ];
    _meId = ref.watch(currentUserIdProvider).valueOrNull;
    final iShare = _iShareWith(groupId);

    // Adopt new data + reindex only when it actually changes.
    final data = eventsAsync.valueOrNull;
    if (data != null && !identical(data, _indexedFrom)) {
      _indexedFrom = data;
      _lastEvents = data;
      _rebuildIndex(data);
    }
    if (data != null) _prefetchNeighbours(range);
    if (eventsAsync.hasError) _maybeShowErrorSnack(l10n, eventsAsync.error);

    // The range on screen has not answered yet; the last one's events stand
    // in, but an empty week must not claim "nothing planned" meanwhile.
    _rangePending = data == null && eventsAsync.isLoading;
    final hasData = _lastEvents != null;
    if (!hasData) {
      if (eventsAsync.hasError) return _errorState(l10n, eventsAsync.error);
      return _skeletonFor(_viewMode);
    }

    final refreshing = eventsAsync.isLoading;
    final anyoneShares =
        _lastEvents!.any((e) => e.type == CalendarEventType.externalEvent);
    // The tour points at the same thing: never both.
    final tourRunning = ref.read(calendarTourProvider.notifier).active;
    // Sharing a calendar is for housemates: alone in the household (or before
    // the roster is known) there is no one to share with, so no hint.
    final showShareHint = !_shareHintDismissed &&
        _activeMemberIds.length > 1 &&
        !tourRunning &&
        iShare == false &&
        !anyoneShares;
    _maybeContinueTour();
    return Column(
      children: [
        _buildViewToggle(),
        if (showShareHint)
          _ShareCalendarHint(
            onOpen: _openSharedCalendars,
            onDismiss: () => unawaited(_dismissShareHint()),
          ),
        // Thin, non-destructive refresh hint: the last-good calendar stays put
        // while the next range loads instead of blanking to skeletons.
        SizedBox(
          height: 2,
          child:
              refreshing ? const LinearProgressIndicator(minHeight: 2) : null,
        ),
        Expanded(child: _buildActiveView(range)),
      ],
    );
  }

  Widget _buildActiveView(CalendarRange range) {
    switch (_viewMode) {
      case CalendarView.week:
        return _horizontalSwipe(
          AppRefresh(
            onRefresh: () => _refresh(range),
            child: _buildWeekView(),
          ),
        );
      case CalendarView.month:
        return _horizontalSwipe(
          AppRefresh(
            onRefresh: () => _refresh(range),
            child: _buildMonthView(),
          ),
        );
      case CalendarView.agenda:
        return AppRefresh(
          onRefresh: () => _refresh(range),
          child: _buildAgendaView(),
        );
    }
  }

  Widget _horizontalSwipe(Widget child) {
    return GestureDetector(
      onHorizontalDragEnd: (details) {
        final v = details.primaryVelocity ?? 0;
        if (v.abs() < 200) return;
        if (v < 0) {
          _next();
        } else {
          _prev();
        }
      },
      child: child,
    );
  }

  // ── Non-content states ─────────────────────────────────────────────────────

  Widget _skeletonFor(CalendarView view) {
    if (view == CalendarView.month) {
      return GridView.builder(
        padding: const EdgeInsets.all(MitlistSpacing.md),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 7,
          childAspectRatio: 0.9,
          mainAxisSpacing: MitlistSpacing.xs,
          crossAxisSpacing: MitlistSpacing.xs,
        ),
        itemCount: 35,
        itemBuilder: (_, __) =>
            AppSkeleton(width: double.infinity, height: double.infinity),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(MitlistSpacing.md),
      itemCount: 7,
      itemBuilder: (_, __) => const Padding(
        padding: EdgeInsets.only(bottom: MitlistSpacing.sm),
        child: AppSkeleton(width: double.infinity, height: 80),
      ),
    );
  }

  Widget _errorState(AppLocalizations l10n, Object? error) {
    return LoadErrorState(
      title: l10n.loadErrorCalendar,
      message: error == null ? null : friendlyErrorMessage(error, l10n),
      onRetry: () {
        // An explicit Retry means the user wants a real network attempt,
        // not the cache we already failed with.
        // Retry asks the network; the error state above shows again if that fails too.
        unawaited(refreshCachedGroups(ref).catchError((_) {}));
        ref.invalidate(calendarEventsProvider);
      },
    );
  }

  Widget _noHouseholdState(AppLocalizations l10n) {
    return Center(
      child: AppEmptyState(
        title: l10n.commonNoHousehold,
        description: l10n.calendarNoHouseholdDesc,
        action: AppButton(
          text: l10n.calendarCreateHousehold,
          onPressed: () async {
            await CreateHouseholdSheet.show(context);
          },
        ),
      ),
    );
  }

  Widget _buildViewToggle() {
    final l10n = AppLocalizations.of(context)!;
    final tabs = <(CalendarView, String, String)>[
      (CalendarView.week, l10n.calendarViewWeek, l10n.calendarWeekView),
      (CalendarView.month, l10n.calendarViewMonth, l10n.calendarMonthView),
      (CalendarView.agenda, l10n.calendarViewAgenda, l10n.calendarAgendaView),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
      child: Row(
        children: [
          for (final (mode, label, semanticLabel) in tabs)
            Expanded(
              child: _ViewTab(
                label: label,
                semanticLabel: semanticLabel,
                selected: _viewMode == mode,
                onTap: () => _setViewMode(mode),
              ),
            ),
        ],
      ),
    );
  }

  // ── Week View ───────────────────────────────────────────────────────────

  bool get _weekHasEvents {
    final ws = _weekStart;
    for (var i = 0; i < 7; i++) {
      final day = _plusDays(ws, i);
      if ((_eventsByDay[day]?.isNotEmpty) ?? false) return true;
    }
    return false;
  }

  Widget _weekHeader(AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
      child: Row(
        children: [
          IconButton(
            icon: AppIcon(name: 'chevronLeft'),
            tooltip: l10n.calendarPreviousWeek,
            onPressed: _prevWeek,
          ),
          Expanded(
            child: Text(
              _weekLabel(l10n),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelLarge,
            ),
          ),
          IconButton(
            icon: AppIcon(name: 'chevronRight'),
            tooltip: l10n.calendarNextWeek,
            onPressed: _nextWeek,
          ),
        ],
      ),
    );
  }

  Widget _buildWeekView() {
    final l10n = AppLocalizations.of(context)!;
    final ws = _weekStart;
    if (!_weekHasEvents) {
      // Keep the header (so navigation still works) and offer a single empty
      // affordance instead of seven "Nothing planned" cards. Scrollable so
      // pull-to-refresh still works.
      return Column(
        children: [
          _weekHeader(l10n),
          Expanded(
            child: _rangePending
                ? _skeletonFor(CalendarView.week)
                : ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      const SizedBox(height: MitlistSpacing.xl),
                      _EmptyRange(
                        title: l10n.calendarNothingAhead,
                        description: l10n.calendarNothingAheadDesc,
                        onAddChore: _addChore,
                        onPlanMeal: () => _planMeal(_firstPlannableDay(ws)),
                      ),
                    ],
                  ),
          ),
        ],
      );
    }
    final sharers = _sharers(_liveGroupId);
    final weekDays = [for (var i = 0; i < 7; i++) _plusDays(ws, i)];
    final now = DateTime.now();
    final todayDay = DateTime(now.year, now.month, now.day);
    final selected = weekDays.contains(_selectedDay)
        ? _selectedDay
        : (weekDays.contains(todayDay) ? todayDay : ws);
    final hasAround = sharers.isNotEmpty;
    final around = hasAround
        ? whosAround(
            selected,
            _eventsByDay[selected] ?? const [],
            sharers,
            members: _activeMemberIds,
            now: selected == todayDay ? now : null,
          )
        : const <MemberAround>[];
    if (!_rangePending && _activeMemberIds.isNotEmpty) {
      final onCard = {for (final m in around) m.userId};
      final groupId = _liveGroupId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && groupId != null) _reviewRipples(groupId, onCard);
      });
    }
    final screenHeight = MediaQuery.sizeOf(context).height;
    return Column(
      children: [
        _weekHeader(l10n),
        if (hasAround)
          // Pinned: picking a day further down keeps its summary in sight.
          Padding(
            padding: const EdgeInsets.fromLTRB(
                MitlistSpacing.md, 0, MitlistSpacing.md, MitlistSpacing.sm),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: screenHeight * 0.4),
              child: SingleChildScrollView(
                child: _WhosAroundCard(
                  day: selected,
                  around: around,
                  evening: householdEvening(selected, around,
                      now: selected == todayDay ? now : null),
                  nameFor: (id) => _personName(id, l10n),
                  badgeLettersFor: (id) => _badgeLetters[id] ?? '?',
                  roster: _roster,
                  drawIn: _drawIn,
                  expanded: ref.watch(whosAroundExpandedProvider),
                  onToggle: () => ref
                      .read(whosAroundExpandedProvider.notifier)
                      .update((v) => !v),
                ),
              ),
            ),
          ),
        Expanded(
          child: LayoutBuilder(builder: (context, constraints) {
            if (_weekFollowsToday &&
                constraints.maxHeight != _weekListHeight &&
                weekDays.contains(todayDay)) {
              _weekListHeight = constraints.maxHeight;
              _scrollToDay(todayDay, toTop: true);
            }
            return NotificationListener<UserScrollNotification>(
              onNotification: (n) {
                // A drag, a fling or a mouse wheel; not a scroll to today.
                if (n.direction != ScrollDirection.idle) {
                  _weekFollowsToday = false;
                }
                return false;
              },
              child: ListView(
                // A list of its own per week, so another week opens at its
                // top rather than at the last week's offset.
                key: ValueKey(weekDays.first),
                // Seven cards, all built, so today's can be brought into view
                // wherever it is.
                scrollCacheExtent: const ScrollCacheExtent.pixels(10000),
                padding:
                    const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  for (final day in weekDays)
                    _DayCard(
                      key: _dayKey(day),
                      day: day,
                      events: _eventsByDay[day] ?? const [],
                      isToday: _isToday(day),
                      isSelected: hasAround && day == selected,
                      onSelect: hasAround ? () => _selectDay(day) : null,
                      personName: (id) => _personName(id, l10n),
                      badgeLetters: (id) => _badgeLetters[id] ?? '?',
                      roster: _roster,
                      onEventTap: (e) => _showEventDetail(context, e),
                      onPlanMeal:
                          _canPlanMeal(day) ? () => _planMeal(day) : null,
                    ),
                ],
              ),
            );
          }),
        ),
      ],
    );
  }

  // ── Month View ──────────────────────────────────────────────────────────

  Widget _buildMonthView() {
    final l10n = AppLocalizations.of(context)!;
    final daysInMonth =
        DateTime(_monthStart.year, _monthStart.month + 1, 0).day;
    final firstDow = _firstDow;
    final leading = (_monthStart.weekday - firstDow) % 7;
    final totalCells = ((leading + daysInMonth) / 7).ceil() * 7;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
          child: Row(
            children: [
              IconButton(
                icon: AppIcon(name: 'chevronLeft'),
                tooltip: l10n.calendarPreviousMonth,
                onPressed: _prevMonth,
              ),
              Expanded(
                child: Text(
                  _monthLabel(l10n),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
              IconButton(
                icon: AppIcon(name: 'chevronRight'),
                tooltip: l10n.calendarNextMonth,
                onPressed: _nextMonth,
              ),
            ],
          ),
        ),
        // Weekday headers
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
          child: Row(
            children: _weekdayHeaders(l10n)
                .map((h) => Expanded(
                      child: Center(
                        child: Text(
                          h,
                          style: MitlistTypography.labelXSmall(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ))
                .toList(),
          ),
        ),
        const SizedBox(height: MitlistSpacing.sm),
        Expanded(
          child: ListView(
            // A ListView (not a bare Center) so pull-to-refresh works on an
            // empty month too.
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: MitlistSpacing.sm),
                    child: GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 7,
                        childAspectRatio: 0.9,
                      ),
                      itemCount: totalCells,
                      itemBuilder: (context, index) {
                        final dayNum = index - leading + 1;
                        if (dayNum < 1 || dayNum > daysInMonth) {
                          return const SizedBox.shrink();
                        }
                        return _buildMonthCell(l10n, dayNum);
                      },
                    ),
                  ),
                ),
              ),
              if (_eventsByDay.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(MitlistSpacing.lg),
                  child: Text(
                    l10n.calendarNothingAhead,
                    textAlign: TextAlign.center,
                    style: MitlistTypography.labelXSmall(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// Where the finger went down on a day of the month.
  Offset? _pressedAt;

  Widget _buildMonthCell(AppLocalizations l10n, int dayNum) {
    final day = DateTime(_monthStart.year, _monthStart.month, dayNum);
    final dayEvents = _eventsByDay[day] ?? const [];
    final isToday = _isToday(day);
    final cs = Theme.of(context).colorScheme;

    return Builder(
      builder: (cell) => AppTap(
        label: dayEvents.isEmpty
            ? l10n.calendarDayLabel(day.day)
            : '${l10n.calendarDayLabel(day.day)}, '
                '${l10n.calendarDayEvents(dayEvents.length)}',
        onTap: () => _openWeekForDay(day),
        // The menu opens where the finger is, or on the day for whoever
        // opened it with a key or a screen reader.
        onTapDown: (details) => _pressedAt = details.globalPosition,
        onLongPress: () {
          final box = cell.findRenderObject()! as RenderBox;
          final at =
              _pressedAt ?? box.localToGlobal(box.size.center(Offset.zero));
          _pressedAt = null;
          _showDayMenu(context, day, dayEvents, at);
        },
        longPressHint: l10n.calendarDayMenuHint,
        child: Container(
          margin: const EdgeInsets.all(MitlistSpacing.space0_5),
          // No box per day: a grid of outlines reads as a spreadsheet.
          // Today alone gets a fill.
          decoration: BoxDecoration(
            color: isToday ? cs.primaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(MitlistTheme.radiusSm),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.start,
            children: [
              const SizedBox(height: MitlistSpacing.xs),
              Text(
                '$dayNum',
                style: MitlistTypography.labelXSmall(
                  color: isToday ? cs.onPrimaryContainer : cs.onSurface,
                ),
              ),
              if (dayEvents.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: MitlistSpacing.space0_5),
                  child: _MonthDots(events: dayEvents),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showDayMenu(
    BuildContext ctx,
    DateTime day,
    List<CalendarEvent> events,
    Offset position,
  ) {
    MomentDirector.of(context).touch();
    final l10n = AppLocalizations.of(context)!;
    final dayLabel = DateFormat.yMMMMEEEEd(_localeName).format(day);

    showMenu<String>(
      context: ctx,
      position: RelativeRect.fromLTRB(
          position.dx, position.dy, position.dx, position.dy),
      items: [
        PopupMenuItem(
          enabled: false,
          height: 44,
          child: Text(
            dayLabel,
            style: Theme.of(ctx).textTheme.labelSmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ),
        if (events.isNotEmpty)
          ...events.map((e) {
            final label = e.type == CalendarEventType.externalEvent
                ? '${_personName(e.external!.userId, l10n)}: '
                    '${_externalEventText(e, l10n)}'
                : (_eventTitle(e, l10n).isNotEmpty
                    ? _eventTitle(e, l10n)
                    : _eventLabel(e, l10n));
            return PopupMenuItem<String>(
              value: 'event_${e.id}',
              onTap: () => _showEventDetail(context, e),
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            );
          }),
        const PopupMenuDivider(),
        if (!day.isBefore(_todayDay()))
          PopupMenuItem<String>(
            value: 'plan_meal',
            child: Text(l10n.calendarPlanMeal),
          ),
        PopupMenuItem<String>(
          value: 'add_chore',
          child: Text(l10n.calendarAddChore),
        ),
        PopupMenuItem<String>(
          value: 'add_expense',
          child: Text(l10n.calendarAddExpense),
        ),
        PopupMenuItem<String>(
          value: 'view_week',
          child: Text(l10n.calendarViewInWeek),
        ),
      ],
    ).then((value) {
      if (value == null || !mounted) return;
      switch (value) {
        case 'view_week':
          _openWeekForDay(day);
        case 'plan_meal':
          _planMeal(day);
        case 'add_chore':
          // Don't stuff the date into the chore's title. (Pre-filling the due
          // date is a follow-up once the sheet exposes it.)
          _addChore();
        case 'add_expense':
          unawaited(_addExpense());
      }
    });
  }

  static DateTime _todayDay() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  /// A day from today on with no meal planned yet.
  bool _canPlanMeal(DateTime day) =>
      !day.isBefore(_todayDay()) &&
      !(_eventsByDay[day] ?? const [])
          .any((e) => e.type == CalendarEventType.mealPlan);

  /// The week's first day from today on (today when the week is current).
  DateTime _firstPlannableDay(DateTime weekStart) {
    final today = _todayDay();
    return weekStart.isBefore(today) ? today : weekStart;
  }

  /// Opens the meal plan on [day]'s week with its recipes up. The meal plan
  /// is inside the shell, so this goes there rather than pushing a second
  /// shell (test/structure/no_push_tab_roots); the calendar's window reads
  /// again on its own when a meal is planned (calendarEventsProvider).
  void _planMeal(DateTime day) {
    context.goNamed('mealPlan', queryParameters: {
      'date': DateFormat('yyyy-MM-dd').format(day),
      'add': '1',
    });
  }

  /// The empty calendar's one action: chores are the most common dated item.
  void _addChore() {
    MomentDirector.of(context).touch();
    ChoreCreationSheet.show(context);
  }

  /// One expense added from the calendar is a complete entry session: release
  /// its notification right away instead of waiting for the fallback window.
  Future<void> _addExpense() async {
    final created = await ExpenseCreationSheet.show(
      context,
      onScanReceipt: () => scanReceiptToExpense(context, ref),
    );
    if (created != true || !mounted) return;
    final groupId = resolveActiveGroupId(
        ref.read(cachedGroupsProvider).valueOrNull ?? const [],
        ref.read(currentGroupIdProvider));
    if (groupId == null) return;
    final service = await ref.read(financeServiceProviderAsync.future);
    unawaited(service.flushExpenseNotifications(groupId));
  }

  // ── Agenda View ─────────────────────────────────────────────────────────

  Widget _buildAgendaView() {
    final l10n = AppLocalizations.of(context)!;
    // An agenda is what is ahead: it starts today, like Reminders and
    // Calendar's list view. Earlier days live in the week and month views.
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final days = [
      for (final entry in _sortedDays)
        if (!entry.key.isBefore(today)) entry,
    ];
    if (days.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: MitlistSpacing.xl),
          Center(
            child: AppEmptyState(
              title: l10n.calendarNothingAhead,
              description: '${l10n.calendarNothingAheadDesc}\n'
                  '${l10n.calendarLongPressHint}',
              action: AppButton(
                text: l10n.calendarAddChore,
                icon: const AppIcon(name: 'plus'),
                onPressed: _addChore,
              ),
            ),
          ),
        ],
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: days.length,
      itemBuilder: (context, index) {
        final entry = days[index];
        final day = entry.key;
        final dayEvents = entry.value;
        final isToday = _isToday(day);

        return Padding(
          padding: const EdgeInsets.only(bottom: MitlistSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (isToday)
                    Container(
                      width: MitlistSpacing.space2,
                      height: MitlistSpacing.space2,
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary,
                        shape: BoxShape.circle,
                      ),
                      margin: const EdgeInsets.only(right: MitlistSpacing.sm),
                    ),
                  Semantics(
                    header: true,
                    child: Text(
                      _formatAgendaDate(day, l10n),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            color: isToday
                                ? MitlistTones.of(context).primaryText
                                : Theme.of(context).colorScheme.onSurface,
                          ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: MitlistSpacing.sm),
              ..._agendaDayEvents(day, dayEvents, l10n),
            ],
          ),
        );
      },
    );
  }

  String _formatAgendaDate(DateTime day, AppLocalizations l10n) {
    if (_isToday(day)) return l10n.calendarToday;
    final tomorrow = addDays(DateTime.now(), 1);
    if (day.year == tomorrow.year &&
        day.month == tomorrow.month &&
        day.day == tomorrow.day) {
      return l10n.calendarTomorrow;
    }
    return DateFormat.MMMMEEEEd(_localeName).format(day);
  }

  List<Widget> _agendaDayEvents(
      DateTime day, List<CalendarEvent> events, AppLocalizations l10n) {
    return events.map((e) {
      if (e.type == CalendarEventType.externalEvent && e.external != null) {
        return Padding(
          padding: const EdgeInsets.only(bottom: MitlistSpacing.sm),
          child: _ExternalEventRow(
            event: e,
            day: day,
            personName: _personName(e.external!.userId, l10n),
            badgeLetters: _badgeLetters[e.external!.userId] ?? '?',
            roster: _roster,
            onTap: () => _showEventDetail(context, e),
          ),
        );
      }
      final (icon, color, label) = _eventMeta(context, e, l10n);
      return Padding(
        padding: EdgeInsets.zero,
        child: AppTap(
          ink: true,
          inkRadius: BorderRadius.circular(MitlistTheme.radiusSm),
          onTap: () => _showEventDetail(context, e),
          child: Container(
            constraints:
                const BoxConstraints(minHeight: MitlistSpacing.space11),
            padding: const EdgeInsets.symmetric(
              vertical: MitlistSpacing.xs,
              horizontal: MitlistSpacing.xs,
            ),
            child: Row(
              children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: MitlistSpacing.sm),
                Expanded(
                  child: _EventName(
                    event: e,
                    name: _eventTitle(e, l10n).isNotEmpty
                        ? _eventTitle(e, l10n)
                        : label,
                    style: Theme.of(context).textTheme.bodyMedium!,
                    roster: _roster,
                  ),
                ),
                // Servings are a recipe's: leftovers and eating out have none.
                if (e.type == CalendarEventType.mealPlan &&
                    e.mealPlan?.entry is RecipeMeal)
                  Text(
                    l10n.calendarServingsPpl(e.mealPlan!.servings),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MitlistTypography.labelXSmall(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                if (e.chore case final chore?)
                  _EventWho(_personName(chore.userId, l10n)),
                if (e.type == CalendarEventType.recurringExpense &&
                    e.recurringExpense != null)
                  MoneyText(
                    formatCurrency(
                      e.recurringExpense!.amount,
                      e.recurringExpense!.currency,
                    ),
                    style: MitlistTypography.money(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }).toList();
  }

  (IconData, Color, String) _eventMeta(
      BuildContext context, CalendarEvent event, AppLocalizations l10n) {
    final visual = _eventVisual(context, event.type);
    return (visual.icon, visual.color, _eventLabel(event, l10n));
  }

  bool _isToday(DateTime d) {
    final now = DateTime.now();
    return d.year == now.year && d.month == now.month && d.day == now.day;
  }

  void _showEventDetail(BuildContext context, CalendarEvent event) {
    switch (event.type) {
      case CalendarEventType.chore:
        if (event.chore case final chore?) {
          unawaited(_openChore(chore.choreId, event.groupId));
        }
      // Routes inside the shell: the calendar sits over it, and a push from
      // here would build a second shell (test/structure/no_push_tab_roots).
      case CalendarEventType.mealPlan:
        // The plan opens on the week holding the meal, not on today's.
        context.goNamed('mealPlan', queryParameters: {
          'date': DateFormat('yyyy-MM-dd').format(event.date),
        });
      case CalendarEventType.recurringExpense:
        context.goNamed('recurringExpenses');
      case CalendarEventType.expense:
        context.goNamed('money');
      case CalendarEventType.pinwallReminder:
        // The board, on the note: Home shows only the newest two notes.
        final postId = event.pinwallReminder?.postId;
        context.goNamed(
          'pinwallBoard',
          queryParameters: {
            if (postId != null && postId.isNotEmpty) 'note': postId,
          },
        );
      case CalendarEventType.listReminder:
        final listId = event.listReminder?.listId;
        if (listId != null && listId.isNotEmpty) {
          context.goNamed('listDetail', pathParameters: {'listId': listId});
        }
      case CalendarEventType.externalEvent:
        // Only the owner can do anything with it: open their settings.
        // A housemate's block has nothing more to show.
        if (event.external?.userId == _meId) _openSharedCalendars();
    }
  }

  /// The chore's turn, as on the Chores tab. A chore this device does not
  /// know (yet) opens the tab itself.
  Future<void> _openChore(String choreId, String groupId) async {
    final repo = await ref.read(choreRepositoryProvider.future);
    final chore = await repo.getCachedChore(groupId, choreId);
    final members = await ref
        .read(boardMembersProvider(groupId).future)
        .onError((_, __) => const []);
    if (!mounted) return;
    if (chore == null) return context.goNamed('chores');
    await openChoreTurn(
      context,
      ref,
      groupId: groupId,
      turn: ChoreTurn.of(chore, me: _meId, now: DateTime.now()),
      people: ChorePeople.of(members, me: _meId),
      // The days the chore is on may have changed.
      afterChange: () {
        if (mounted) ref.invalidate(calendarEventsProvider);
      },
    );
  }
}

/// Up to four coloured dots (one per distinct event type) with a "+" overflow —
/// a truthful density hint, unlike a single count tinted by the first event.
class _MonthDots extends StatelessWidget {
  final List<CalendarEvent> events;

  const _MonthDots({required this.events});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final types = <CalendarEventType>[];
    for (final e in events) {
      if (!types.contains(e.type)) types.add(e.type);
    }
    const maxDots = 4;
    final shown = types.take(maxDots).toList();
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (final t in shown)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1),
            child: Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                color: _eventVisual(context, t).color,
                shape: BoxShape.circle,
              ),
            ),
          ),
        if (types.length > maxDots)
          Text(
            '+',
            style: MitlistTypography.labelXSmall(color: cs.onSurfaceVariant),
          ),
      ],
    );
  }
}

/// Centered empty affordance for a week/month range with no events.
class _EmptyRange extends StatelessWidget {
  final String title;
  final String description;
  final VoidCallback onAddChore;
  final VoidCallback? onPlanMeal;

  const _EmptyRange({
    required this.title,
    required this.description,
    required this.onAddChore,
    this.onPlanMeal,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Center(
      child: AppEmptyState(
        title: title,
        description: '$description\n${l10n.calendarLongPressHint}',
        action: AppButton(
          text: l10n.calendarAddChore,
          icon: const AppIcon(name: 'plus'),
          onPressed: onAddChore,
        ),
        secondaryAction: onPlanMeal == null
            ? null
            : AppButton(
                text: l10n.calendarPlanMeal,
                variant: AppButtonVariant.outline,
                onPressed: onPlanMeal,
              ),
      ),
    );
  }
}

class _DayCard extends StatelessWidget {
  final DateTime day;
  final List<CalendarEvent> events;
  final bool isToday;
  final bool isSelected;

  /// Shows this day in the "who's around" summary; null when nobody shares.
  final VoidCallback? onSelect;
  final String Function(String userId) personName;
  final String Function(String userId) badgeLetters;
  final List<String> roster;
  final void Function(CalendarEvent)? onEventTap;

  /// Opens the meal plan on this day; null when it has a meal or is past.
  final VoidCallback? onPlanMeal;

  const _DayCard({
    super.key,
    required this.day,
    required this.events,
    required this.isToday,
    required this.personName,
    required this.badgeLetters,
    required this.roster,
    this.isSelected = false,
    this.onSelect,
    this.onEventTap,
    this.onPlanMeal,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final localeName = Localizations.localeOf(context).toString();
    final weekday = DateFormat.EEEE(localeName).format(day);

    final cs = Theme.of(context).colorScheme;
    // One cue each: today is the "Today" badge only; the selected day (the
    // one "who's around" describes) is the accent bar down its left edge
    // and a filled card.
    return Container(
      margin: const EdgeInsets.only(bottom: MitlistSpacing.sm),
      padding: EdgeInsets.only(left: isSelected ? MitlistSpacing.sm : 0),
      decoration: isSelected
          ? BoxDecoration(
              border: Border(left: BorderSide(color: cs.primary, width: 6)))
          : null,
      child: AppCard(
        variant: isSelected ? AppCardVariant.filled : AppCardVariant.outlined,
        padding: AppCardPadding.md,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _maybeSelectable(
              context,
              l10n,
              // A Wrap, so a long weekday, its date and the Today badge
              // take a second line at large text instead of overflowing.
              Wrap(
                spacing: MitlistSpacing.sm,
                runSpacing: MitlistSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (isSelected)
                    AppIcon(
                        name: 'userGroup',
                        size: 16,
                        color: MitlistTones.of(context).primaryText),
                  Semantics(
                    header: true,
                    child: Text(
                      weekday,
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    DateFormat.MMMd(localeName).format(day),
                    style: MitlistTypography.labelXSmall(
                        color: cs.onSurfaceVariant),
                  ),
                  if (isToday) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: MitlistSpacing.sm,
                        vertical: MitlistSpacing.space1,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary,
                        borderRadius:
                            BorderRadius.circular(MitlistTheme.radiusSm),
                      ),
                      child: Text(
                        l10n.calendarToday,
                        style: MitlistTypography.labelXSmall(
                          color: Theme.of(context).colorScheme.onPrimary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (events.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: MitlistSpacing.sm),
                child: Text(
                  l10n.calendarNothingPlanned,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MitlistTypography.labelXSmall(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              ...events.map((e) {
                final tap = onEventTap != null ? () => onEventTap!(e) : null;
                if (e.type == CalendarEventType.externalEvent &&
                    e.external != null) {
                  return Padding(
                    padding: const EdgeInsets.only(top: MitlistSpacing.sm),
                    child: _ExternalEventRow(
                      event: e,
                      day: day,
                      personName: personName(e.external!.userId),
                      badgeLetters: badgeLetters(e.external!.userId),
                      roster: roster,
                      onTap: tap,
                    ),
                  );
                }
                return _EventRow(
                  event: e,
                  roster: roster,
                  who: e.chore == null ? null : personName(e.chore!.userId),
                  onTap: tap,
                );
              }),
            if (onPlanMeal != null) _PlanMealRow(onTap: onPlanMeal!),
          ],
        ),
      ),
    );
  }

  Widget _maybeSelectable(
      BuildContext context, AppLocalizations l10n, Widget header) {
    final select = onSelect;
    if (select == null) return header;
    return AppTap(
      selected: isSelected,
      hint: l10n.calendarWhosAroundSelectDay,
      onTap: select,
      ink: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Align(alignment: Alignment.centerLeft, child: header),
      ),
    );
  }
}

/// A small initials badge for a household member, in their own colour.
class _PersonBadge extends StatelessWidget {
  const _PersonBadge({
    required this.userId,
    required this.letters,
    required this.roster,
    this.drawIn = false,
  });

  final String userId;
  final String letters;
  final List<String> roster;

  /// Someone new: their ink is drawn round the badge, once.
  final bool drawIn;

  @override
  Widget build(BuildContext context) => InkRing(
        userId: userId,
        roster: roster,
        play: drawIn,
        child: MemberBadge(
          userId: userId,
          initials: letters,
          roster: roster,
          // Who's around shows each person in their own ink (plan 072).
          inked: true,
        ),
      );
}

/// The "Busy" tag a busy-only block shows in place of a title.
class _BusyTag extends StatelessWidget {
  const _BusyTag();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: MitlistSpacing.sm,
        vertical: MitlistSpacing.space0_5,
      ),
      decoration: ShapeDecoration(
        color: cs.surfaceContainerHighest,
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(name: 'lockClosed', size: 14, color: cs.onSurface),
          const SizedBox(width: MitlistSpacing.xs),
          Text(
            l10n.calendarExternalBusy,
            maxLines: 1,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: cs.onSurface,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }
}

/// A housemate's shared event: the title (or a "Busy" tag when the
/// household sees only that they are busy) on the first line, who and when
/// on the second, so neither is squeezed. Events marked free are lighter.
class _ExternalEventRow extends StatelessWidget {
  const _ExternalEventRow({
    required this.event,
    required this.day,
    required this.personName,
    required this.badgeLetters,
    required this.roster,
    this.onTap,
  });

  final CalendarEvent event;
  final DateTime day;
  final String personName;
  final String badgeLetters;
  final List<String> roster;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final x = event.external!;
    final localeName = Localizations.localeOf(context).toString();
    final what = _externalEventText(event, l10n);
    final when = _externalTimeLabel(x, day, localeName, l10n);
    final busyOnly = x.busyOnly || event.title.trim().isEmpty;
    final label = x.free
        ? l10n.calendarExternalSemanticsFree(personName, what, when)
        : l10n.calendarExternalSemantics(personName, what, when);
    final second = [
      personName,
      when,
      if (x.free) l10n.calendarExternalFree,
    ].join(' · ');

    return AppTap(
      label: label,
      button: onTap != null,
      onTap: onTap,
      ink: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: MitlistSpacing.xs,
            horizontal: MitlistSpacing.xs,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: MitlistSpacing.space0_5),
                child: _PersonBadge(
                    userId: x.userId, letters: badgeLetters, roster: roster),
              ),
              const SizedBox(width: MitlistSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (busyOnly)
                      const _BusyTag()
                    else
                      Text(
                        what,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: x.free ? cs.onSurfaceVariant : cs.onSurface,
                          fontWeight:
                              x.free ? FontWeight.w400 : FontWeight.w600,
                        ),
                      ),
                    const SizedBox(height: MitlistSpacing.space0_5),
                    Text(
                      second,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: MitlistTypography.labelXSmall(
                          color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The colour of a who's-around status marker (never the brand orange).
Color _aroundColor(BuildContext context, AroundStatus status) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (status) {
    AroundStatus.free =>
      dark ? MitlistColors.success300 : MitlistColors.success700,
    AroundStatus.busy =>
      dark ? MitlistColors.warning300 : MitlistColors.warning700,
    AroundStatus.away => dark ? MitlistColors.error300 : MitlistColors.error700,
    AroundStatus.notSharing => Theme.of(context).colorScheme.outline,
  };
}

/// For the selected day: one line for the household's evening, then each
/// member in a column: free all day, free from a time, busy until a time,
/// away, or not sharing a calendar.
/// Whether "who's around" shows everyone's times (true) or the compact row
/// of badges; remembered for the session.
final whosAroundExpandedProvider = StateProvider<bool>((ref) => false);

class _WhosAroundCard extends StatelessWidget {
  const _WhosAroundCard({
    required this.day,
    required this.around,
    required this.evening,
    required this.nameFor,
    required this.badgeLettersFor,
    required this.roster,
    required this.expanded,
    required this.onToggle,
    this.drawIn = const {},
  });

  /// Who moved in since this person last opened the calendar: their colour
  /// is drawn onto the card in their ink (plan 072, thread 7).
  final Set<String> drawIn;

  final bool expanded;
  final VoidCallback onToggle;
  final DateTime day;
  final List<MemberAround> around;
  final HouseholdEvening? evening;
  final String Function(String userId) nameFor;
  final String Function(String userId) badgeLettersFor;
  final List<String> roster;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final localeName = Localizations.localeOf(context).toString();
    final fmt = DateFormat.jm(localeName);
    final dayLabel = DateFormat.MMMEd(localeName).format(day);
    // A big household lists the people who share; the rest are one line.
    final listed = isBigHousehold(around.length)
        ? [
            for (final m in around)
              if (m.status != AroundStatus.notSharing) m,
          ]
        : around;
    final notListed = around.length - listed.length;
    final othersLine = notListed == 0
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: MitlistSpacing.xs),
            child: Text(
              l10n.calendarWhosAroundOthersNotSharing(notListed),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
          );

    String status(MemberAround m) => switch (m.status) {
          AroundStatus.free => l10n.calendarWhosAroundFreeAllDay,
          AroundStatus.away => l10n.calendarWhosAroundAway,
          AroundStatus.notSharing => l10n.calendarWhosAroundNotSharing,
          AroundStatus.busy => m.busyUntil != null
              ? l10n.calendarWhosAroundBusyUntil(fmt.format(m.busyUntil!))
              : m.freeFrom != null
                  ? l10n.calendarWhosAroundFreeFrom(fmt.format(m.freeFrom!))
                  : l10n.calendarWhosAroundBusyFrom(fmt.format(m.busyFrom!)),
        };
    String? detail(MemberAround m) => m.status == AroundStatus.busy
        ? l10n.calendarWhosAroundBusy(m.busy
            .map((r) => l10n.calendarExternalTimeRange(
                fmt.format(r.start), fmt.format(r.end)))
            .join(', '))
        : null;

    final e = evening;
    final summary = e == null
        ? null
        : switch ((e.kind, e.onlySharers)) {
            (EveningKind.freeAllEvening, false) =>
              l10n.calendarWhosAroundEveningAll,
            (EveningKind.freeAllEvening, true) =>
              l10n.calendarWhosAroundSharersEveningAll,
            (EveningKind.freeFrom, false) =>
              l10n.calendarWhosAroundEveningFrom(fmt.format(e.from!)),
            (EveningKind.freeFrom, true) =>
              l10n.calendarWhosAroundSharersEveningFrom(fmt.format(e.from!)),
            (EveningKind.freeBetween, false) =>
              l10n.calendarWhosAroundEveningBetween(
                  fmt.format(e.from!), fmt.format(e.until!)),
            (EveningKind.freeBetween, true) =>
              l10n.calendarWhosAroundSharersEveningBetween(
                  fmt.format(e.from!), fmt.format(e.until!)),
            (EveningKind.notEveryoneFree, false) =>
              l10n.calendarWhosAroundEveningNone,
            (EveningKind.notEveryoneFree, true) =>
              l10n.calendarWhosAroundSharersEveningNone,
          };
    final eveningFree = e != null && e.kind != EveningKind.notEveryoneFree;

    final header = Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              l10n.calendarWhosAroundTitle(dayLabel),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ),
        IconButton(
          key: const ValueKey('calendar-whos-around-toggle'),
          tooltip: expanded
              ? l10n.calendarWhosAroundCollapse
              : l10n.calendarWhosAroundExpand,
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          icon: AppIcon(name: expanded ? 'chevronUp' : 'chevronDown'),
          onPressed: onToggle,
        ),
      ],
    );

    final summaryLine = summary == null
        ? null
        : Semantics(
            liveRegion: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppIcon(
                  name: eveningFree ? 'checkCircle' : 'clockOutline',
                  size: 18,
                  color: _aroundColor(context,
                      eveningFree ? AroundStatus.free : AroundStatus.busy),
                ),
                const SizedBox(width: MitlistSpacing.xs),
                Expanded(
                  child: Text(
                    summary,
                    key: const ValueKey('calendar-whos-around-evening'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          );

    // Compact: one row of badges, each marked with its status colour and
    // announced with the person's status.
    final compact = InkWell(
      onTap: onToggle,
      excludeFromSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.xs),
        child: Wrap(
          spacing: MitlistSpacing.sm,
          runSpacing: MitlistSpacing.xs,
          children: [
            for (final m in listed)
              Semantics(
                key: ValueKey('whos-around-badge-${m.userId}'),
                container: true,
                label: '${nameFor(m.userId)}: ${status(m)}',
                excludeSemantics: true,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    _PersonBadge(
                        userId: m.userId,
                        letters: badgeLettersFor(m.userId),
                        roster: roster,
                        drawIn: drawIn.contains(m.userId)),
                    Positioned(
                      right: -3,
                      bottom: -3,
                      child: Container(
                        width: 11,
                        height: 11,
                        decoration: BoxDecoration(
                          color: _aroundColor(context, m.status),
                          border: Border.all(color: cs.surface, width: 2),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );

    final full = <Widget>[
      for (final m in listed)
        Semantics(
          label: [
            nameFor(m.userId),
            status(m),
            if (detail(m) != null) detail(m)
          ].join(', '),
          excludeSemantics: true,
          child: Padding(
            padding: const EdgeInsets.only(top: MitlistSpacing.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _PersonBadge(
                    userId: m.userId,
                    letters: badgeLettersFor(m.userId),
                    roster: roster,
                    drawIn: drawIn.contains(m.userId)),
                const SizedBox(width: MitlistSpacing.sm),
                Expanded(
                  flex: 4,
                  child: Padding(
                    padding:
                        const EdgeInsets.only(top: MitlistSpacing.space0_5),
                    child: Text(
                      nameFor(m.userId),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ),
                const SizedBox(width: MitlistSpacing.sm),
                // The status column: every status starts at the same x.
                Expanded(
                  flex: 5,
                  child: Padding(
                    padding:
                        const EdgeInsets.only(top: MitlistSpacing.space0_5),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: MitlistSpacing.sm,
                              height: MitlistSpacing.sm,
                              color: _aroundColor(context, m.status),
                            ),
                            const SizedBox(width: MitlistSpacing.xs),
                            Expanded(
                              child: Text(
                                status(m),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: m.status == AroundStatus.notSharing
                                      ? cs.onSurfaceVariant
                                      : cs.onSurface,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (detail(m) != null)
                          Padding(
                            padding: const EdgeInsets.only(
                                left: MitlistSpacing.sm + MitlistSpacing.xs),
                            child: Text(
                              detail(m)!,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: MitlistTypography.labelXSmall(
                                  color: cs.onSurfaceVariant),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      const SizedBox(height: MitlistSpacing.sm),
      Text(
        l10n.calendarWhosAroundTapHint,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: MitlistTypography.labelXSmall(color: cs.onSurfaceVariant),
      ),
    ];

    return AppCard(
      key: const ValueKey('calendar-whos-around'),
      variant: AppCardVariant.outlined,
      padding: AppCardPadding.sm,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          if (summaryLine != null) summaryLine,
          const SizedBox(height: MitlistSpacing.xs),
          if (expanded) ...full else compact,
          if (othersLine != null) othersLine,
        ],
      ),
    );
  }
}

/// First run: nobody in the household shares a calendar yet. The tab's
/// first-visit line (D-79): one sentence, one way in, a quiet dismiss.
class _ShareCalendarHint extends StatelessWidget {
  const _ShareCalendarHint({required this.onOpen, required this.onDismiss});

  final VoidCallback onOpen;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return TabIntroLine(
      key: const ValueKey('calendar-share-hint'),
      text: l10n.tabIntroCalendar,
      onDismiss: onDismiss,
      action: AppButton(
        text: l10n.calendarShareHintAction,
        variant: AppButtonVariant.outline,
        size: AppButtonSize.sm,
        icon: AppIcon(
          name: 'calendarDays',
          size: 16,
          color: Theme.of(context).colorScheme.onSurface,
        ),
        onPressed: onOpen,
      ),
    );
  }
}

/// A quiet row, not a button: the day has no meal yet.
class _PlanMealRow extends StatelessWidget {
  final VoidCallback onTap;
  const _PlanMealRow({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return AppTap(
      ink: true,
      inkRadius: BorderRadius.circular(MitlistTheme.radiusSm),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            AppIcon(name: 'plus', size: 16, color: muted),
            const SizedBox(width: MitlistSpacing.sm),
            Flexible(
              child: Text(
                AppLocalizations.of(context)!.calendarPlanMeal,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context)
                    .textTheme
                    .labelLarge
                    ?.copyWith(color: muted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Whose turn a chore is, at the end of its line.
class _EventWho extends StatelessWidget {
  const _EventWho(this.name);

  final String name;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 120),
        child: Text(
          name.trim().split(RegExp(r'\s+')).first,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: MitlistTypography.labelXSmall(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );
}

/// What an event is called. A chore is marked in the colour of whose turn it
/// is and crossed off once it is done, as on the Chores tab.
class _EventName extends StatelessWidget {
  const _EventName({
    required this.event,
    required this.name,
    required this.style,
    required this.roster,
  });

  final CalendarEvent event;
  final String name;
  final TextStyle style;
  final List<String> roster;

  @override
  Widget build(BuildContext context) {
    final chore = event.chore;
    if (chore == null || !roster.contains(chore.userId)) {
      return Text(
        name,
        style: style,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }
    final theme = Theme.of(context);
    final done = chore.status == 'completed';
    final marker = MarkerInk.of(chore.userId, theme: theme, roster: roster);
    return MarkedName(
      name: name,
      style: style,
      marker: done ? marker.faded(theme) : marker,
      crossed: done,
      pen: LineInk.of(
        makerId: chore.userId,
        meId: null,
        roster: roster,
        theme: theme,
      ),
    );
  }
}

class _EventRow extends StatelessWidget {
  final CalendarEvent event;

  /// Whose turn a chore is; null for everything else.
  final String? who;
  final VoidCallback? onTap;

  final List<String> roster;

  const _EventRow({
    required this.event,
    required this.roster,
    this.who,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final visual = _eventVisual(context, event.type);
    final icon = visual.icon;
    final color = visual.color;
    final label = _eventLabel(event, l10n);

    return Padding(
      padding: EdgeInsets.zero,
      child: AppTap(
        ink: true,
        inkRadius: BorderRadius.circular(MitlistTheme.radiusSm),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: MitlistSpacing.space11),
          padding: const EdgeInsets.symmetric(
            vertical: MitlistSpacing.xs,
            horizontal: MitlistSpacing.xs,
          ),
          child: Row(
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: MitlistSpacing.sm),
              Expanded(
                child: _EventName(
                  event: event,
                  name: _eventTitle(event, l10n).isNotEmpty
                      ? _eventTitle(event, l10n)
                      : label,
                  style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontWeight: FontWeight.w500,
                      ),
                  roster: roster,
                ),
              ),
              if (event.type == CalendarEventType.mealPlan &&
                  event.mealPlan?.entry is RecipeMeal)
                Text(
                  l10n.calendarServingsPpl(event.mealPlan!.servings),
                  style: MitlistTypography.labelXSmall(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              if (who case final who?) _EventWho(who),
              if (event.type == CalendarEventType.recurringExpense &&
                  event.recurringExpense != null)
                MoneyText(
                  formatCurrency(
                    event.recurringExpense!.amount,
                    event.recurringExpense!.currency,
                  ),
                  style: MitlistTypography.money(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    weight: FontWeight.w500,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A single calendar view-mode tab. Keeps a 44px touch target, gives ink
/// feedback on press, and exposes button/selected state to assistive tech.
class _ViewTab extends StatelessWidget {
  final String label;
  final String semanticLabel;
  final bool selected;
  final VoidCallback onTap;

  const _ViewTab({
    required this.label,
    required this.semanticLabel,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color =
        selected ? MitlistTones.of(context).primaryText : cs.onSurfaceVariant;

    return AppTap(
      selected: selected,
      label: semanticLabel,
      onTap: onTap,
      ink: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? cs.primary : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: color,
              ),
        ),
      ),
    );
  }
}
