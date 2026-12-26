import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/calendar_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'dart:async';

import 'package:mitlist/models/external_calendar_models.dart';
import 'package:mitlist/models/meal_plan_models.dart';
import 'package:mitlist/providers/calendar_provider.dart';
import 'package:mitlist/providers/external_calendar_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show sseServiceProvider;
import 'package:mitlist/providers/presence_provider.dart'
    show boardMembersProvider;
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/screens/calendar/calendar_screen.dart';
import 'package:mitlist/widgets/app_icon.dart';
import 'package:mitlist/widgets/week_day_head.dart';
import 'package:mitlist/widgets/skeleton.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/a11y.dart';

class _FakeSse extends SseService {
  final _ctrl = StreamController<SseEvent>.broadcast();
  @override
  Future<void> connect(String groupId) async {}

  @override
  Stream<SseEvent> get events => _ctrl.stream;

  void emit(SseEvent e) => _ctrl.add(e);

  @override
  void dispose() {
    _ctrl.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  const groupId = '11111111-1111-1111-1111-111111111111';

  Group group() => Group(
        id: groupId,
        name: 'Home',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

  CalendarEvent todayEvent() => CalendarEvent(
        id: 'e1',
        type: CalendarEventType.chore,
        title: 'Team dinner',
        date: DateTime.now(),
        groupId: groupId,
      );

  // Someone in the household shares a calendar with it (no first-run hint).
  final sharing = [
    const CalendarConnection(
      id: 'c1',
      kind: CalendarConnectionKind.ics,
      name: 'Work',
      calendars: [
        ExternalCalendar(
          id: 'k1',
          externalId: 'x',
          name: 'Work',
          shares: [
            CalendarShare(groupId: groupId, visibility: ShareVisibility.busy),
          ],
        ),
      ],
    ),
  ];

  late _FakeSse sse;
  late int fetches;
  late List<CalendarRange> ranges;

  Future<void> pumpCalendar(
    WidgetTester tester, {
    required List<CalendarEvent> events,
    List<CalendarConnection>? connections,
    bool largeTextGerman = false,
    List<GroupMemberProfile> members = const [
      GroupMemberProfile(userId: 'me', displayName: 'Mia', role: 'owner'),
      GroupMemberProfile(userId: 'sam', displayName: 'Sam Lee', role: 'member'),
      GroupMemberProfile(userId: 'ana', displayName: 'Ana', role: 'member'),
      GroupMemberProfile(userId: 'kim', displayName: 'Kim', role: 'member'),
    ],
    Locale? locale,
    Size size = const Size(1200, 2000),
  }) async {
    sse = _FakeSse();
    fetches = 0;
    ranges = [];
    if (largeTextGerman) {
      useSmallPhone(tester);
    } else {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cachedGroupsProvider.overrideWith((ref) async => [group()]),
          calendarEventsProvider.overrideWith((ref, range) async {
            fetches++;
            ranges.add(range);
            return events;
          }),
          sseServiceProvider.overrideWithValue(sse),
          boardMembersProvider.overrideWith((ref, id) async => members),
          currentUserIdProvider.overrideWith((ref) async => 'me'),
          calendarConnectionsProvider
              .overrideWith((ref) async => connections ?? sharing),
        ],
        child: MaterialApp(
          theme: largeTextGerman ? MitlistTheme.light : null,
          locale: locale ?? (largeTextGerman ? a11yLocale : null),
          builder: largeTextGerman ? largeText : null,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const CalendarScreen(),
        ),
      ),
    );
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('the agenda starts today: days already past are not listed', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'calendar_view_mode': 'agenda'});
    final now = DateTime.now();
    await pumpCalendar(
      tester,
      events: [
        CalendarEvent(
          id: 'past',
          type: CalendarEventType.chore,
          title: 'Last month bins',
          date: now.subtract(const Duration(days: 12)),
          groupId: groupId,
        ),
        CalendarEvent(
          id: 'soon',
          type: CalendarEventType.chore,
          title: 'Water the plants',
          date: now.add(const Duration(days: 2)),
          groupId: groupId,
        ),
      ],
    );

