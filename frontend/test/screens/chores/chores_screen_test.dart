import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/screens/chores/chore_row.dart';

import 'support/chores_harness.dart';

/// The Chores tab: one line per chore, today upright through all of them,
/// what was done to the left of it and what comes to the right.
void main() {
  final h = ChoresHarness();

  /// The reader is Aylin; Theo lives there too.
  Future<void> open(
    WidgetTester tester,
    List<CurrentChore> chores, {
    bool solo = false,
    bool still = false,
    double textScale = 1,
    Size size = const Size(360, 900),
    Locale? locale,
    ThemeMode? mode,
    Map<String, Object> prefs = const {},
  }) =>
      h.pump(
        tester,
        chores: chores,
        userId: 'me',
        solo: solo,
        members: [
          const GroupMemberProfile(
              userId: 'me', displayName: 'Aylin Demir', role: 'member'),
          if (!solo)
            const GroupMemberProfile(
                userId: theoId, displayName: 'Theo Laurent', role: 'member'),
        ],
        still: still,
        textScale: textScale,
        size: size,
        locale: locale,
        mode: mode,
        prefs: prefs,
      );

  Finder ring(String chore) => find.byTooltip(h.l10n.choreMarkDone(chore));
  double top(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;
  List<String> names(WidgetTester tester) => [
        for (final row in tester.widgetList<ChoreRow>(find.byType(ChoreRow)))
          row.turn.name,
      ];

  /// Long enough for a row to have told its news and gone to its place.
  Future<void> rest(WidgetTester tester) async {
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('what is mine first, then anyone\'s, the house, and later',
      (tester) async {
    await open(tester, [
      rhythmChore('oven', 'Oven', due: 40),
      rhythmChore('floors', 'Floors', who: theoId, due: 1, did: [('me', 6)]),
      rhythmChore('bins', 'Bins', who: null, did: [(theoId, 9)]),
      rhythmChore('attic', 'Attic', active: false, due: null),
      rhythmChore('bathroom', 'Bathroom', due: -2, did: [(theoId, 9)]),
      rhythmChore('dishes', 'Dishes', did: [('me', 1), (theoId, 2)]),
      rhythmChore('hall', 'Hall', who: theoId, due: -1, did: [('me', 8)]),
    ]);

    expect(names(tester), ['Bathroom', 'Dishes', 'Bins', 'Hall', 'Floors']);
    expect(
      [
        h.l10n.choreYourTurn,
        'Bathroom',
        h.l10n.choreAnyoneTitle,
        'Bins',
        h.l10n.choreAroundTitle,
        'Hall',
      ].map((t) => top(tester, t)),
      orderedEquals([
        for (final t in [
          h.l10n.choreYourTurn,
          'Bathroom',
          h.l10n.choreAnyoneTitle,
          'Bins',
          h.l10n.choreAroundTitle,
          'Hall',
        ])
          top(tester, t),
      ]..sort()),
    );
    // Mine and anyone's say who did it last; a housemate's, whose it is.
    expect(find.text('Theo did it 9 days ago'), findsNWidgets(2));
    expect(find.text(h.l10n.choreSomeonesTurn('Theo')), findsOneWidget);
    expect(find.text('Tomorrow · Theo'), findsOneWidget);
    // What is weeks away, and what was put away, wait behind a line each.
    expect(find.text('Oven'), findsNothing);
    expect(find.text('Attic'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('chores-later')));
    await h.settle(tester);
    expect(find.text('Oven'), findsOneWidget);
  });

  testWidgets('nothing for me today says so, and what is next', (tester) async {
    await open(tester, [
      rhythmChore('bathroom', 'Bathroom', due: 1, did: [(theoId, 6)]),
      rhythmChore('floors', 'Floors', who: theoId),
    ]);
    expect(find.text(h.l10n.choreNothingToday), findsOneWidget);
    expect(
      find.text(
          h.l10n.choreNothingTodayNext('Bathroom', h.l10n.momentDayTomorrow)),
      findsOneWidget,
    );
    expect(find.text(h.l10n.choreYourTurn), findsNothing);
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
      size: const Size(360, 2400),
      mode: ThemeMode.light,
    );
    expect(find.textContaining(RegExp('overdue|late', caseSensitive: false)),
        findsNothing);
    final error =
        Theme.of(tester.element(find.byType(ChoreRow).first)).colorScheme.error;
    for (final text in tester.widgetList<RichText>(find.byType(RichText))) {
      expect(text.text.style?.color, isNot(error), reason: '${text.text}');
    }

    // By now each of them is for whoever gets to it.
    expect(find.text(h.l10n.choreAnyoneTitle), findsOneWidget);
    expect(find.text(h.l10n.choreYourTurn), findsNothing);
    expect(find.byKey(const ValueKey('chores-start-again')), findsOneWidget);
    await tester.tap(find.text(h.l10n.choreStartAgain));
    await h.settle(tester);
    final moved = h.repo.calls.where((c) => c.startsWith('move')).toList();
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
    expect(h.repo.calls.where((c) => c == 'move c0 -21'), hasLength(1));
  });

  testWidgets('"Keep it as it is" is not asked again for two weeks',
      (tester) async {
    final late = [
      for (var i = 0; i < 5; i++)
        rhythmChore('c$i', 'Chore $i', due: -9, did: [('me', 16)]),
    ];
    await open(tester, late);
    await tester.tap(find.text(h.l10n.choreOfferNo));
    await h.settle(tester);
    expect(find.byKey(const ValueKey('chores-start-again')), findsNothing);
    expect(h.repo.calls.where((c) => c.startsWith('move')), isEmpty);

    await tester.pumpWidget(const SizedBox());
    final until = DateTime.now().add(const Duration(days: 13));
    await open(tester, late, prefs: {
      'chores_start_again_quiet:$choresGroupId': until.toIso8601String(),
    });
    expect(find.byKey(const ValueKey('chores-start-again')), findsNothing);
  });

  group('done', () {
    testWidgets('one press; the row tells it, then goes to its next day',
        (tester) async {
      await open(tester, [
        rhythmChore('bins', 'Bins', did: [(theoId, 7)]),
        rhythmChore('dishes', 'Dishes', did: [(theoId, 1)]),
        rhythmChore('hall', 'Hall', did: [(theoId, 7)]),
      ]);
      final before = top(tester, 'Dishes');
      await tester.tap(ring('Bins'));
      await tester.pump();
      expect(h.repo.calls, contains('complete bins'));
      // Not a second time by a second press on the same spot.
      expect(ring('Bins').hitTestable(), findsOneWidget);
      await tester.tap(ring('Bins'));
      await tester.pump(const Duration(milliseconds: 600));
      expect(h.repo.calls.where((c) => c == 'complete bins'), hasLength(1));
      expect(find.text(h.l10n.choreDoneSnackbar('Bins')), findsOneWidget);
      // The next one stays where the finger is going.
      expect(top(tester, 'Dishes'), before);

      await rest(tester);
      expect(names(tester), ['Dishes', 'Hall', 'Bins']);
      // Theo's next, a week from the turn's day.
      final day =
          DateFormat.MMMd().format(DateTime.now().add(const Duration(days: 7)));
      expect(find.text('$day · Theo'), findsOneWidget);
    });

    testWidgets('undo puts it back where it was', (tester) async {
      await open(tester, [
        rhythmChore('bins', 'Bins', did: [(theoId, 7)]),
        rhythmChore('dishes', 'Dishes', did: [(theoId, 1)]),
      ]);
      await tester.tap(ring('Bins'));
      await h.settle(tester);
      await tester.tap(find.text(h.l10n.commonUndo));
      await h.settle(tester);
      expect(h.repo.calls, contains('undo bins'));
      await rest(tester);
      expect(names(tester), ['Bins', 'Dishes']);
      expect(ring('Bins'), findsOneWidget);
      expect(find.text('Theo did it 7 days ago'), findsOneWidget);
    });

    testWidgets('one that does not come back goes', (tester) async {
      await open(tester, [
        rhythmChore('shelf', 'Put up the shelf', frequency: 'none'),
        rhythmChore('dishes', 'Dishes'),
      ]);
      await tester.tap(ring('Put up the shelf'));
      await rest(tester);
      expect(names(tester), ['Dishes']);
      expect(find.byKey(const ValueKey('chores-done-lately')), findsOneWidget);
    });

    testWidgets('with reduced motion it is simply there', (tester) async {
      await open(
        tester,
        [
          rhythmChore('bins', 'Bins', did: [(theoId, 7)]),
          rhythmChore('dishes', 'Dishes', did: [(theoId, 1)]),
        ],
        still: true,
      );
      await tester.tap(ring('Bins'));
      await tester.pump();
      await tester.pump();
      expect(names(tester), ['Dishes', 'Bins']);
    });

    testWidgets('with the keyboard', (tester) async {
      await open(tester, [
        rhythmChore('bins', 'Bins'),
      ]);
      final turn = tester.getRect(ring('Bins'));
      var there = false;
      for (var i = 0; i < 12 && !there; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final at = FocusManager.instance.primaryFocus?.rect;
        there = at != null && turn.contains(at.center) && at.width < 60;
      }
      expect(there, isTrue, reason: 'the turn can be reached');
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await h.settle(tester);
      expect(h.repo.calls, contains('complete bins'));
    });
  });

  group('its turn, one tap away', () {
    Future<void> openTurn(WidgetTester tester, String name) async {
      await tester.tap(find.text(name).first);
      await h.settle(tester);
    }

    testWidgets('a housemate\'s: I\'ll take it, and back', (tester) async {
      await open(tester, [
        rhythmChore('bins', 'Bins', who: theoId, did: [('me', 7)]),
      ]);
      await openTurn(tester, 'Bins');
      expect(find.text(h.l10n.choreWhyRound('Theo')), findsOneWidget);
      await tester.tap(find.text(h.l10n.choreTurnTake));
      await h.settle(tester);
      expect(h.repo.calls, contains('hand bins me'));
      await tester.tap(find.text(h.l10n.commonUndo));
      await h.settle(tester);
      expect(h.repo.calls.last, 'hand bins $theoId');

      await openTurn(tester, 'Bins');
      await tester.tap(find.text(h.l10n.choreTurnTake));
      await rest(tester);
      expect(find.text(h.l10n.choreYourTurn), findsOneWidget);
    });

    testWidgets('mine: given to somebody', (tester) async {
      await open(tester, [
        rhythmChore('bins', 'Bins', did: [(theoId, 7)]),
      ]);
      await openTurn(tester, 'Bins');
      expect(find.text(h.l10n.choreTurnTake), findsNothing);
      // Two people-rows, each a name to press.
      await tester.tap(find.bySemanticsLabel(h.l10n.choreTurnTakesBy('Theo')));
      await h.settle(tester);
      expect(h.repo.calls, contains('hand bins $theoId'));
      expect(find.text(h.l10n.choreToastGiven('Bins', 'Theo')), findsOneWidget);
    });

    testWidgets('somebody did it already', (tester) async {
      await open(tester, [
        rhythmChore('bins', 'Bins', did: [('me', 7)]),
      ]);
      await openTurn(tester, 'Bins');
      final did = find.bySemanticsLabel(h.l10n.choreTurnDidItBy('Theo'));
      await tester.ensureVisible(did);
      await tester.pump();
      await tester.tap(did);
      await h.settle(tester);
      expect(h.repo.calls, contains('complete bins by $theoId'));
      expect(
          find.text(h.l10n.choreToastDoneBy('Bins', 'Theo')), findsOneWidget);
    });

    testWidgets('another day, or not this time', (tester) async {
      await open(tester, [
        rhythmChore('bins', 'Bins', did: [(theoId, 7)]),
        rhythmChore('hall', 'Hall', did: [(theoId, 7)]),
      ]);
      await openTurn(tester, 'Bins');
      await tester.tap(find.text(h.l10n.choreTurnTomorrow));
      await h.settle(tester);
      expect(h.repo.calls, contains('move bins 1'));
      await tester.tap(find.text(h.l10n.commonUndo));
      await h.settle(tester);
      expect(h.repo.calls.last, 'move bins 0');

      await openTurn(tester, 'Hall');
      await tester.tap(find.text(h.l10n.choreTurnNextTime));
      await h.settle(tester);
      expect(h.repo.calls, contains('move hall 7'),
          reason: 'still mine, a round later');
    });

    testWidgets('put away and taken up again', (tester) async {
      await open(tester, [
        rhythmChore('oven', 'Oven', did: [(theoId, 30)]),
        rhythmChore('attic', 'Attic', active: false, due: null),
      ]);
      await openTurn(tester, 'Oven');
      await tester.ensureVisible(find.text(h.l10n.chorePutAwayAction));
      await tester.tap(find.text(h.l10n.chorePutAwayAction));
      await h.settle(tester);
      expect(h.repo.calls, contains('put away oven'));

      await tester.tap(find.byKey(const ValueKey('chores-put-away')));
      await h.settle(tester);
      await openTurn(tester, 'Attic');
      await tester.tap(find.text(h.l10n.choreTakeUpAction));
      await h.settle(tester);
      expect(h.repo.calls, contains('take up attic'));
    });

    testWidgets('alone, nobody else is offered', (tester) async {
      await open(tester, [rhythmChore('bins', 'Bins')], solo: true);
      await openTurn(tester, 'Bins');
      expect(find.text(h.l10n.choreGiveTo), findsNothing);
      expect(find.text(h.l10n.choreDoneByOther), findsNothing);
      expect(find.text(h.l10n.choreDetailMarkDone), findsOneWidget);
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
      expect(h.repo.calls, contains('yes put_away oven'));
      // The next one waits for another day.
      expect(find.text(h.l10n.choreOfferRhythm('Hall', 10)), findsNothing);
    });

    testWidgets('it does not jump away while the chores are being done',
        (tester) async {
      await open(tester, [
        for (var i = 0; i < 4; i++)
          rhythmChore('c$i', 'Chore $i', due: -5, did: [(theoId, 12)]),
      ]);
      final before = top(tester, 'Chore 1');
      await tester.tap(ring('Chore 0'));
      await h.settle(tester);
      expect(top(tester, 'Chore 1'), before);
      await rest(tester);
      // Three wait now: it still stands, with the number as it is.
      expect(find.text(h.l10n.chorePiledUp(3)), findsOneWidget);
    });
  });

  testWidgets('who did what these days, and four weeks behind it',
      (tester) async {
    await open(
      tester,
      [
        rhythmChore('bins', 'Bins', due: 5, did: [('me', 2)]),
        rhythmChore('dishes', 'Dishes',
            who: theoId, due: 1, did: [(theoId, 1), (theoId, 3), ('me', 2)]),
      ],
      size: const Size(360, 1400),
    );
    expect(find.byKey(const ValueKey('chores-done-lately')), findsOneWidget);
    // Names and what they did; no sums side by side.
    expect(find.textContaining('Dishes ×2'), findsOneWidget);
    expect(find.textContaining('%'), findsNothing);
    await tester.tap(find.text(h.l10n.choreDoneLatelyTitle));
    await h.settle(tester);
    expect(find.text(h.l10n.choreWeeksTitle), findsWidgets);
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
    await open(tester, [
      rhythmChore('bins', 'Bins', did: null),
      old,
    ]);
    expect(names(tester), ['Bins', 'Hall']);
    // The one time it does know of.
    expect(find.byKey(const ValueKey('chores-done-lately')), findsOneWidget);
    await tester.tap(find.byTooltip(h.l10n.commonOptions));
    await h.settle(tester);
    expect(find.text(h.l10n.choreWeeksTitle), findsNothing);
    await tester.binding.handlePopRoute();
    await h.settle(tester);

    await tester.tap(find.text('Bins'));
    await h.settle(tester);
    expect(find.text(h.l10n.choreDoneByOther), findsNothing);
    // Handing a turn on is older than that.
    expect(find.text(h.l10n.choreGiveTo), findsOneWidget);
    await tester.tap(find.text(h.l10n.choreDetailMarkDone));
    await h.settle(tester);
    expect(h.repo.calls, contains('complete bins'));
  });

  testWidgets('a screen reader hears all the picture says', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester, [
      rhythmChore('bins', 'Bins',
          due: -6, did: [(theoId, 13)], category: 'Kitchen'),
      rhythmChore('hall', 'Hall', who: theoId, due: 1, did: [('me', 6)]),
    ]);
    expect(
      find.bySemanticsLabel('Bins, Your turn, today, Theo did it 13 days ago, '
          'Weekly, Kitchen'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel("Hall, Theo's turn, tomorrow, You did it 6 days "
          'ago, Weekly'),
      findsOneWidget,
    );
    expect(
      tester.getSemantics(ring('Bins')),
      matchesSemantics(
        label: h.l10n.choreMarkDone('Bins'),
        isButton: true,
        hasTapAction: true,
        isFocusable: true,
        hasFocusAction: true,
        hasEnabledState: true,
        isEnabled: true,
      ),
    );
    handle.dispose();
  });

  for (final locale in const [Locale('de'), Locale('fr'), Locale('en')]) {
    for (final scale in const [1.0, 2.0]) {
      testWidgets('$locale at 360 wide, text at $scale', (tester) async {
        await open(
          tester,
          [
            rhythmChore('a', 'Arbeitsplatten und Spritzschutz abwischen',
                did: [(theoId, 1), ('me', 3), (theoId, 6)]),
            rhythmChore('b', 'Bettwäsche wechseln', due: -9, did: [('me', 30)]),
            rhythmChore('c', 'Kühlschrank ausmisten', who: null),
            rhythmChore('d', 'Treppenhaus', who: theoId, due: 2),
            rhythmChore('e', 'Fenster', due: 60),
          ],
          locale: locale,
          textScale: scale,
          mode: ThemeMode.dark,
        );
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Kühlschrank ausmisten'));
        await h.settle(tester);
        expect(tester.takeException(), isNull);
        // The turn stands on one line of the screen in every row.
        await tester.binding.handlePopRoute();
        await h.settle(tester);
        final centres = {
          for (final name in ['Bettwäsche wechseln', 'Kühlschrank ausmisten'])
            tester.getCenter(ring(name)).dx.round(),
        };
        expect(centres, hasLength(1));
      });
    }
  }
}
