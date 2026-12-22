import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/router.dart' show currentGroupIdProvider;
import 'package:mitlist/screens/chores/chores_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/chores_harness.dart';

/// Plan 072 thread 6: a turn passed to you because someone is away says
/// whose and till when; once you are back, "Your turns are yours again."
CurrentChore _handed(String id, String name, DateTime until,
    {String reason = 'away'}) {
  final base = houseChore(id, name, mine: true);
  final turn = base.pendingAssignment!;
  return CurrentChore(
    chore: base.chore,
    pendingAssignment: ChoreAssignment(
      id: turn.id,
      choreId: turn.choreId,
      userId: turn.userId,
      status: turn.status,
      dueDate: turn.dueDate,
      assignedAt: turn.assignedAt,
      completedAt: null,
      handedFrom: aylinId,
      handedReason: reason,
      awayEndsOn: until,
    ),
    dueStatus: base.dueStatus,
    assignedToMe: true,
    nextAssigneeUserId: base.nextAssigneeUserId,
  );
}

/// Answers for the first household only; the other's server is unreachable.
class _OneHousehold extends OfflineChoreService {
  _OneHousehold(List<MemberAway> away) : super(load: const [], away: away);

  @override
  Future<List<MemberAway>?> listAway(String groupId) async =>
      groupId == choresGroupId ? away : throw StateError('offline');
}

void main() {
  final h = ChoresHarness();
  final today = DateUtils.dateOnly(DateTime.now());

  for (final (mode, reduce) in const [
    (ThemeMode.light, false),
    (ThemeMode.dark, false),
    (ThemeMode.light, true),
  ]) {
    testWidgets(
        'a turn handed on for time away says whose, till the weekday '
        '(${mode.name}${reduce ? ', reduced motion' : ''})', (tester) async {
      final until = today.add(const Duration(days: 3));
      await h.pump(
        tester,
        chores: [_handed('c1', 'Bins', until)],
        load: const [],
        mode: mode,
        wrap: reduce
            ? (child) => Builder(
                builder: (context) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(disableAnimations: true),
                    child: child))
            : null,
      );
      expect(
        find.text(h.l10n
            .momentAwayHandedDay('Aylin', DateFormat.EEEE('en').format(until))),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('further ahead, the line names the date', (tester) async {
    final until = today.add(const Duration(days: 12));
    await h
        .pump(tester, chores: [_handed('c1', 'Bins', until)], load: const []);
    expect(
      find.text(h.l10n
          .momentAwayHandedDate('Aylin', DateFormat.MMMd('en').format(until))),
      findsOneWidget,
    );
  });

  testWidgets('a turn passed on because someone left says nothing more',
      (tester) async {
    await h.pump(tester, chores: [
      _handed('c1', 'Bins', today.add(const Duration(days: 3)),
          reason: 'leaving'),
    ], load: const []);
    expect(find.textContaining('this one’s yours'), findsNothing);
  });

  testWidgets('German at 360 wide', (tester) async {
    final until = today.add(const Duration(days: 3));
    await h.pump(tester,
        chores: [_handed('c1', 'Mülleimer', until)],
        load: const [],
        locale: const Locale('de'),
        size: const Size(360, 800));
    expect(
      find.text(h.l10n
          .momentAwayHandedDay('Aylin', DateFormat.EEEE('de').format(until))),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('back from time away: said once, on the first visit after',
      (tester) async {
    final ended = MemberAway(
      userId: 'me',
      startsOn: today.subtract(const Duration(days: 6)),
      endsOn: today.subtract(const Duration(days: 1)),
      handed: 2,
    );
    final chores = [houseChore('c1', 'Bins', mine: true)];
    await h.pump(tester,
        chores: chores, load: const [], away: [ended], userId: 'me');
    expect(find.text(h.l10n.momentAwayBack), findsOneWidget);

    // The next visit, with what this one remembered.
    final prefs = await SharedPreferences.getInstance();
    final kept = {
      for (final key in prefs.getKeys())
        if (prefs.get(key) case final Object value) key: value,
    };
    await tester.pumpWidget(const SizedBox());
    await h.pump(tester,
        chores: chores,
        load: const [],
        away: [ended],
        userId: 'me',
        prefs: kept);
    expect(find.text(h.l10n.momentAwayBack), findsNothing);
  });

  testWidgets("another household's time away stays behind on a switch",
      (tester) async {
    const otherId = '99999999-9999-4999-8999-999999999999';
    final other = Group(
      id: otherId,
      name: 'Elsewhere',
      memberCount: 2,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    final until = today.add(const Duration(days: 2));
    await h.pump(
      tester,
      chores: [houseChore('c1', 'Bins', mine: true)],
      userId: 'me',
      overrides: [
        cachedGroupsProvider.overrideWith((ref) async => [choresGroup, other]),
        choreServiceProviderAsync.overrideWith((ref) async => _OneHousehold([
              MemberAway(
                userId: 'me',
                startsOn: today.subtract(const Duration(days: 6)),
                endsOn: today.subtract(const Duration(days: 1)),
                handed: 2,
              ),
              MemberAway(userId: theoId, startsOn: today, endsOn: until),
            ])),
      ],
    );
    expect(find.text(h.l10n.momentAwayBack), findsOneWidget);

    await ProviderScope.containerOf(tester.element(find.byType(ChoresScreen)))
        .read(currentGroupIdProvider.notifier)
        .set(otherId);
    await tester.pump();
    // The first household's finished stream is let go of in real time.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await h.settle(tester);
    expect(find.text('Bins'), findsOneWidget);
    expect(find.text(h.l10n.momentAwayBack), findsNothing);
    expect(
        find.text(
            h.l10n.choreAwayOne('Theo', DateFormat.MMMd('en').format(until))),
        findsNothing);
  });

  testWidgets('time away that passed nothing on says nothing on return',
      (tester) async {
    await h.pump(tester,
        chores: [houseChore('c1', 'Bins', mine: true)],
        load: const [],
        userId: 'me',
        away: [
          MemberAway(
            userId: 'me',
            startsOn: today.subtract(const Duration(days: 6)),
            endsOn: today.subtract(const Duration(days: 1)),
          ),
        ]);
    expect(find.text(h.l10n.momentAwayBack), findsNothing);
  });
}
