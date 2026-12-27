import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/list_provider.dart' show appDatabaseProvider;
import 'package:mitlist/sheets/area_week_sheet.dart';
import 'package:mitlist/sheets/chore_turn_sheet.dart';
import 'package:mitlist/sheets/cleaning_plan_sheet.dart';
import 'package:mitlist/widgets/app_button.dart';
import 'package:mitlist/widgets/chores/plan_table.dart';

import '../../support/cleaning_home.dart';
import 'support/chores_harness.dart';

const _members = {
  'me': 'Bo Meyer',
  'ana': 'Ana Silva',
  'ben': 'Ben Okoro',
  'jonas': 'Jonas Weber',
  'mia': 'Mia Rossi',
  'lea': 'Lea Brandt',
};

final _kitchen = CleaningHome.area(0), _bath = CleaningHome.area(1);

/// The cleaning plan as it is lived with, over the app's own repository and
/// database: made, done, swapped, changed and stopped, each with what the tab
/// says afterwards (plans/076).
void main() {
  final h = ChoresHarness();
  late CleaningHome home;
  var taps = 0;

  Future<void> open(
    WidgetTester tester, {
    int people = 4,
    Map<String, List<String>> areas = CleaningHome.areas,
    List<Map<String, dynamic>> chores = const [],
    int ago = 2,
    int days = 7,
    int every = 1,
    bool share = false,
    List<MemberAway> away = const [],
    List<String> takes = const [],
    Future<void> Function()? before,
    bool plans = true,
    Size size = const Size(390, 1200),
    Locale? locale,
    double scale = 1,
    bool still = false,
  }) async {
    final living = _members.keys.take(people).toList();
    home = CleaningHome(living: living, chores: chores);
    await home.open(
        areas: areas,
        ago: ago,
        days: days,
        every: every,
        share: share,
        away: away,
        takes: takes);
    await before?.call();
    taps = 0;
    await h.pump(
      tester,
      userId: 'me',
      chores: const [],
      choreRepo: home.repo,
      plans: plans,
      size: size,
      locale: locale,
      textScale: scale,
      still: still,
      away: away,
      members: [
        for (final id in living)
          GroupMemberProfile(
              userId: id, displayName: _members[id]!, role: 'member'),
      ],
      overrides: [appDatabaseProvider.overrideWithValue(home.db)],
    );
    await h.settle(tester);
  }

  /// What the device's database answers, while the tab goes on.
  Future<T> got<T>(WidgetTester tester, Future<T> reading) async {
    late T answer;
    var read = false;
    unawaited(reading.then((a) {
      answer = a;
      read = true;
    }));
    for (var i = 0; !read && i < 500; i++) {
      await tester.pump(const Duration(milliseconds: 1));
    }
    return answer;
  }

  /// Lets what the tab started come to its end, before the test does.
  Future<void> end(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 12));
    unawaited(home.db.close());
    await tester.pump(const Duration(seconds: 1));
  }

  void flow(String name, Future<void> Function(WidgetTester tester) body) =>
      testWidgets(name, (tester) async {
        await body(tester);
        await end(tester);
      });

  Future<void> press(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what.first);
    await tester.pump();
    await tester.tap(what.first);
    await h.settle(tester);
    taps++;
  }

  Finder key(String name) => find.byKey(ValueKey(name));
  Finder cell(String area, int ahead) => key('plan-cell-$area-$ahead');
  Finder button(String text) => find.widgetWithText(AppButton, text);

  /// Whose badges stand in a week of an area, by their letters.
  List<String> badges(WidgetTester tester, String area, int ahead) => [
        for (final text in tester.widgetList<Text>(find.descendant(
            of: cell(area, ahead), matching: find.byType(Text))))
          text.data!,
      ];

  Future<void> undo(WidgetTester tester) async {
    await tester.tap(find.text(h.l10n.commonUndo).last);
    await h.settle(tester);
  }

  group('Making one', () {
    flow('in a home without chores leaves the note and the plan',
        (tester) async {
      await open(tester, areas: const {});
      expect(find.text(h.l10n.choreStarterOpen), findsOneWidget);
      await press(tester, find.text(h.l10n.planMake));
      await press(tester, button(h.l10n.planStart));
      expect(find.byType(PlanTable), findsOneWidget);
      expect(find.text(h.l10n.choreStarterOpen), findsNothing);
      await undo(tester);
      expect(find.byType(PlanTable), findsNothing);
      expect(find.text(h.l10n.choreStarterOpen), findsOneWidget);
    });

    flow('is two presses: it is there already, and says so', (tester) async {
      await open(tester, areas: const {}, chores: [
        choreJson('Bins'),
        choreJson('Clean the kitchen', due: 2, parts: ['Hob', 'Tiles']),
      ]);
      expect(find.text(h.l10n.planTab), findsNothing);
      await press(tester, find.text(h.l10n.planMake));
      expect(find.byType(CleaningPlanSheet), findsOneWidget);
      expect(find.text(h.l10n.planTakes('Clean the kitchen')), findsOneWidget);
      expect(find.text('Hob, Tiles'), findsOneWidget);
      await press(tester, button(h.l10n.planStart));
      expect(taps, 2);

      expect(find.text(h.l10n.planStarted), findsOneWidget);
      expect(find.byType(PlanTable), findsOneWidget);
      expect(h.note(tester).first, startsWith('You’ve got Bins today.'));
      expect(h.note(tester).first, contains('Kitchen'));
      final plan = (await got(tester, home.readPlan()))!;
      expect(plan.areas, hasLength(4));
      expect(plan.people, ['me', 'ana', 'ben', 'jonas']);
      // What says the same rests, and is offered nowhere else.
      await press(tester, find.text(h.l10n.choreComingTitle));
      expect(find.text('Clean the kitchen'), findsNothing);
      expect(find.text(h.l10n.chorePutAwayTitle), findsNothing);
      expect(find.text(h.l10n.planMake), findsNothing);

      await undo(tester);
      expect(await got(tester, home.readPlan()), isNull);
      expect(find.text('Clean the kitchen'), findsOneWidget);
      expect(find.text(h.l10n.planTab), findsNothing);
    });

    flow('the table follows every answer', (tester) async {
      await open(tester, areas: const {}, people: 3);
      await press(tester, button(h.l10n.planMake));
      String line(String blank) => tester
          .widgetList<Text>(
              find.descendant(of: key(blank), matching: find.byType(Text)))
          .map((t) => t.data)
          .join();
      expect(line('plan-blank-every'), 'every week');
      expect(line('plan-blank-day'), 'Monday');
      expect(line('plan-blank-who'), 'everyone');

      await press(tester, key('plan-blank-every'));
      await press(tester, find.text('Every 2 weeks'));
      expect(line('plan-blank-every'), 'every 2 weeks');
      expect(find.text('Every 2 weeks'), findsNothing, reason: 'closed again');
      await press(tester, key('plan-blank-day'));
      await press(tester, find.bySemanticsLabel('Thursday'));
      expect(line('plan-blank-day'), 'Thursday');
      await press(tester, key('plan-blank-who'));
      await press(tester, find.text('Ben'));
      expect(line('plan-blank-who'), 'you and Ana');
      await press(tester, key('plan-blank-who'));

      await press(tester, key('plan-add-Hallway'));
      expect(find.text('Hallway'), findsOneWidget);
      expect(find.text('Sweep, Mirror'), findsOneWidget);
      await press(tester, key('plan-add-other'));
      await tester.enterText(find.byType(TextField), 'Cellar');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await h.settle(tester);
      expect(find.text('Cellar'), findsOneWidget);

      await press(tester, find.text('Kitchen'));
      await press(tester, key('plan-part-Fridge'));
      await press(tester, key('plan-part-Bin'));
      expect(find.text('Worktops, Stove, Sink, Fridge'), findsOneWidget);
      await press(tester, find.text(h.l10n.planAreaRemove('Kitchen')));
      expect(find.text('Worktops, Stove, Sink, Fridge'), findsNothing);
      expect(key('plan-add-Kitchen'), findsOneWidget, reason: 'to have back');

      await press(tester, button(h.l10n.planStart));
      final plan = (await got(tester, home.readPlan()))!;
      expect(plan.everyWeeks, 2);
      expect(plan.swapsOn.weekday, DateTime.thursday);
      expect(plan.everyone, isFalse);
      expect(plan.people, ['me', 'ana']);
      final names = [
        for (final c in await got(tester, home.read()))
          if (c.isArea) c.chore.name,
      ];
      expect(names, containsAll(['Hallway', 'Cellar']));
      expect(names, isNot(contains('Kitchen')));
    });

    flow('more people than areas: weeks off, or two share', (tester) async {
      await open(tester, areas: const {}, people: 6);
      await press(tester, button(h.l10n.planMake));
      expect(key('plan-off'), findsNothing);
      await press(tester, find.text('Kitchen'));
      await press(tester, find.text(h.l10n.planAreaRemove('Kitchen')));
      expect(key('plan-off'), findsOneWidget);
      await press(tester, key('plan-blank-off'));
      expect(find.text(h.l10n.planOffWhy), findsOneWidget);
      await press(tester, find.text(h.l10n.planShareTitle));
      expect(find.text(h.l10n.planNoWeekOff), findsOneWidget);
      await press(tester, button(h.l10n.planStart));
      expect((await got(tester, home.readPlan()))!.share, isTrue);
      expect(find.text(h.l10n.planWeekOff), findsNothing,
          reason: 'nobody has one');
    });

    flow('is offered where a home begins, and among the common chores',
        (tester) async {
      await open(tester, areas: const {});
      expect(button(h.l10n.planMake), findsOneWidget);
      await press(tester, button(h.l10n.choreStarterOpen));
      await press(tester, find.text(h.l10n.planMake));
      expect(find.byType(CleaningPlanSheet), findsOneWidget);
    });

    flow('is not offered to one alone, nor by an older server', (tester) async {
      for (final (people, plans) in [(1, true), (4, false)]) {
        await open(tester,
            areas: const {},
            people: people,
            plans: plans,
            chores: [choreJson('Bins')]);
        expect(find.text(h.l10n.planMake), findsNothing);
        await press(tester, find.byTooltip(h.l10n.commonOptions));
        expect(find.text(h.l10n.choreManageZones), findsOneWidget);
        expect(find.text(h.l10n.planMake), findsNothing);
        await end(tester);
      }
    });
  });

  group('Living with it', () {
    flow('an area is done in one press, and to do again in one more',
        (tester) async {
      await open(tester, areas: const {'Kitchen': [], 'Bathroom': []});
      await press(tester, h.mark(_kitchen));
      expect(taps, 1);
      await h.rest(tester);
      expect(h.note(tester).first, 'That’s your week done.');
      expect(await got(tester, home.queued()), contains('completeChore'));
      await undo(tester);
      await h.rest(tester);
      expect(h.note(tester).first, 'You’ve got Kitchen this week.');
    });

    flow('its subtasks open under the sentence; the last one is the area',
        (tester) async {
      await open(tester, areas: const {
        'Kitchen': ['Stove', 'Sink'],
        'Bathroom': [],
      });
      await press(tester, h.mark(_kitchen));
      await press(tester, find.text('Stove'));
      expect(h.crossed(tester, _kitchen), isFalse);
      await press(tester, find.text('Sink'));
      await h.rest(tester);
      expect(h.note(tester).first, 'That’s your week done.');
    });

    flow('a week of an area: who, until when, who is next', (tester) async {
      await open(tester);
      final day = DateFormat.MMMd('en');
      await press(tester, cell(_bath, 2));
      expect(find.byType(AreaWeekSheet), findsOneWidget);
      expect(
          find.byWidgetPredicate((widget) =>
              widget is Text &&
              widget.data?.replaceAll('\u{A0}', ' ') ==
                  'Jonas · ${day.format(CleaningHome.day(12))} – '
                      '${day.format(CleaningHome.day(18))}'),
          findsOneWidget);
      expect(find.text(h.l10n.areaThen('Ben')), findsOneWidget);
      expect(button(h.l10n.choreDetailMarkDone), findsNothing,
          reason: 'it is not that week yet');
      Navigator.of(tester.element(find.byType(AreaWeekSheet))).pop();
      await h.settle(tester);
      await press(tester, cell(_kitchen, 0));
      await press(tester, button(h.l10n.choreDetailMarkDone));
      await h.rest(tester);
      expect(h.note(tester).first, 'That’s your week done.');
      // Done, it says by whom and is only taken back.
      await press(tester, cell(_kitchen, 0));
      expect(find.text(h.l10n.areaSwapTitle), findsNothing);
      await press(tester, find.text(h.l10n.choreDetailUndoLast));
      await h.rest(tester);
      expect(h.note(tester).first, 'You’ve got Kitchen this week.');
    });

    flow('swapped for this week, and for another one', (tester) async {
      await open(tester);
      await press(tester, cell(_kitchen, 0));
      await press(tester,
          find.bySemanticsLabel('${h.l10n.areaSwapWith('Ana')}, Bathroom'));
      expect(taps, 2);
      expect(find.text(h.l10n.planSwappedYou('Ana')), findsOneWidget);
      expect(await got(tester, home.who()), {
        'Kitchen': 'ana',
        'Bathroom': 'me',
        'Floors': 'ben',
        'Living room': 'jonas',
      });
      expect(h.note(tester).first, 'You’ve got Bathroom this week.');
      // The weeks after it are as they were.
      expect(badges(tester, _bath, 1), ['BM']);
      await undo(tester);
      expect((await got(tester, home.who()))['Kitchen'], 'me');

      final was = badges(tester, _kitchen, 2);
      await press(tester, cell(_kitchen, 2));
      await press(
          tester, find.bySemanticsLabel(RegExp('^${h.l10n.areaSwapWithYou}')));
      expect(badges(tester, _kitchen, 2), ['BM']);
      expect((await got(tester, home.who()))['Kitchen'], 'me',
          reason: 'only that week');
      await undo(tester);
      expect(badges(tester, _kitchen, 2), was);
    });

    flow('swapped by carrying it onto somebody', (tester) async {
      await open(tester);
      final finger =
          await tester.startGesture(tester.getCenter(h.mark(_kitchen)));
      await tester.pump(const Duration(milliseconds: 160));
      await finger.moveBy(const Offset(12, 0));
      await tester.pump(const Duration(milliseconds: 16));
      await h.settle(tester);
      await finger.moveTo(tester.getCenter(key('chore-face-ana')));
      await h.settle(tester);
      await finger.up();
      await h.settle(tester);
      expect((await got(tester, home.who()))['Bathroom'], 'me');
      expect((await got(tester, home.who()))['Kitchen'], 'ana');
    });

    flow('what was left last week says so, and names nobody', (tester) async {
      await open(tester, ago: 9, before: () async {
        final kitchen = (await home.read()).firstWhere((c) => c.isArea).chore;
        await home.repo.tickSubtaskOfflineFirst(
            kitchen, CleaningHome.part(0, 0), true,
            me: 'me');
      });
      // The week turned over meanwhile: read anew, the plan is a week on.
      expect(
          (await got(tester, home.readPlan()))!.weekOn, CleaningHome.day(-2));
      expect(h.note(tester).first, 'You’ve got Bathroom this week.');
      await press(tester, cell(_kitchen, 0));
      expect(find.text(h.l10n.areaNotDone), findsWidgets);
      expect(find.textContaining('Bo'), findsNothing);
      expect(find.byType(ChoreTurnSheet), findsNothing);
    });

    flow('read out it is sentences, not letters', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester);
      final day = DateFormat.MMMMd('en');
      expect(find.bySemanticsLabel('Kitchen, now: You'), findsOneWidget);
      expect(
          find.bySemanticsLabel(
              'Bathroom, ${day.format(CleaningHome.day(5))} to ${day.format(CleaningHome.day(11))}: You'),
          findsOneWidget);
      expect(find.bySemanticsLabel(h.l10n.planChange), findsOneWidget);
      handle.dispose();
    });
  });

  group('Changing it', () {
    flow('leaves this week alone, and is taken back whole', (tester) async {
      await open(tester);
      final was = (await got(tester, home.readPlan()))!;
      final now = await got(tester, home.who());
      await press(tester, find.bySemanticsLabel(h.l10n.planChange));
      expect(find.text(h.l10n.planStays), findsOneWidget);
      await press(tester, key('plan-add-Hallway'));
      await press(tester, button(h.l10n.commonSave));
      expect(find.text(h.l10n.planChanged), findsOneWidget);
      expect((await got(tester, home.readPlan()))!.areas, hasLength(5));
      expect(await got(tester, home.who()), {...now, 'Hallway': '-'});
      await undo(tester);
      expect((await got(tester, home.readPlan()))!.toJson(), was.toJson());
      expect(await got(tester, home.who()), now);
    });

    flow('saved as it is, nothing happens', (tester) async {
      await open(tester);
      final before = (await got(tester, home.queued())).length;
      await press(tester, find.bySemanticsLabel(h.l10n.planChange));
      await press(tester, button(h.l10n.commonSave));
      expect(find.text(h.l10n.planChanged), findsNothing);
      expect(await got(tester, home.queued()), hasLength(before));
    });

    flow('stopped, the chores that went into it are back', (tester) async {
      await open(tester,
          chores: [choreJson('Clean the kitchen', due: 2)],
          takes: ['clean-the-kitchen']);
      final now = await got(tester, home.who());
      expect(h.note(tester).join(), isNot(contains('Clean the kitchen')));
      await press(tester, find.bySemanticsLabel(h.l10n.planChange));
      await press(tester, find.text(h.l10n.planStop));
      expect(find.text(h.l10n.planStopped), findsOneWidget);
      expect(await got(tester, home.readPlan()), isNull);
      expect(find.byType(PlanTable), findsNothing);
      expect(find.text('Clean the kitchen'), findsOneWidget);
      await undo(tester);
      expect(await got(tester, home.who()), now);
      expect(find.byType(PlanTable), findsOneWidget);
    });

    flow('half changed, it is not thrown away by a slip', (tester) async {
      await open(tester, size: const Size(390, 844));
      await press(tester, find.bySemanticsLabel(h.l10n.planChange));
      await press(tester, key('plan-add-Hallway'));
      await tester.tapAt(const Offset(195, 10));
      await h.settle(tester);
      expect(find.byType(CleaningPlanSheet), findsOneWidget);
    });
  });

  // As in the sheet a chore is written in.
  for (final (locale, size, scale) in const [
    ('en', Size(390, 844), 1.0),
    ('de', Size(360, 780), 1.0),
    ('fr', Size(360, 780), 1.0),
    ('es', Size(360, 780), 1.0),
    ('nl', Size(360, 780), 1.0),
  ]) {
    flow('nothing written moves when it is pressed ($locale)', (tester) async {
      await open(tester,
          areas: const {},
          people: 6,
          size: size,
          locale: Locale(locale),
          scale: scale);
      await press(tester, button(h.l10n.planMake));
      final blanks = ['every', 'day', 'who'].map((b) => 'plan-blank-$b');
      Map<String, Offset> places() =>
          {for (final b in blanks) b: tester.getTopLeft(key(b))};
      final before = places();
      for (final blank in blanks) {
        for (var press = 0; press < 2; press++) {
          await tester.tap(key(blank));
          for (var frame = 0; frame < 30; frame++) {
            await tester.pump(const Duration(milliseconds: 16));
            for (final MapEntry(:key, :value) in places().entries) {
              expect(value.dy, moreOrLessEquals(before[key]!.dy),
                  reason: '$key while $blank is pressed, frame $frame');
            }
          }
        }
      }
    });
  }

  flow('with keys alone: Enter opens the choices, Escape closes them',
      (tester) async {
    await open(tester, areas: const {});
    await press(tester, button(h.l10n.planMake));
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(() => FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.automatic);
    bool on(String words) => find.text(words).evaluate().isNotEmpty && true;
    for (var i = 0; i < 12 && !on('Every 2 weeks'); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await h.settle(tester);
    }
    expect(on('Every 2 weeks'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await h.settle(tester);
    expect(on('Every 2 weeks'), isFalse);
    expect(find.byType(CleaningPlanSheet), findsOneWidget);
  });
}
