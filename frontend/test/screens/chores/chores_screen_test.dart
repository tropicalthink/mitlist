import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/screens/chores/chore_rows.dart';
import 'package:mitlist/moments/pieces/given_acorn.dart';
import 'package:mitlist/utils/chore_day.dart' show dateOnly;
import 'package:mitlist/utils/chore_hints.dart';
import 'package:mitlist/utils/chore_turn.dart' show doneNow;
import 'package:mitlist/widgets/day_heading.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/chores_harness.dart';

const _anaId = 'a7a00000-3333-4333-8333-333333333333';
const _names = {
  'me': 'Aylin Demir',
  theoId: 'Theo Laurent',
  _anaId: 'Ana Silva',
  'ben': 'Ben Okoro',
  'mia': 'Mia Rossi',
  'jonas': 'Jonas Weber',
  'lea': 'Lea Brandt',
};

/// The Chores tab: a note that says who has what today, and under it what
/// comes up and what was done. The reader is Aylin.
void main() {
  final h = ChoresHarness();

  Future<void> open(
    WidgetTester tester,
    List<CurrentChore> chores, {
    List<String> people = const ['me', theoId],
    bool still = false,
    double textScale = 1,
    Size size = const Size(360, 900),
    Locale? locale,
    ThemeMode? mode,
    Map<String, Object> prefs = const {},
    Group? group,
    List<MemberAway>? away,
    String? item,
  }) =>
      h.pump(
        tester,
        chores: chores,
        userId: 'me',
        members: [
          for (final id in people)
            GroupMemberProfile(
                userId: id, displayName: _names[id]!, role: 'member'),
        ],
        still: still,
        textScale: textScale,
        size: size,
        locale: locale,
        mode: mode,
        prefs: prefs,
        group: group,
        away: away,
        item: item,
      );

  List<String> coming(WidgetTester tester) => [
        for (final row
            in tester.widgetList<ChoreComingRow>(find.byType(ChoreComingRow)))
          row.turn.name,
      ];

  /// What the reader has been asked for since the last look, without reads.
  List<String> calls() => [...h.repo.calls.where((c) => c != 'refresh')];

  testWidgets('who has what today, and under it the days after',
      (tester) async {
    await open(tester, [
      rhythmChore('oven', 'Oven', due: 40),
      rhythmChore('floors', 'Floors', who: theoId, due: 1, did: [('me', 6)]),
      rhythmChore('bins', 'Bins', who: null, did: [(theoId, 9)]),
      rhythmChore('attic', 'Attic', active: false, due: null),
      rhythmChore('bathroom', 'Bathroom', due: -2, did: [(theoId, 9)]),
      rhythmChore('dishes', 'Dishes', did: [('me', 1), (theoId, 2)]),
      rhythmChore('hall', 'Hall', who: theoId, due: -1, did: [('me', 8)]),
      rhythmChore('beds', 'Beds', due: 1, did: [('me', 6)]),
    ]);

    expect(h.note(tester), [
      'You’ve got Bathroom and Dishes today.',
      'Theo’s got Hall.',
      'Anyone can take Bins.',
    ]);
    // Mine first within a day.
    expect(coming(tester), ['Beds', 'Floors']);
    // Every other chore waits behind one line, and says there when it is.
    expect(find.text('Oven'), findsNothing);
    expect(find.text('Attic'), findsNothing);
    expect(find.text(h.l10n.choreRest), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chores-rest')));
    await h.settle(tester);
    expect(coming(tester), [
      ...['Beds', 'Floors'],
      ...['Bathroom', 'Dishes', 'Bins', 'Hall', 'Oven', 'Attic'],
    ]);
    expect(find.text('Today'), findsNWidgets(4));
    expect(find.text(h.l10n.chorePutAwayTitle), findsOneWidget);
  });

  testWidgets('"You’ve got" does not stand on a line of its own for a little',
      (tester) async {
    Future<double> below(String name, {double scale = 1}) async {
      await tester.pumpWidget(const SizedBox());
      await h.pump(
        tester,
        userId: 'me',
        chores: [rhythmChore('kitchen', name)],
        size: const Size(390, 844),
        textScale: scale,
      );
      return tester.getCenter(h.mark('kitchen')).dy -
          tester.getCenter(find.text('got').first).dy;
    }

    // Every letter of the font here is as wide as it is high.
    expect(await below('Hall'), closeTo(0, 2));
    // At the size of the first sentence it is a little too wide.
    expect(await below('Kitchen'), closeTo(0, 2));
    // These would have to be written much smaller.
    expect(await below('Bathroom'), greaterThan(20));
    expect(await below('Kitchen', scale: 2), greaterThan(20));
  });

  // Everything a held chore opens, without knowing that it can be held.
  testWidgets('every chore’s sheet is reached with presses that are seen',
      (tester) async {
    await open(tester, [
      rhythmChore('bins', 'Bins'),
      rhythmChore('gutter', 'Gutter', frequency: 'adaptive', due: null),
    ]);
    expect(find.text(h.l10n.choreComingEmpty), findsNothing);
    await tester.tap(find.text(h.l10n.choreAll));
    await h.settle(tester);
    expect(coming(tester), ['Bins', 'Gutter']);
    expect(find.text(h.l10n.choreWhenNeeded), findsOneWidget);
    await tester.tap(find.descendant(
        of: find.byType(ChoreComingRow), matching: find.text('Bins')));
    await h.settle(tester);
    expect(find.text(h.l10n.choreTurnNotToday), findsOneWidget);
  });

  testWidgets(
      'three weeks behind: no red, no "overdue", one way to start again',
      (tester) async {
    await open(
      tester,
      [
        for (var i = 0; i < 9; i++)
          rhythmChore('c$i', 'Chore $i',
              who: i < 5 ? 'me' : theoId, due: -21, did: [(theoId, 28)]),
      ],
      size: const Size(360, 1600),
      mode: ThemeMode.light,
    );
    expect(
        find.textContaining(
            RegExp(r'\b(overdue|late)\b', caseSensitive: false)),
        findsNothing);
    final error =
        Theme.of(tester.element(find.byType(Scaffold).first)).colorScheme.error;
    for (final text in tester.widgetList<RichText>(find.byType(RichText))) {
      text.text.visitChildren((span) {
        expect(span.style?.color, isNot(error), reason: '${text.text}');
        return true;
      });
    }

    // By now each of them is for whoever gets to it, three named.
    expect(h.note(tester).last, startsWith('Anyone can take Chore 0'));
    expect(find.text('6 more'), findsOneWidget);
    expect(h.mark('c5'), findsNothing);
    await tester.tap(find.text('6 more'));
    await h.settle(tester);
    expect(h.mark('c5'), findsOneWidget);

    expect(find.byKey(const ValueKey('chores-start-again')), findsOneWidget);
    await tester.tap(find.text(h.l10n.choreStartAgain));
    await h.settle(tester);
    final moved = calls().where((c) => c.startsWith('move')).toList();
    expect(moved, hasLength(9));
    expect(
      moved.map((c) => c.split(' ').last).toSet().length,
      greaterThan(1),
      reason: 'spread over the days, not all on one',
    );
    expect(find.byKey(const ValueKey('chores-start-again')), findsNothing);

    // And back, all of it.
    await tester.tap(find.text(h.l10n.commonUndo));
    await h.settle(tester);
    expect(calls().where((c) => c == 'move c0 -21'), hasLength(1));
  });

  testWidgets('"Keep it as it is" is not asked again for two weeks',
      (tester) async {
    final waiting = [
      for (var i = 0; i < 5; i++)
        rhythmChore('c$i', 'Chore $i', due: -9, did: [('me', 16)]),
    ];
    await open(tester, waiting);
    await tester.tap(find.text(h.l10n.choreOfferNo));
    await h.settle(tester);
    expect(find.byKey(const ValueKey('chores-start-again')), findsNothing);
    expect(calls().where((c) => c.startsWith('move')), isEmpty);

    await tester.pumpWidget(const SizedBox());
    final until = DateTime.now().add(const Duration(days: 13));
    await open(tester, waiting, prefs: {
      'chores_start_again_quiet:$choresGroupId': until.toIso8601String(),
    });
    expect(find.byKey(const ValueKey('chores-start-again')), findsNothing);
  });

  group('crossing off', () {
    List<CurrentChore> three() => [
          rhythmChore('bins', 'Bins', did: [(theoId, 7)]),
          rhythmChore('dishes', 'Dishes', did: [(theoId, 1)]),
          rhythmChore('hall', 'Hall', did: [(theoId, 7)]),
        ];

    testWidgets('one press; the note is written anew once all is quiet',
        (tester) async {
      await open(tester, three());
      final place = tester.getTopLeft(h.mark('hall'));
      await tester.tap(h.mark('bins'));
      await tester.pump();
      expect(calls(), ['complete bins']);
      expect(h.crossed(tester, 'bins'), isTrue);
      // Not a second time by a second press on the same spot.
      await tester.tap(h.mark('bins'), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 700));
      expect(calls(), ['complete bins']);
      expect(find.text(h.l10n.choreDoneSnackbar('Bins')), findsOneWidget);
      // The next one stays where the finger is going.
      expect(tester.getTopLeft(h.mark('hall')), place);

      // And each one crossed off gives the others that time again.
      await tester.tap(h.mark('dishes'));
      await tester.pump(const Duration(milliseconds: 700));
      expect(h.crossed(tester, 'bins'), isTrue);
      expect(h.note(tester).first, 'You’ve got Bins, Dishes and Hall today.');
      await h.rest(tester);
      expect(h.note(tester).first, 'Just Hall left.');
      expect(h.mark('bins'), findsNothing);
      // Where they come up again, a week on, and Theo's.
      expect(coming(tester), ['Bins', 'Dishes']);
    });

    testWidgets('nothing moves while a finger is on the note', (tester) async {
      await open(tester, three());
      await tester.tap(h.mark('bins'));
      await tester.pump(const Duration(milliseconds: 100));
      final finger = await tester
          .startGesture(tester.getCenter(find.text('today.').first));
      await tester.pump(const Duration(seconds: 3));
      expect(h.crossed(tester, 'bins'), isTrue);
      await finger.up();
      await h.rest(tester);
      expect(h.mark('bins'), findsNothing);
    });

    testWidgets('undo while the pen is drawing, and after', (tester) async {
      await open(tester, three());
      await tester.tap(h.mark('bins'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 750));
      await tester.tap(find.text(h.l10n.commonUndo));
      await tester.pump();
      expect(h.crossed(tester, 'bins'), isFalse);
      await h.rest(tester);
      expect(calls(), ['complete bins', 'undo bins']);
      expect(h.note(tester).first, 'You’ve got Bins, Dishes and Hall today.');

      await tester.tap(h.mark('bins'));
      await h.rest(tester);
      expect(h.note(tester).first, 'You’ve still got Dishes and Hall.');
      await tester.tap(find.text(h.l10n.commonUndo));
      await h.rest(tester);
      expect(h.note(tester).first, 'You’ve got Bins, Dishes and Hall today.');
      expect(coming(tester), isEmpty);
    });

    testWidgets('one that does not come back goes, and stands in Done lately',
        (tester) async {
      await open(tester, [
        rhythmChore('shelf', 'Put up the shelf', frequency: 'none'),
        rhythmChore('dishes', 'Dishes'),
      ]);
      await tester.tap(h.mark('shelf'));
      await h.rest(tester);
      expect(h.note(tester).first, 'Just Dishes left.');
      expect(coming(tester), isEmpty);
      await tester.tap(find.text(h.l10n.choreDoneLatelyTitle));
      await h.settle(tester);
      expect(find.text('Put up the shelf'), findsOneWidget);
    });

    testWidgets('all of it done, the note says so', (tester) async {
      await open(tester, [
        rhythmChore('bins', 'Bins', did: [(theoId, 7)])
      ]);
      await tester.tap(h.mark('bins'));
      await h.rest(tester);
      expect(h.note(tester), ['That’s you done for today.']);
    });

    testWidgets('with reduced motion it is simply there', (tester) async {
      await open(tester, three(), still: true);
      await tester.tap(h.mark('bins'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(h.note(tester).first, 'You’ve still got Dishes and Hall.');
      await tester.pump();
      expect(coming(tester), ['Bins']);
    });

    testWidgets('with the keyboard', (tester) async {
      await open(tester, three());
      final turn = tester.getRect(h.mark('bins')).inflate(8);
      var there = false;
      for (var i = 0; i < 12 && !there; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final at = FocusManager.instance.primaryFocus?.rect;
        there = at != null && turn.contains(at.center) && at.width < 200;
      }
      expect(there, isTrue, reason: 'the turn can be reached');
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await h.settle(tester);
      expect(calls(), ['complete bins']);
    });

    testWidgets('how it is done is said until they did it once',
        (tester) async {
      final hint = find.text(h.l10n.choreNoteTapHint);
      await open(tester, three());
      expect(hint, findsOneWidget);
      await tester.tap(h.mark('bins'));
      await tester.pump();
      expect(hint, findsNothing);
      await h.rest(tester);
      expect(hint, findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(ChoreHints.showsTap(prefs, 'me'), isFalse, reason: 'for good');
      expect(ChoreHints.showsTap(prefs, theoId), isTrue, reason: 'per person');
    });

    testWidgets('or for three visits, and only with something to do',
        (tester) async {
      final hint = find.text(h.l10n.choreNoteTapHint);
      // Nothing of theirs: it is not said, and no visit is used up.
      await open(tester, [rhythmChore('hall', 'Hall', who: theoId)]);
      expect(hint, findsNothing);
      for (final (seen, said) in [(0, true), (2, true), (3, false)]) {
        await tester.pumpWidget(const SizedBox());
        await open(tester, three(), prefs: {'chore_tap_hint:me': seen});
        expect(hint, said ? findsOneWidget : findsNothing, reason: '$seen');
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getInt('chore_tap_hint:me'), said ? seen + 1 : seen);
      }
      // Another of their devices has crossed one off: this one knows.
      await tester.pumpWidget(const SizedBox());
      await open(tester, [
        ...three(),
        rhythmChore('beds', 'Beds', due: 3, did: [('me', 4)]),
      ]);
      expect(hint, findsNothing);
    });
  });

  group('subtasks', () {
    CurrentChore bathroom({
      String who = 'me',
      List<(String, String?, Duration)> parts = const [
        ('Sink', null, Duration.zero),
        ('Toilet', null, Duration.zero),
      ],
    }) =>
        rhythmChore('bath', 'Bathroom', who: who, parts: parts);

    testWidgets('open under the sentence; the last one crosses it off',
        (tester) async {
      await open(tester, [bathroom(), rhythmChore('bins', 'Bins')]);
      await tester.tap(h.mark('bath'));
      await h.settle(tester);
      expect(calls(), isEmpty, reason: 'a press opens them');
      expect(find.text('Sink'), findsOneWidget);
      await tester.tap(find.text('Sink'));
      await h.settle(tester);
      expect(h.crossed(tester, 'bath'), isFalse);
      await tester.tap(find.text('Toilet'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(calls(), ['tick bath-0', 'tick bath-1']);
      await tester.pump(const Duration(milliseconds: 400));
      expect(calls().last, 'complete bath');
      await h.rest(tester);
      expect(find.text('Sink'), findsNothing);
      expect(h.note(tester).first, 'Just Bins left.');
    });

    testWidgets('the last one unticked in time leaves it open', (tester) async {
      await open(tester, [
        bathroom(parts: const [
          ('Sink', 'me', Duration(minutes: 2)),
          ('Toilet', null, Duration.zero),
        ]),
      ]);
      await tester.tap(h.mark('bath'));
      await h.settle(tester);
      await tester.tap(find.text('Toilet'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Toilet'));
      await h.rest(tester);
      expect(calls(), ['tick bath-1', 'untick bath-1']);
      expect(h.crossed(tester, 'bath'), isFalse);
    });

    testWidgets('done with some left is a press of its own', (tester) async {
      await open(tester, [bathroom()]);
      await tester.tap(h.mark('bath'));
      await h.settle(tester);
      await tester.tap(find.text(h.l10n.choreDetailMarkDone));
      await h.settle(tester);
      expect(calls(), ['complete bath']);
    });

    testWidgets('a housemate at theirs is on it now', (tester) async {
      await open(tester, [
        bathroom(who: theoId, parts: const [
          ('Sink', theoId, Duration(minutes: 4)),
          ('Toilet', null, Duration.zero),
        ]),
      ]);
      expect(h.note(tester).last, 'Theo’s on Bathroom now.');
    });

    testWidgets('a housemate finishes it while they are open', (tester) async {
      await open(tester, [bathroom()], people: const ['me', theoId, _anaId]);
      await tester.tap(h.mark('bath'));
      await h.settle(tester);
      final done =
          doneNow(h.repo.chores.single, by: _anaId, now: DateTime.now());
      h.repo.become([done]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(h.crossed(tester, 'bath'), isTrue);
      await h.rest(tester);
      expect(find.text('Sink'), findsNothing);
      expect(h.note(tester), ['Nothing for you today.', 'Ana did Bathroom.']);
      expect(calls(), isEmpty);
    });

    testWidgets('it is deleted while they are open', (tester) async {
      await open(tester, [bathroom(), rhythmChore('bins', 'Bins')]);
      await tester.tap(h.mark('bath'));
      await h.settle(tester);
      h.repo.become([h.repo.chores.last]);
      await h.rest(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Sink'), findsNothing);
      expect(h.note(tester).first, 'You’ve got Bins today.');
    });
  });

  group('handing over', () {
    Future<TestGesture> pickUp(WidgetTester tester, String id) async {
      final finger = await tester.startGesture(tester.getCenter(h.mark(id)),
          kind: PointerDeviceKind.touch);
      await tester.pump(const Duration(milliseconds: 160));
      await finger.moveBy(const Offset(14, 4));
      await tester.pump(const Duration(milliseconds: 16));
      return finger;
    }

    testWidgets('two people: into the other one\'s sentence, and back',
        (tester) async {
      await open(tester, [
        rhythmChore('bins', 'Bins'),
        rhythmChore('hall', 'Hall', who: theoId),
      ]);
      var finger = await pickUp(tester, 'bins');
      await finger.moveTo(tester.getCenter(h.mark('hall')));
      await tester.pump(const Duration(milliseconds: 16));
      await finger.up();
      await tester.pump();
      // In the frame it is let go.
      expect(h.note(tester),
          ['Nothing for you today.', 'Theo’s got Bins and Hall.']);
      await h.settle(tester);
      expect(calls(), ['hand bins $theoId']);
      expect(find.text(h.l10n.choreToastGiven('Bins', 'Theo')), findsOneWidget);
      await tester.tap(find.text(h.l10n.commonUndo));
      await h.settle(tester);
      expect(h.note(tester), ['You’ve got Bins today.', 'Theo’s got Hall.']);

      finger = await pickUp(tester, 'hall');
      await finger.moveTo(tester.getCenter(h.mark('bins')));
      await tester.pump(const Duration(milliseconds: 16));
      await finger.up();
      await h.settle(tester);
      expect(calls().last, 'hand hall me');
    });

    testWidgets('more people: their badges come up, and go again',
        (tester) async {
      await open(tester, [rhythmChore('bins', 'Bins')],
          people: const ['me', theoId, _anaId]);
      expect(find.byKey(const ValueKey('chore-face-$theoId')), findsNothing);
      final finger = await pickUp(tester, 'bins');
      await tester.pump(const Duration(milliseconds: 300));
      final ana = find.byKey(const ValueKey('chore-face-$_anaId'));
      expect(ana, findsOneWidget);
      await finger.moveTo(tester.getCenter(ana));
      await tester.pump(const Duration(milliseconds: 16));
      await finger.up();
      await h.settle(tester);
      expect(calls(), ['hand bins $_anaId']);
      expect(ana, findsNothing);
      expect(h.note(tester), ['Nothing for you today.', 'Ana’s got Bins.']);
    });

    testWidgets('let go over nobody it goes home', (tester) async {
      await open(tester, [rhythmChore('bins', 'Bins')]);
      final finger = await pickUp(tester, 'bins');
      await finger.moveTo(const Offset(200, 700));
      await tester.pump(const Duration(milliseconds: 16));
      await finger.up();
      await h.settle(tester);
      expect(calls(), isEmpty);
      expect(h.crossed(tester, 'bins'), isFalse);
      expect(h.note(tester).first, 'You’ve got Bins today.');
    });

    testWidgets('done by somebody else while it is carried', (tester) async {
      await open(tester, [rhythmChore('bins', 'Bins')]);
      final finger = await pickUp(tester, 'bins');
      h.repo.become([
        doneNow(h.repo.chores.single, by: theoId, now: DateTime.now()),
      ]);
      await tester.pump(const Duration(milliseconds: 50));
      await finger.moveBy(const Offset(0, 40));
      await finger.up();
      await h.rest(tester);
      expect(tester.takeException(), isNull);
      expect(calls(), isEmpty);
      expect(h.note(tester).last, 'Theo did Bins.');
    });

    testWidgets('a quick flick over a name scrolls the page', (tester) async {
      await open(tester, [
        rhythmChore('bins', 'Bins'),
        for (var i = 0; i < 20; i++)
          rhythmChore('c$i', 'Chore $i', due: 1 + i % 6, did: [('me', 6)]),
      ]);
      final before = tester.getTopLeft(h.mark('bins')).dy;
      final finger = await tester.startGesture(tester.getCenter(h.mark('bins')),
          kind: PointerDeviceKind.touch);
      for (var i = 1; i < 6; i++) {
        await finger.moveBy(const Offset(0, -12),
            timeStamp: Duration(milliseconds: 12 * i));
        await tester.pump(const Duration(milliseconds: 12));
      }
      expect(tester.getTopLeft(h.mark('bins')).dy, lessThan(before - 20));
      await finger.up(timeStamp: const Duration(milliseconds: 80));
      await h.settle(tester);
      expect(calls(), isEmpty);
    });

    testWidgets('without the drag: a screen reader has it as an action',
        (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, [rhythmChore('bins', 'Bins')]);
      final node = tester
          .getSemantics(find.bySemanticsLabel('Bins, ${h.l10n.choreYourTurn}'));
      final actions = [
        for (final id in node.getSemanticsData().customSemanticsActionIds!)
          CustomSemanticsAction.getAction(id)!.label,
      ];
      expect(actions,
          containsAll([h.l10n.choreNoteOpen, h.l10n.choreNoteGive('Theo')]));
      tester.binding.performSemanticsAction(SemanticsActionEvent(
        type: SemanticsAction.customAction,
        nodeId: node.id,
        viewId: tester.view.viewId,
        arguments: CustomSemanticsAction.getIdentifier(
            CustomSemanticsAction(label: h.l10n.choreNoteGive('Theo'))),
      ));
      await h.settle(tester);
      expect(calls(), ['hand bins $theoId']);
      handle.dispose();
    });

    testWidgets('alone there is nobody to give it to', (tester) async {
      await open(tester, [rhythmChore('bins', 'Bins')], people: const ['me']);
      final finger = await pickUp(tester, 'bins');
      await finger.moveBy(const Offset(0, 80));
      await finger.up();
      await h.settle(tester);
      expect(calls(), isEmpty);
    });

    testWidgets('given in the sheet, the drag is told once', (tester) async {
      Future<void> give(String id) async {
        await tester.longPress(h.mark(id));
        await h.settle(tester);
        final to = find.bySemanticsLabel(h.l10n.choreTurnTakesBy('Theo'));
        await tester.ensureVisible(to);
        await tester.tap(to);
        await h.settle(tester);
      }

      await open(tester, [
        rhythmChore('bins', 'Bins'),
        rhythmChore('hall', 'Hall'),
      ]);
      await give('bins');
      expect(find.text(h.l10n.choreToastGivenDrag('Bins', 'Theo')),
          findsOneWidget);
      await give('hall');
      expect(find.text(h.l10n.choreToastGiven('Hall', 'Theo')), findsOneWidget);
    });
  });

  testWidgets('a big household: together, and one at a time by their badge',
      (tester) async {
    await open(
      tester,
      [
        rhythmChore('bins', 'Bins'),
        rhythmChore('hall', 'Hall', who: theoId),
        rhythmChore('oven', 'Oven', who: _anaId, due: 1, did: [(_anaId, 0)]),
        rhythmChore('beds', 'Beds', who: 'ben', due: 2),
      ],
      people: _names.keys.toList(),
    );
    expect(h.note(tester),
        ['You’ve got Bins today.', 'Everyone else: 1 to do, 1 done.']);
    expect(coming(tester), ['Oven', 'Beds']);
    final theo = find.byKey(const ValueKey('chore-face-$theoId'));
    await tester.tap(theo);
    await h.settle(tester);
    expect(h.note(tester).last, 'Theo’s got Hall.');
    expect(h.mark('hall'), findsOneWidget);
    expect(find.text(h.l10n.choreComingEmpty), findsOneWidget,
        reason: 'the rows under it are Theo’s too');
    double along() => tester.getCenter(theo).dx;
    final stood = along();
    await tester.tap(h.mark('hall'));
    await h.settle(tester);
    expect(h.note(tester).last, isNot('Theo’s got Hall.'));
    expect(along(), stood, reason: 'nobody trades places while it is read');
    await tester.tap(theo);
    await h.settle(tester);
    expect(h.note(tester).last, 'Everyone else is done.');
    expect(coming(tester), containsAll(['Oven', 'Beds']));
  });

  group('thanks', () {
    TimeDone time(String by, int ago, String id,
            {List<String> thanks = const [], String? of}) =>
        TimeDone(
          by: by,
          on: dateOnly(DateTime.now().subtract(Duration(days: ago))),
          turnId: id,
          thanks: thanks,
          turnOf: of,
        );

    testWidgets('one press in the note', (tester) async {
      await open(tester, [
        rhythmChore('hall', 'Hall',
            who: theoId, due: 7, times: [time(theoId, 0, 't1')]),
      ]);
      expect(h.note(tester).last, 'Theo did Hall.');
      h.haptics.clear();
      await tester.tap(find.text(h.l10n.choreThanks));
      await h.settle(tester);
      expect(calls(), ['thank t1']);
      expect(h.haptics, hasLength(1), reason: 'as it lands, no toast');
      expect(find.text(h.l10n.choreThanks), findsNothing);
      expect(find.byType(GivenAcorn), findsOneWidget);
    });

    testWidgets('and in Done lately, where it is taken back too',
        (tester) async {
      await open(tester, [
        rhythmChore('hall', 'Hall', who: theoId, due: 5, times: [
          time(theoId, 2, 't1', of: 'me'),
          time('me', 9, 't0', thanks: [theoId]),
        ]),
      ]);
      await tester.tap(find.text(h.l10n.choreDoneLatelyTitle));
      await h.settle(tester);
      expect(find.text(h.l10n.choreDidForYou('Theo')), findsOneWidget);
      expect(find.text(h.l10n.choreThanksFrom('Theo')), findsOneWidget);
      final acorn =
          find.bySemanticsLabel(h.l10n.choreThanksFor('Theo', 'Hall'));
      expect(acorn, findsOneWidget, reason: 'nobody thanks themselves');
      await tester.tap(acorn);
      await h.settle(tester);
      await tester.tap(acorn);
      await h.settle(tester);
      expect(calls(), ['thank t1', 'unthank t1']);
    });

    testWidgets('one the reader was given is told once, on one line',
        (tester) async {
      final chores = [
        rhythmChore('hall', 'Hall', who: theoId, due: 5, times: [
          time('me', 1, 't1', thanks: [theoId]),
          time('me', 8, 't0', thanks: [theoId]),
        ]),
      ];
      await open(tester, chores);
      expect(h.note(tester).last, 'Theo says thanks for Hall');
      expect(h.haptics, isEmpty);
      // Read, it goes by itself.
      await tester.pump(const Duration(seconds: 9));
      await h.settle(tester);
      expect(h.note(tester), ['Nothing to do today.']);
    });

    testWidgets('a server that cannot keep them is not offered any',
        (tester) async {
      await open(tester, [
        rhythmChore('hall', 'Hall', who: theoId, due: 7, did: [(theoId, 0)]),
      ]);
      expect(h.note(tester).last, 'Theo did Hall.');
      expect(find.text(h.l10n.choreThanks), findsNothing);
      await tester.tap(find.text(h.l10n.choreDoneLatelyTitle));
      await h.settle(tester);
      expect(find.bySemanticsLabel(h.l10n.choreThanksFor('Theo', 'Hall')),
          findsNothing);
    });
  });

  group('its turn, one press away', () {
    Future<void> openTurn(WidgetTester tester, String id) async {
      await tester.longPress(h.mark(id));
      await h.settle(tester);
    }

    testWidgets('a housemate\'s: I\'ll take it, and back', (tester) async {
      await open(tester, [
        rhythmChore('bins', 'Bins', who: theoId, did: [('me', 7)]),
      ]);
      await openTurn(tester, 'bins');
      expect(find.textContaining(h.l10n.choreSomeonesTurn('Theo')),
          findsOneWidget);
      await tester.tap(find.text(h.l10n.choreTurnTake));
      await h.settle(tester);
      expect(calls(), ['hand bins me']);
      expect(h.note(tester).first, 'You’ve got Bins today.');
      await tester.tap(find.text(h.l10n.commonUndo));
      await h.settle(tester);
      expect(calls().last, 'hand bins $theoId');
    });

    testWidgets('mine: given to somebody', (tester) async {
      await open(tester, [
        rhythmChore('bins', 'Bins', did: [(theoId, 7)]),
      ]);
      await openTurn(tester, 'bins');
      expect(find.text(h.l10n.choreTurnTake), findsNothing);
      await tester.tap(find.bySemanticsLabel(h.l10n.choreTurnTakesBy('Theo')));
      await h.settle(tester);
      expect(calls(), ['hand bins $theoId']);
      expect(find.text(h.l10n.choreToastGivenDrag('Bins', 'Theo')),
          findsOneWidget);
    });

    testWidgets('somebody did it already', (tester) async {
      await open(tester, [
        rhythmChore('bins', 'Bins', did: [('me', 7)]),
      ]);
      await openTurn(tester, 'bins');
      final did = find.bySemanticsLabel(h.l10n.choreTurnDidItBy('Theo'));
      await tester.ensureVisible(did);
      await tester.pump();
      await tester.tap(did);
      await h.settle(tester);
      expect(calls(), ['complete bins by $theoId']);
      expect(
          find.text(h.l10n.choreToastDoneBy('Bins', 'Theo')), findsOneWidget);
      await h.rest(tester);
      expect(h.note(tester), ['Nothing for you today.', 'Theo did Bins.']);
    });

    testWidgets('another day, or not this time', (tester) async {
      await open(tester, [
        rhythmChore('bins', 'Bins', did: [(theoId, 7)]),
        rhythmChore('hall', 'Hall', did: [(theoId, 7)]),
      ]);
      await openTurn(tester, 'bins');
      await tester.ensureVisible(find.text(h.l10n.choreTurnTomorrow));
      await tester.tap(find.text(h.l10n.choreTurnTomorrow));
      await h.settle(tester);
      expect(calls(), ['move bins 1']);
      expect(h.note(tester).first, 'You’ve got Hall today.');
      expect(coming(tester), ['Bins']);
      await tester.tap(find.text(h.l10n.commonUndo));
      await h.settle(tester);
      expect(calls().last, 'move bins 0');

      await openTurn(tester, 'hall');
      await tester.ensureVisible(find.text(h.l10n.choreTurnNextTime));
      await tester.tap(find.text(h.l10n.choreTurnNextTime));
      await h.settle(tester);
      expect(calls().last, 'move hall 7', reason: 'still mine, a round later');
    });

    testWidgets('put away and taken up again', (tester) async {
      await open(tester, [
        rhythmChore('oven', 'Oven', did: [(theoId, 30)]),
        rhythmChore('attic', 'Attic', active: false, due: null),
      ]);
      await openTurn(tester, 'oven');
      await tester.ensureVisible(find.byKey(const ValueKey('chore-turn-menu')));
      await tester.tap(find.byKey(const ValueKey('chore-turn-menu')));
      await h.settle(tester);
      await tester.tap(find.text(h.l10n.chorePutAwayAction));
      await h.settle(tester);
      expect(calls(), ['put away oven']);

      await tester.tap(find.byKey(const ValueKey('chores-rest')));
      await h.settle(tester);
      await tester.tap(find.text('Attic'));
      await h.settle(tester);
      await tester.tap(find.text(h.l10n.choreTakeUpAction));
      await h.settle(tester);
      expect(calls().last, 'take up attic');
    });

    testWidgets('notes, subtasks and supplies stand in it', (tester) async {
      await open(
        tester,
        [
          rhythmChore('bath', 'Bathroom',
              notes: 'The mop is behind the door.',
              supplies: [
                'Sponges'
              ],
              parts: const [
                ('Sink', null, Duration.zero),
                ('Toilet', null, Duration.zero),
              ]),
        ],
        size: const Size(360, 1500),
      );
      await openTurn(tester, 'bath');
      expect(find.text('The mop is behind the door.'), findsOneWidget);
      expect(find.text('Sponges'), findsOneWidget);
      await tester.tap(find.text('Sink'));
      await h.settle(tester);
      await tester.tap(find.text('Toilet'));
      await h.settle(tester);
      expect(calls(), ['tick bath-0', 'tick bath-1', 'complete bath']);
      expect(find.text('Sponges'), findsNothing, reason: 'over with the turn');
    });

    testWidgets('alone, nobody else is offered', (tester) async {
      await open(tester, [rhythmChore('bins', 'Bins')], people: const ['me']);
      await openTurn(tester, 'bins');
      expect(find.text(h.l10n.choreGiveTo), findsNothing);
      expect(find.text(h.l10n.choreDoneByOther), findsNothing);
      expect(find.text(h.l10n.choreDetailMarkDone), findsOneWidget);
    });

    testWidgets('a link opens it, and leaves the tab\'s own address',
        (tester) async {
      await open(
        tester,
        [rhythmChore('bins', 'Bins'), rhythmChore('hall', 'Hall', due: 3)],
        item: 'hall',
      );
      expect(find.text(h.l10n.choreDetailMarkDone), findsOneWidget);
      expect(find.textContaining('Hall'), findsWidgets);
      await tester.binding.handlePopRoute();
      await h.settle(tester);
      expect(find.text(h.l10n.choreDetailMarkDone), findsNothing);
      expect('${h.router.state.uri}', '/chores');
      // And the next link is a new one.
      h.router.go('/chores?item=bins');
      await h.settle(tester);
      expect(find.text(h.l10n.choreDetailMarkDone), findsOneWidget);
    });

    testWidgets('a link to a chore that is gone is only the tab',
        (tester) async {
      await open(tester, [rhythmChore('bins', 'Bins')], item: 'gone');
      expect(tester.takeException(), isNull);
      expect(h.note(tester).first, 'You’ve got Bins today.');
    });
  });

  group('one question at a time', () {
    testWidgets('an offer, answered with one press', (tester) async {
      await open(tester, [
        rhythmChore('oven', 'Oven',
            offer: const ChoreOffer(kind: 'put_away', quietDays: 28)),
        rhythmChore('hall', 'Hall',
            offer: const ChoreOffer(kind: 'rhythm', everyDays: 10)),
      ]);
      expect(find.text(h.l10n.choreOfferPutAway('Oven', 4)), findsOneWidget);
      expect(find.text(h.l10n.choreOfferRhythm('Hall', 10)), findsNothing);
      await tester.tap(find.text(h.l10n.chorePutAwayAction));
      await h.settle(tester);
      expect(calls(), ['yes put_away oven']);
      // The next one waits for another day.
      expect(find.text(h.l10n.choreOfferRhythm('Hall', 10)), findsNothing);
    });

    testWidgets('it stays while the chores it is about are being done',
        (tester) async {
      await open(tester, [
        for (var i = 0; i < 4; i++)
          rhythmChore('c$i', 'Chore $i', due: -5, did: [(theoId, 12)]),
      ]);
      final ask = find.byKey(const ValueKey('chores-start-again'));
      final before = tester.getTopLeft(ask).dy;
      await tester.tap(h.mark('c0'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.getTopLeft(ask).dy, before);
      await h.rest(tester);
      expect(ask, findsOneWidget);
    });
  });

  group('done lately', () {
    testWidgets('what was done, when and by whom, nothing counted',
        (tester) async {
      await open(tester, [
        rhythmChore('bins', 'Bins', due: 5, did: [('me', 2), (theoId, 30)]),
        rhythmChore('dishes', 'Dishes',
            who: theoId, due: 1, did: [(theoId, 1), (theoId, 3), ('me', 2)]),
      ]);
      await tester.tap(find.text(h.l10n.choreDoneLatelyTitle));
      await h.settle(tester);
      expect(
        [
          for (final row
              in tester.widgetList<ChoreDoneRow>(find.byType(ChoreDoneRow)))
            (row.done.turn.name, row.done.time.by),
        ],
        [
          ('Dishes', theoId),
          ('Bins', 'me'),
          ('Dishes', 'me'),
          ('Dishes', theoId)
        ],
        reason: 'four weeks back, no further',
      );
      // The day stands in the row, as for what comes.
      expect(find.byType(DayHeading), findsNothing);
      expect(find.text('Yesterday'), findsOneWidget);
      expect(find.textContaining(RegExp('%|×')), findsNothing);
      // A row opens its chore.
      await tester.tap(find.text('Bins'));
      await h.settle(tester);
      expect(find.text(h.l10n.choreDetailMarkDone), findsOneWidget);
    });
  });

  testWidgets('in a home with zones the rows are narrowed, never the note',
      (tester) async {
    await open(
      tester,
      [
        rhythmChore('bins', 'Bins', category: 'Kitchen'),
        rhythmChore('oven', 'Oven', category: 'Kitchen', due: 2),
        rhythmChore('sink', 'Sink', category: 'Bathroom', due: 2),
      ],
      people: const ['me', theoId, _anaId, 'ben'],
      group: Group(
        id: choresGroupId,
        name: 'Lindenstrasse 12',
        memberCount: 4,
        choreZones: const ['Kitchen', 'Bathroom', 'Garden'],
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      ),
    );
    expect(coming(tester), ['Oven', 'Sink']);
    await tester.ensureVisible(find.text(h.l10n.choreZoneAll));
    await tester.tap(find.text(h.l10n.choreZoneAll));
    await h.settle(tester);
    await tester.tap(find.text('Bathroom'));
    await h.settle(tester);
    expect(coming(tester), ['Sink']);
    expect(h.note(tester).first, 'You’ve got Bins today.');
  });

  // A server from before the plan was learned: it does not say who did what
  // in the weeks before, and takes no "Theo did it".
  testWidgets('an older server still gets a whole screen', (tester) async {
    final now = DateTime.now();
    final old = houseChore('hall', 'Hall',
        last: ChoreAssignment(
          id: 'done-hall',
          choreId: 'hall',
          userId: theoId,
          status: 'completed',
          dueDate: now.subtract(const Duration(days: 3)),
          assignedAt: now.subtract(const Duration(days: 9)),
          completedAt: now.subtract(const Duration(days: 3)),
        ));
    await open(tester, [rhythmChore('bins', 'Bins', did: null), old]);
    expect(h.note(tester).first, 'You’ve got Bins today.');
    expect(coming(tester), ['Hall']);
    // The one time it does know of.
    await tester.tap(find.text(h.l10n.choreDoneLatelyTitle));
    await h.settle(tester);
    expect(find.byType(ChoreDoneRow), findsOneWidget);

    await tester.longPress(h.mark('bins'));
    await h.settle(tester);
    expect(find.text(h.l10n.choreDoneByOther), findsNothing);
    // Handing a turn on is older than that.
    expect(find.text(h.l10n.choreGiveTo), findsOneWidget);
    await tester.tap(find.text(h.l10n.choreDetailMarkDone));
    await h.settle(tester);
    expect(calls(), ['complete bins']);
  });

  testWidgets('a screen reader hears the sentence, then its chores',
      (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester, [
      rhythmChore('bins', 'Bins', did: [(theoId, 7)]),
      rhythmChore('bath', 'Bathroom', parts: const [
        ('Sink', 'me', Duration(minutes: 3)),
        ('Toilet', null, Duration.zero),
      ]),
      rhythmChore('hall', 'Hall', who: theoId, did: [('me', 6)]),
      rhythmChore('beds', 'Beds', who: theoId, due: 1, did: [('me', 6)]),
    ]);
    final heard = <String>[];
    void visit(SemanticsNode node) {
      final label = node.getSemanticsData().label;
      if (label.isNotEmpty) heard.add(label);
      node
          .debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder)
          .forEach(visit);
    }

    visit(tester.binding.renderViews.single.debugSemantics!);
    final from = heard.indexOf('You’ve got Bathroom and Bins today.');
    expect(from, greaterThanOrEqualTo(0), reason: '$heard');
    expect(heard.sublist(from, from + 5), [
      'You’ve got Bathroom and Bins today.',
      'Bathroom, Your turn, 1 of 2 subtasks done',
      'Bins, Your turn',
      'Theo’s got Hall.',
      'Hall, Theo’s turn',
    ]);
    expect(heard, contains('Beds, Tomorrow, Theo’s turn'));
    handle.dispose();
  });

  final wide = [
    rhythmChore('a', 'Arbeitsplatten und Spritzschutz abwischen',
        did: [(theoId, 1), ('me', 3), (theoId, 6)]),
    rhythmChore('b', 'Bettwäsche wechseln', due: -9, did: [('me', 30)]),
    rhythmChore('c', 'Kühlschrank ausmisten', who: null),
    rhythmChore('d', 'Treppenhausreinigungsdienst', who: theoId, parts: const [
      ('Geländer und Fensterbänke im Treppenhaus', theoId, Duration.zero),
      ('Stufen', null, Duration.zero),
    ]),
    rhythmChore('e', 'Fenster', due: 60),
    rhythmChore('f',
        'Den Dachboden aufräumen und alles, was keiner braucht, zum Hof bringen',
        due: 2),
  ];
  for (final locale in const ['de', 'fr', 'es', 'nl', 'en']) {
    for (final (size, scale) in const [
      (Size(360, 800), 1.0),
      (Size(320, 640), 1.0),
      (Size(360, 800), 2.0),
      (Size(800, 360), 1.3),
    ]) {
      testWidgets(
          '$locale, ${size.width.round()} by ${size.height.round()}, text at '
          '$scale: nothing is cut or broken', (tester) async {
        await open(
          tester,
          wide,
          locale: Locale(locale),
          size: size,
          textScale: scale,
          mode: ThemeMode.dark,
        );
        expect(tester.takeException(), isNull);
        for (final id in ['a', 'b', 'c', 'd']) {
          final at = tester.getRect(h.mark(id));
          expect(at.left, greaterThanOrEqualTo(0));
          expect(at.right, lessThanOrEqualTo(size.width));
        }
        await tester.ensureVisible(h.mark('d'));
        await tester.tap(h.mark('d'));
        await h.settle(tester);
        expect(tester.takeException(), isNull);
        await tester.longPress(h.mark('c'));
        await h.settle(tester);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
