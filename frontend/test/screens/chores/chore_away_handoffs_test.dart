import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show appDatabaseProvider;
import 'package:mitlist/providers/ripple_provider.dart';
import 'package:mitlist/router.dart' show currentGroupIdProvider;
import 'package:mitlist/screens/chores/chores_screen.dart';
import 'package:mitlist/storage/app_database.dart' show AppDatabase;
import 'package:mitlist/utils/chore_turn.dart';
import 'package:mitlist/utils/chore_words.dart';
import 'package:mitlist/utils/ripples.dart';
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
  _OneHousehold(List<MemberAway> away) : super(away: away);

  @override
  Future<List<MemberAway>?> listAway(String groupId) async =>
      groupId == choresGroupId ? away : throw StateError('offline');
}

/// Away until the reader says they are back.
class _BackEarly extends OfflineChoreService {
  _BackEarly(MemberAway mine) : super(away: [mine]);

  bool _back = false;

  @override
  Future<List<MemberAway>?> listAway(String groupId) async =>
      _back ? const [] : away;

  @override
  Future<void> clearAway(String groupId) async => _back = true;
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
    await h.pump(
      tester,
      chores: [_handed('c1', 'Bins', until)],
    );
    expect(
      find.text(h.l10n
          .momentAwayHandedDate('Aylin', DateFormat.MMMd('en').format(until))),
      findsOneWidget,
    );
  });

  test('a shortened month at the end of the sentence has one full stop',
      () async {
    await initializeDateFormatting('fr');
    final line = choreHandedLine(
      lookupAppLocalizations(const Locale('fr')),
      ChoreTurn.of(_handed('c1', 'Bins', DateTime(2027, 1, 4)),
          me: theoId, now: DateTime(2026, 12, 26)),
      ChorePeople(
          me: theoId, fullNames: const {theoId: 'Theo', aylinId: 'Aylin'}),
      now: DateTime(2026, 12, 26),
    );
    expect(line, endsWith('jusqu’au 4 janv.'));
    expect(line, isNot(contains('..')));
  });

  testWidgets('a turn passed on because someone left says nothing more',
      (tester) async {
    await h.pump(
      tester,
      chores: [
        _handed('c1', 'Bins', today.add(const Duration(days: 3)),
            reason: 'leaving'),
      ],
    );
    expect(find.textContaining('this one’s yours'), findsNothing);
  });

  testWidgets('German at 360 wide', (tester) async {
    final until = today.add(const Duration(days: 3));
    await h.pump(tester,
        chores: [_handed('c1', 'Mülleimer', until)],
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
    await h.pump(tester, chores: chores, away: [ended], userId: 'me');
    expect(find.text(h.l10n.momentAwayBack), findsOneWidget);

    // The next visit, with what this one remembered.
    final prefs = await SharedPreferences.getInstance();
    final kept = {
      for (final key in prefs.getKeys())
        if (prefs.get(key) case final Object value) key: value,
    };
    await tester.pumpWidget(const SizedBox());
    await h.pump(tester,
        chores: chores, away: [ended], userId: 'me', prefs: kept);
    expect(find.text(h.l10n.momentAwayBack), findsNothing);
  });

  testWidgets('back early: the turns passed on are not said to be back',
      (tester) async {
    final until = today.add(const Duration(days: 3));
    await h.pump(tester,
        chores: [houseChore('c1', 'Bins', mine: true)],
        userId: 'me',
        overrides: [
          choreServiceProviderAsync.overrideWith((ref) async => _BackEarly(
              MemberAway(
                  userId: 'me',
                  startsOn: today.subtract(const Duration(days: 2)),
                  endsOn: until,
                  handed: 2))),
        ]);
    expect(find.text(h.l10n.choreAwayBack), findsOneWidget);
    await tester.tap(find.text(h.l10n.choreAwayBack));
    await tester.pump();
    await h.settle(tester);
    expect(find.text(h.l10n.choreAwayBack), findsNothing);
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

  testWidgets('a housemate the note says is away is not told a second time',
      (tester) async {
    final until = today.add(const Duration(days: 5));
    final away = [
      MemberAway(userId: aylinId, startsOn: today, endsOn: until),
    ];
    final line =
        h.l10n.choreAwayOne('Aylin', DateFormat.MMMd('en').format(until));
    final now = DateTime.now();
    await h.pump(tester,
        chores: [
          rhythmChore('c1', 'Bins',
              turn: ChoreAssignment(
                id: 'a1',
                choreId: 'c1',
                userId: 'me',
                status: 'pending',
                dueDate: DateTime(now.year, now.month, now.day, 12),
                assignedAt: now,
                completedAt: null,
                handedFrom: aylinId,
                handedReason: 'away',
                awayEndsOn: until,
              )),
        ],
        away: away,
        userId: 'me');
    expect(h.note(tester).join(' '), contains('Aylin’s away'));
    expect(find.text(line), findsNothing);
  });

  group('time away that no longer holds', () {
    final until = today.add(const Duration(days: 5));
    Future<void> visit(WidgetTester tester, List<MemberAway> away,
            {DateTime? from}) =>
        h.pump(
          tester,
          chores: [houseChore('c1', 'Bins', mine: true)],
          away: away,
          userId: 'me',
          prefs: {
            RippleLedger.prefKey('me', choresGroupId): RippleLedger(
              since: today.subtract(const Duration(days: 9)),
            ).encode(),
          },
          overrides: [
            householdRipplesProvider.overrideWith((ref, _) async => [
                  Ripple(
                    id: 'hc:1',
                    kind: RippleKind.away,
                    at: DateTime.now().subtract(const Duration(hours: 2)),
                    actorId: aylinId,
                    personId: aylinId,
                    personName: 'Aylin',
                    from: from ?? today,
                    until: until,
                  ),
                ]),
          ],
        );
    String told() =>
        h.l10n.momentRippleAway('Aylin', DateFormat.MMMd('en').format(until));

    testWidgets('a housemate still away is told', (tester) async {
      await visit(tester, [
        MemberAway(userId: aylinId, startsOn: today, endsOn: until),
      ]);
      expect(find.text(told()), findsOneWidget);
    });

    testWidgets('time away that has not started says from when',
        (tester) async {
      final from = today.add(const Duration(days: 3));
      await visit(
          tester,
          [
            MemberAway(userId: aylinId, startsOn: from, endsOn: until),
          ],
          from: from);
      final day = DateFormat.MMMd('en').format;
      expect(
          find.text(
              h.l10n.momentRippleAwayLater('Aylin', day(from), day(until))),
          findsOneWidget);
    });

    testWidgets('a housemate who took it back is not said to be away',
        (tester) async {
      await visit(tester, const []);
      expect(find.text(told()), findsNothing);
    });

    testWidgets('nor till the day they first said, once they changed it',
        (tester) async {
      await visit(tester, [
        MemberAway(
            userId: aylinId,
            startsOn: today,
            endsOn: today.add(const Duration(days: 2))),
      ]);
      expect(find.text(told()), findsNothing);
    });
  });

  testWidgets('back in one household says nothing in the other',
      (tester) async {
    final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    addTearDown(db.close);
    const otherId = '99999999-9999-4999-8999-999999999999';
    final other = Group(
      id: otherId,
      name: 'Allotment',
      memberCount: 3,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    await h.pump(tester,
        chores: [houseChore('c1', 'Bins', mine: true)],
        userId: 'me',
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          cachedGroupsProvider
              .overrideWith((ref) async => [choresGroup, other]),
          choreServiceProviderAsync.overrideWith((ref) async => _AwayByGroup({
                choresGroupId: [
                  MemberAway(
                    userId: 'me',
                    startsOn: today.subtract(const Duration(days: 6)),
                    endsOn: today.subtract(const Duration(days: 1)),
                    handed: 2,
                  ),
                ],
                otherId: [
                  MemberAway(
                      userId: aylinId,
                      startsOn: today,
                      endsOn: today.add(const Duration(days: 2))),
                ],
              })),
        ]);
    expect(find.text(h.l10n.momentAwayBack), findsOneWidget);

    final container =
        ProviderScope.containerOf(tester.element(find.byType(ChoresScreen)));
    container.read(currentGroupIdProvider.notifier).state = otherId;
    // The old household's subscriptions end outside the test's fake clock.
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await h.settle(tester);
    }
    expect(find.text(h.l10n.momentAwayBack), findsNothing);
    expect(
        find.text(h.l10n.choreAwayOne('Aylin',
            DateFormat.MMMd('en').format(today.add(const Duration(days: 2))))),
        findsOneWidget);
  });
}

class _AwayByGroup extends OfflineChoreService {
  _AwayByGroup(this.byGroup) : super();
  final Map<String, List<MemberAway>> byGroup;

  @override
  Future<List<MemberAway>?> listAway(String groupId) async => byGroup[groupId];
}