    expect(find.text('Water the plants'), findsOneWidget);
    expect(find.text('Last month bins'), findsNothing);
  });

  testWidgets('360 dp, 200 % text, German: fits, targets 44 dp, labelled',
      (tester) async {
    await pumpCalendar(tester, events: [todayEvent()], largeTextGerman: true);
    await expectAccessibleTapTargets(tester);
  });

  testWidgets('360 dp, 200 % text: the title is whole in every language',
      (tester) async {
    await tester.runAsync(loadAppFonts);
    for (final locale in AppLocalizations.supportedLocales) {
      await tester.pumpWidget(const SizedBox());
      await pumpCalendar(tester,
          events: const [], largeTextGerman: true, locale: locale);
      // As on a phone, with a page to go back to.
      unawaited(tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .push(MaterialPageRoute(builder: (_) => const CalendarScreen())));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final l10n = await AppLocalizations.delegate.load(locale);
      final title = tester.renderObject<RenderParagraph>(find.descendant(
          of: find.byType(AppBar).last,
          matching: find.text(l10n.calendarAppBarTitle)));
      expect(title.getMaxIntrinsicWidth(double.infinity),
          lessThanOrEqualTo(title.size.width + 0.01),
          reason: '$locale');
      expect(
          find.byTooltip(l10n.calendarToday).evaluate().isNotEmpty ||
              find.text(l10n.calendarToday).evaluate().isNotEmpty,
          isTrue);
    }
  });

  // A meal from a housemate's private recipe has no title: it is named by its
  // meal in the reader's language, never by the slot's code ("dinner").
  testWidgets('a meal without a title is named by its meal, in German',
      (tester) async {
    CalendarEvent meal(String id, String slot) => CalendarEvent(
          id: id,
          type: CalendarEventType.mealPlan,
          title: '',
          date: DateTime.now(),
          groupId: groupId,
          mealPlan: CalendarMealPlan(
            mealPlanId: id,
            slot: slot,
            entry: RecipeMeal('r-$id'),
            servings: 2,
          ),
        );
    await pumpCalendar(
      tester,
      events: [meal('m1', 'dinner'), meal('m2', 'snack')],
      locale: const Locale('de'),
    );

    expect(find.text('Abendessen'), findsWidgets);
    expect(find.text('Mahlzeit'), findsWidgets);
    expect(find.text('dinner'), findsNothing);
    expect(find.text('snack'), findsNothing);
  });

  testWidgets('renders the loaded events (week view, no lingering skeleton)', (
    tester,
  ) async {
    await pumpCalendar(tester, events: [todayEvent()]);

    expect(find.text('Team dinner'), findsWidgets);
    expect(find.byType(AppSkeleton), findsNothing);
  });

  testWidgets('navigating weeks keeps last data visible instead of blanking',
      (tester) async {
    await pumpCalendar(tester, events: [todayEvent()]);
    expect(find.text('Team dinner'), findsWidgets);

    final l10n = AppLocalizations.of(
      tester.element(find.byType(CalendarScreen)),
    )!;

    // Previous week: the range key changes and refetches, but the screen must
    // never fall back to skeletons (the regression this refactor fixed).
    await tester.tap(find.byTooltip(l10n.calendarPreviousWeek));
    await tester.pump();
    expect(find.byType(AppSkeleton), findsNothing);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // Back to the current week — event is in range again.
    await tester.tap(find.byTooltip(l10n.calendarNextWeek));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Team dinner'), findsWidgets);
  });

  testWidgets('the weeks either side are fetched before a swipe needs them',
      (tester) async {
    await pumpCalendar(tester, events: [todayEvent()]);

    final weeks = [for (final r in ranges) r.from]..sort();
    expect(weeks, hasLength(3));
    expect(
        weeks.first, DateTime(weeks[1].year, weeks[1].month, weeks[1].day - 7));
    expect(
        weeks.last, DateTime(weeks[1].year, weeks[1].month, weeks[1].day + 7));
  });

  String hm(int hour) => DateFormat.jm('en').format(DateTime(2026, 1, 1, hour));

  DateTime today0() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  CalendarEvent shared(
    String id,
    String user, {
    required DateTime start,
    required DateTime end,
    String title = '',
    bool busyOnly = true,
    bool allDay = false,
    bool free = false,
  }) =>
      CalendarEvent.fromJson({
        'id': id,
        'type': 'external_event',
        'title': title,
        'date': (allDay
                ? DateTime.utc(start.year, start.month, start.day)
                : start.toUtc())
            .toIso8601String(),
        'group_id': groupId,
        'external': {
          'user_id': user,
          'starts_at': (allDay
                  ? DateTime.utc(start.year, start.month, start.day)
                  : start.toUtc())
              .toIso8601String(),
          'ends_at': (allDay
                  ? DateTime.utc(end.year, end.month, end.day)
                  : end.toUtc())
              .toIso8601String(),
          'all_day': allDay,
          'busy_only': busyOnly,
          'free': free,
        },
      });

  testWidgets('a busy-only block shows who and "Busy", never a title',
      (tester) async {
    final t = today0();
    await pumpCalendar(tester, events: [
      shared('ext:1', 'sam',
          start: t.add(const Duration(hours: 18)),
          end: t.add(const Duration(hours: 20)),
          // Even if a title slipped into the payload, busy-only hides it.
          title: 'Job interview'),
    ]);
    expect(find.textContaining('Job interview'), findsNothing);
    expect(find.textContaining('Busy'), findsWidgets);
    expect(find.textContaining('Sam Lee'), findsWidgets);
    expect(find.textContaining('${hm(18)} – ${hm(20)}'), findsWidgets);
  });

  testWidgets('a block shared with titles shows its title', (tester) async {
    final t = today0();
    await pumpCalendar(tester, events: [
      shared('ext:1', 'sam',
          start: t.add(const Duration(hours: 18)),
          end: t.add(const Duration(hours: 20)),
          title: 'Climbing',
          busyOnly: false),
    ]);
    expect(find.textContaining('Climbing'), findsWidgets);
  });

  testWidgets('a multi-day event shows on each day it covers', (tester) async {
    final t = today0();
    // en_US weeks start on Sunday.
    final ws = t.subtract(Duration(days: t.weekday % 7));
    await pumpCalendar(tester, events: [
      shared('ext:trip', 'ana',
          start: ws,
          end: ws.add(const Duration(days: 3)),
          allDay: true,
          title: 'Lisbon',
          busyOnly: false),
    ]);
    expect(find.textContaining('Lisbon'), findsNWidgets(3));
    expect(find.textContaining('All day'), findsNWidgets(3));
  });

  testWidgets('free events are drawn lighter and marked free', (tester) async {
    final t = today0();
    await pumpCalendar(tester, events: [
      shared('ext:1', 'sam',
          start: t.add(const Duration(hours: 9)),
          end: t.add(const Duration(hours: 10)),
          title: 'Birthday',
          busyOnly: false,
          free: true),
    ]);
    expect(find.textContaining('· free'), findsOneWidget);
  });

  testWidgets('free time without a title is not shown as "Busy · free"',
      (tester) async {
    await pumpCalendar(tester, events: [
      shared('ext:1', 'sam',
          start: today0(),
          end: today0().add(const Duration(days: 1)),
          allDay: true,
          free: true),
    ]);
    expect(find.textContaining('Busy'), findsNothing);
    expect(find.textContaining('All day'), findsNothing);
    // Nothing else that week: the screen says so instead.
    expect(find.text('Nothing ahead'), findsOneWidget);
  });

  /// A day of the current week that is not today (statuses for today
  /// depend on the clock).
  DateTime otherDay() {
    final t = today0();
    final ws = t.subtract(Duration(days: t.weekday % 7));
    return t == ws ? ws.add(const Duration(days: 1)) : ws;
  }

  Future<void> selectDay(WidgetTester tester, DateTime day) async {
    await tester.tap(find.text(DateFormat.EEEE('en').format(day)));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets("who's around: free from, away, not sharing, and the evening",
      (tester) async {
    final d = otherDay();
    await pumpCalendar(tester, events: [
      shared('ext:1', 'sam',
          start: d.add(const Duration(hours: 18)),
          end: d.add(const Duration(hours: 20))),
      shared('ext:2', 'ana',
          start: d, end: d.add(const Duration(days: 1)), allDay: true),
    ]);
    await selectDay(tester, d);
    final card = find.byKey(const ValueKey('calendar-whos-around'));
    expect(card, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('calendar-whos-around-toggle')));
    await tester.pump();
    Finder inCard(String text) =>
        find.descendant(of: card, matching: find.textContaining(text));
    expect(inCard("Who's around"), findsOneWidget);
    expect(inCard('Free from ${hm(20)}'), findsOneWidget);
    expect(inCard('Busy ${hm(18)} – ${hm(20)}'), findsOneWidget);
    expect(inCard('Away all day'), findsOneWidget);
    // The viewer shares a calendar here too and has nothing on.
    expect(inCard('You'), findsOneWidget);
    expect(inCard('Free all day'), findsOneWidget);
    // Kim shares nothing: never counted as free.
    expect(inCard('Nothing known'), findsOneWidget);
    expect(inCard('Not everyone who shares is free in the evening'),
        findsOneWidget);
  });

  testWidgets("who's around leaves out someone who has left", (tester) async {
    final d = otherDay();
    await pumpCalendar(
      tester,
      events: [
        shared('ext:1', 'sam',
            start: d.add(const Duration(hours: 18)),
            end: d.add(const Duration(hours: 20))),
      ],
      members: [
        const GroupMemberProfile(
            userId: 'me', displayName: 'Mia', role: 'owner'),
        const GroupMemberProfile(
            userId: 'sam', displayName: 'Sam Lee', role: 'member'),
        const GroupMemberProfile(
            userId: 'kim', displayName: 'Kim', role: 'member'),
        GroupMemberProfile(
          userId: 'pat',
          displayName: 'Pat Gone',
          role: 'member',
          leftAt: DateTime.utc(2026, 3, 1),
        ),
      ],
    );
    await selectDay(tester, d);
    final card = find.byKey(const ValueKey('calendar-whos-around'));
    await tester.tap(find.byKey(const ValueKey('calendar-whos-around-toggle')));
    await tester.pump();
    Finder inCard(String text) =>
        find.descendant(of: card, matching: find.textContaining(text));
    expect(inCard('Pat'), findsNothing);
    expect(inCard('Nothing known'), findsOneWidget,
        reason: 'only Kim, who still lives here');
  });

  testWidgets("a big household's who's around lists the people who share",
      (tester) async {
    final d = otherDay();
    await pumpCalendar(
      tester,
      events: [
        shared('ext:1', 'sam',
            start: d.add(const Duration(hours: 18)),
            end: d.add(const Duration(hours: 20))),
      ],
      members: [
        const GroupMemberProfile(
            userId: 'me', displayName: 'Mia', role: 'owner'),
        const GroupMemberProfile(
            userId: 'sam', displayName: 'Sam Lee', role: 'member'),
        for (var i = 0; i < 38; i++)
          GroupMemberProfile(
              userId: 'p$i', displayName: 'Person $i', role: 'member'),
      ],
    );
    await selectDay(tester, d);
    final card = find.byKey(const ValueKey('calendar-whos-around'));
    Finder inCard(String text) =>
        find.descendant(of: card, matching: find.textContaining(text));
    // Compact: a badge for each person who shares, not 40.
    expect(
        find.descendant(
            of: card,
            matching: find.byWidgetPredicate((w) =>
                w.key is ValueKey<String> &&
                (w.key as ValueKey<String>)
                    .value
                    .startsWith('whos-around-badge-'))),
        findsNWidgets(2));
    expect(inCard('Nothing known about 38 more'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('calendar-whos-around-toggle')));
    await tester.pump();
    expect(find.text('Nothing known'), findsNothing);
    expect(inCard('Person 3'), findsNothing);
    expect(inCard('Nothing known about 38 more'), findsOneWidget);
  });

  testWidgets('the week stays where the person scrolled it when it resizes',
      (tester) async {
    await pumpCalendar(tester,
        events: [todayEvent()], size: const Size(400, 700));
    final list = find.byType(ListView).last;
    ScrollPosition position() => tester
        .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)).first)
        .position;
    expect(position().maxScrollExtent, greaterThan(0),
        reason: 'the week does not fit, so it scrolls');
    // Away from wherever it opened (on today's card).
    await tester.drag(list, Offset(0, position().pixels > 0 ? 160 : -160));
    await tester.pumpAndSettle();
    final scrolled = position().pixels;

    // Who's around, pinned above the week, grows and shrinks again.
    await tester.tap(find.byKey(const ValueKey('calendar-whos-around-toggle')));
    await tester.pump();
    await tester.pump();
    expect(position().pixels, scrolled);
    await tester.tap(find.byKey(const ValueKey('calendar-whos-around-toggle')));
    await tester.pump();
    await tester.pump();
    expect(position().pixels, scrolled);
  });

  testWidgets('a full week opens with a whole day at its top, today in sight',
      (tester) async {
    // Whichever weekday this runs on: late in the week today cannot reach
    // the top, and an earlier day stood there cut in two.
    await pumpCalendar(tester,
        events: [
          for (var d = -6; d <= 6; d++)
            for (var i = 0; i < 3; i++)
              CalendarEvent(
                id: '$d-$i',
                type: CalendarEventType.chore,
                title: d == 0 ? 'Today $i' : 'Day $d, $i',
                date: DateTime.now().add(Duration(days: d)),
                groupId: groupId,
              ),
        ],
        size: const Size(400, 700));
    final list = tester.getRect(find.byType(ListView).last);
    final heads = [
      for (final e in find.byType(WeekDayHead).evaluate())
        tester.getRect(find.byWidget(e.widget)),
    ];
    final first = heads.where((r) => r.bottom > list.top).first;
    expect(first.top, greaterThanOrEqualTo(list.top - 0.5));
    expect(first.top - list.top, lessThan(32),
        reason: 'no row of the day before above it');
    expect(tester.getRect(find.text('Today 0')).bottom,
        lessThanOrEqualTo(list.bottom));
  });

  for (final width in [360.0, 900.0]) {
    testWidgets('the month: each letter stands over its days at $width',
        (tester) async {
      await pumpCalendar(tester,
          events: [todayEvent()], size: Size(width, 900));
      await tester.tap(find.text('Month').first);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      double middle(Finder f) => tester.getCenter(f).dx;
      final letters = [
        for (final e in find
            .descendant(
                of: find.byKey(const ValueKey('calendar-month-letters')),
                matching: find.byType(Text))
            .evaluate())
          middle(find.byWidget(e.widget)),
      ]..sort();
      final days = [for (var d = 8; d <= 14; d++) middle(find.text('$d'))]
        ..sort();
      expect(letters, hasLength(7));
      for (var i = 0; i < 7; i++) {
        expect(letters[i], moreOrLessEquals(days[i], epsilon: 0.5));
      }
    });
  }

  testWidgets('back from the month, the week opens on today again',
      (tester) async {
    await pumpCalendar(tester,
        events: [todayEvent()], size: const Size(400, 700));
    ScrollPosition position() => tester
        .state<ScrollableState>(find
            .descendant(
                of: find.byType(ListView).last,
                matching: find.byType(Scrollable))
            .first)
        .position;
    final onToday = position().pixels;

    await tester.tap(find.text('Month').first);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.tap(find.text('Week').first);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(position().pixels, onToday);
  });

  // Run under TZ=America/New_York (or any zone that changes its clocks on
  // a Sunday) to see it; in UTC it passes either way.
  testWidgets('a week the clocks change in shows every day', (tester) async {
    await pumpCalendar(tester, events: [
      CalendarEvent(
        id: 'dst',
        type: CalendarEventType.chore,
        title: 'Monday after the clock change',
        date: DateTime(2027, 3, 15, 12),
        groupId: groupId,
      ),
    ]);
    for (var i = 0;
        i < 80 && find.textContaining('Mar 14').evaluate().isEmpty;
        i++) {
      await tester.tap(find.byTooltip('Next week'));
      await tester.pump(const Duration(milliseconds: 200));
    }
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.textContaining('Mar 14'), findsWidgets);
    expect(find.text('Monday after the clock change'), findsOneWidget);
  });

  testWidgets('another week opens at its first day; back, on today again',
      (tester) async {
    await pumpCalendar(tester,
        events: [todayEvent()], size: const Size(400, 700));
    ScrollPosition position() => tester
        .state<ScrollableState>(find
            .descendant(
                of: find.byType(ListView).last,
                matching: find.byType(Scrollable))
            .first)
        .position;
    final onToday = position().pixels;
    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    await tester.tap(find.byTooltip('Next week'));
    await settle();
    expect(position().pixels, 0);

    await tester.tap(find.byTooltip('Previous week'));
    await settle();
    expect(position().pixels, onToday);
  });

  testWidgets('a mouse wheel moves the week for good too', (tester) async {
    await pumpCalendar(tester,
        events: [todayEvent()], size: const Size(400, 700));
    final list = find.byType(ListView).last;
    ScrollPosition position() => tester
        .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)).first)
        .position;
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    pointer.hover(tester.getCenter(list));
    await tester.sendEventToBinding(
        pointer.scroll(Offset(0, position().pixels > 0 ? -160 : 160)));
    await tester.pumpAndSettle();
    final scrolled = position().pixels;

    await tester.tap(find.byKey(const ValueKey('calendar-whos-around-toggle')));
    await tester.pump();
    await tester.pump();
    expect(position().pixels, scrolled);
  });

  testWidgets("who's around says when everyone who shares is free",
      (tester) async {
    final d = otherDay();
    await pumpCalendar(tester, events: [
      shared('ext:1', 'sam',
          start: d.add(const Duration(hours: 17)),
          end: d.add(const Duration(hours: 19))),
    ]);
    await selectDay(tester, d);
    expect(find.text('Everyone who shares is free from ${hm(19)}'),
        findsOneWidget);
  });

  testWidgets('the selected day is marked and announced as selected',
      (tester) async {
    final d = otherDay();
    await pumpCalendar(tester, events: [
      shared('ext:1', 'sam',
          start: d.add(const Duration(hours: 9)),
          end: d.add(const Duration(hours: 10))),
    ]);
    await selectDay(tester, d);
    final header = find.ancestor(
      of: find.text(DateFormat.EEEE('en').format(d)),
      matching: find.byWidgetPredicate(
          (w) => w is Semantics && (w.properties.selected ?? false)),
    );
    expect(header, findsWidgets);
  });

  testWidgets('a calendar:external_changed event refetches', (tester) async {
    await pumpCalendar(tester, events: [todayEvent()]);
    final before = fetches;
    sse.emit(const SseEvent(
        type: 'calendar:external_changed',
        groupId: groupId,
        payload: {'user_id': 'sam'}));
    sse.emit(const SseEvent(
        type: 'calendar:external_changed',
        groupId: 'another-group',
        payload: {'user_id': 'sam'}));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(fetches, before + 1);
  });

  testWidgets('first run: a hint leads to shared calendars; Not now hides it',
      (tester) async {
    await pumpCalendar(tester, events: [todayEvent()], connections: const []);
    expect(find.byKey(const ValueKey('calendar-share-hint')), findsOneWidget);
    await tester.tap(find.byTooltip('Not now'));
    await tester.pump();
    expect(find.byKey(const ValueKey('calendar-share-hint')), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('calendar_share_hint_dismissed'), isTrue);
  });

  testWidgets('alone in the household: no hint to share a calendar', (
    tester,
  ) async {
    await pumpCalendar(
      tester,
      events: [todayEvent()],
      connections: const [],
      members: const [
        GroupMemberProfile(userId: 'me', displayName: 'Mia', role: 'owner'),
      ],
    );
    expect(find.text('Week'), findsOneWidget);
    expect(find.byKey(const ValueKey('calendar-share-hint')), findsNothing);
  });

  testWidgets('no hint once someone in the household shares', (tester) async {
    final t = today0();
    await pumpCalendar(tester, connections: const [], events: [
      shared('ext:1', 'sam',
          start: t.add(const Duration(hours: 18)),
          end: t.add(const Duration(hours: 20))),
    ]);
    expect(find.byKey(const ValueKey('calendar-share-hint')), findsNothing);
  });

  testWidgets("who's around is compact by default, badges say each status",
      (tester) async {
    final semantics = tester.ensureSemantics();
    final d = otherDay();
    await pumpCalendar(tester, events: [
      shared('ext:1', 'sam',
          start: d.add(const Duration(hours: 18)),
          end: d.add(const Duration(hours: 20))),
      shared('ext:2', 'ana',
          start: d, end: d.add(const Duration(days: 1)), allDay: true),
    ]);
    await selectDay(tester, d);
    final card = find.byKey(const ValueKey('calendar-whos-around'));
    // Compact: no per-person rows, at most about 130dp for these members.
    expect(find.descendant(of: card, matching: find.text('Sam Lee')),
        findsNothing);
    expect(tester.getSize(card).height, lessThanOrEqualTo(132));
    String badgeLabel(String id) => tester
        .getSemantics(find.byKey(ValueKey('whos-around-badge-$id')))
        .label;
    expect(badgeLabel('sam'), 'Sam Lee: Free from ${hm(20)}');
    expect(badgeLabel('ana'), 'Ana: Away all day');
    expect(badgeLabel('kim'), 'Kim: Nothing known');
    // The reader's own badge has their initial, not "You"'s.
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('whos-around-badge-me')),
            matching: find.text('M')),
        findsOneWidget);
    expect(find.byTooltip("Show everyone's times"), findsOneWidget);

    // Expand, then collapse again.
    await tester.tap(find.byKey(const ValueKey('calendar-whos-around-toggle')));
    await tester.pump();
    expect(find.descendant(of: card, matching: find.text('Sam Lee')),
        findsOneWidget);
    expect(find.byTooltip('Show less'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('calendar-whos-around-toggle')));
    await tester.pump();
    expect(find.descendant(of: card, matching: find.text('Sam Lee')),
        findsNothing);
    semantics.dispose();
  });

  testWidgets('the selected day carries the people mark', (tester) async {
    final t = today0();
    final d = otherDay();
    await pumpCalendar(tester, events: [
      shared('ext:1', 'sam',
          start: t.add(const Duration(hours: 9)),
          end: t.add(const Duration(hours: 10))),
      shared('ext:2', 'sam',
          start: d.add(const Duration(hours: 9)),
          end: d.add(const Duration(hours: 10))),
    ]);
    Finder markOn(DateTime day) => find.descendant(
          of: find.ancestor(
              of: find.text(DateFormat.EEEE('en').format(day)),
              matching: find.byType(WeekDayHead)),
          matching: find
              .byWidgetPredicate((w) => w is AppIcon && w.name == 'userGroup'),
        );
    // Today selected (the default).
    expect(markOn(t), findsOneWidget);
    // Another day selected: the mark moves there.
    await selectDay(tester, d);
    expect(markOn(d), findsOneWidget);
    expect(markOn(t), findsNothing);
  });

  testWidgets('a pinwall reminder opens the board on its note', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final reminder = CalendarEvent(
      id: 'pinwall_p1',
      type: CalendarEventType.pinwallReminder,
      title: 'Call the landlord',
      date: DateTime.now(),
      groupId: groupId,
      pinwallReminder: const CalendarPinwallReminder(
        postId: 'p1',
        userId: 'me',
        content: 'Call the landlord',
        sent: false,
      ),
    );
    final router = GoRouter(
      initialLocation: '/calendar',
      routes: [
        GoRoute(path: '/calendar', builder: (_, __) => const CalendarScreen()),
        GoRoute(
          path: '/home',
          name: 'home',
          builder: (_, __) => const Text('home'),
          routes: [
            GoRoute(
              path: 'pinwall',
              name: 'pinwallBoard',
              builder: (_, state) =>
                  Text('board ${state.uri.queryParameters['note']}'),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cachedGroupsProvider.overrideWith((ref) async => [group()]),
          calendarEventsProvider.overrideWith((ref, range) async => [reminder]),
          sseServiceProvider.overrideWithValue(_FakeSse()),
          boardMembersProvider.overrideWith((ref, id) async => const []),
          currentUserIdProvider.overrideWith((ref) async => 'me'),
          calendarConnectionsProvider.overrideWith((ref) async => sharing),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    await tester.tap(find.text('Call the landlord').first);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('board p1'), findsOneWidget);
  });

  testWidgets('a week still loading shows placeholders, not "nothing planned"',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var calls = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cachedGroupsProvider.overrideWith((ref) async => [group()]),
          // This week answers; every other week is still on its way.
          calendarEventsProvider.overrideWith((ref, range) {
            calls++;
            if (calls == 1) return Future.value([todayEvent()]);
            return Completer<List<CalendarEvent>>().future;
          }),
          sseServiceProvider.overrideWithValue(_FakeSse()),
          boardMembersProvider.overrideWith((ref, id) async => const []),
          currentUserIdProvider.overrideWith((ref) async => 'me'),
          calendarConnectionsProvider.overrideWith((ref) async => sharing),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const CalendarScreen(),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final l10n =
        AppLocalizations.of(tester.element(find.byType(CalendarScreen)))!;
    expect(find.text('Team dinner'), findsWidgets);

    await tester.tap(find.byTooltip(l10n.calendarNextWeek));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text(l10n.calendarNothingAhead), findsNothing);
    expect(find.byType(AppSkeleton), findsWidgets);
  });
}
