import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/screens/chores/chores_screen.dart';
import 'package:mitlist/services/chore_service.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/moments/pieces/ink_check.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

// plans/051 finding 5 and 6: Chores opens on the house when nothing is on
// me, and the detail sheet names people, never ids.

const _groupId = '11111111-1111-1111-1111-111111111111';
const _aylin = '4afc6a03-1111-4111-8111-111111111111';
const _theo = '742798b9-2222-4222-8222-222222222222';

final _group = Group(
  id: _groupId,
  name: 'Lindenstrasse 12',
  memberCount: 4,
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

CurrentChore _chore(String id, String name,
    {bool mine = false,
    int periodInterval = 1,
    List<String> weekdays = const [],
    String status = 'pending',
    bool doneBefore = false}) {
  final now = DateTime.now();
  return CurrentChore(
    chore: Chore(
      id: id,
      groupId: _groupId,
      name: name,
      rotationType: 'sequential',
      frequency: 'weekly',
      periodInterval: periodInterval,
      periodConfig: weekdays,
      isActive: true,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    ),
    pendingAssignment: ChoreAssignment(
      id: 'a-$id',
      choreId: id,
      userId: mine ? 'me' : _aylin,
      status: status,
      // Skipped here, the cache holds the next turn's day (a week on).
      dueDate: now.add(Duration(days: status == 'skipped' ? 9 : 2)),
      assignedAt: now,
      // Done on this device and not sent yet: the cache marks the turn.
      completedAt: status == 'completed' ? now : null,
    ),
    lastAssignment: doneBefore
        ? ChoreAssignment(
            id: 'last-$id',
            choreId: id,
            userId: _theo,
            status: 'completed',
            dueDate: now.subtract(const Duration(days: 5)),
            assignedAt: now.subtract(const Duration(days: 9)),
            completedAt: now.subtract(const Duration(days: 5)),
          )
        : null,
    dueStatus: 'due_soon',
    assignedToMe: mine,
    nextAssigneeUserId: _theo,
  );
}

class _Repo implements ChoreRepository {
  _Repo(this.chores, {this.emitAfterRefresh = false});
  final List<CurrentChore> chores;

  /// Answers the watch again once a refresh lands, as the cache does when
  /// the server's copy is written (an empty household stops loading then).
  final bool emitAfterRefresh;
  final Completer<void> _refreshed = Completer<void>();
  final List<String> calls = [];

  /// Holds reads after the first paint, like a database query or the
  /// network that has not answered yet.
  Completer<void>? gate;
  int _watches = 0;

  Future<void> _wait() async {
    if (gate != null) await gate!.future;
  }

  @override
  Stream<List<CurrentChore>> watchCurrentChores(String groupId) async* {
    if (_watches++ > 0) await _wait();
    yield chores;
    if (emitAfterRefresh) {
      await _refreshed.future;
      yield chores;
    }
  }

  @override
  Future<List<CurrentChore>> getCurrentChoresOnce(String groupId) async {
    await _wait();
    return chores;
  }

  @override
  Future<void> refreshCurrentChores(String groupId) => _wait().then((_) {
        calls.add('refresh');
        if (!_refreshed.isCompleted) _refreshed.complete();
      });

  @override
  Future<void> completeOfflineFirst(String choreId, {String? groupId}) async =>
      calls.add('complete $choreId');

  @override
  Future<void> skipOfflineFirst(String choreId,
          {String? reason, String? groupId}) async =>
      calls.add('skip $choreId');

  @override
  Future<void> rescheduleOfflineFirst(String choreId, DateTime dueDate,
          {String? groupId}) async =>
      calls.add('reschedule $choreId');

  @override
  Future<void> undoOfflineFirst(String choreId, {String? groupId}) async =>
      calls.add('undo $choreId');

  @override
  void attachSse(dynamic sseService, String groupId) {}

  @override
  void detachSse() {}

  @override
  Future<CurrentChore?> getCachedChore(String groupId, String choreId) async =>
      chores.where((c) => c.chore.id == choreId).firstOrNull;

  @override
  Future<List<ChoreSubtask>> getCachedSubtasks(String choreId) async =>
      const [];

  @override
  Future<List<ChoreSubtask>> loadSubtasks(String choreId) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _Groups implements GroupService {
  _Groups(this.members);
  final Future<List<GroupMemberProfile>> Function() members;

  @override
  Future<List<GroupMemberProfile>> listMembers(String groupId) => members();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _Chores implements ChoreService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

void main() {
  late AppLocalizations l10n;

  late _Repo repo;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> pump(
    WidgetTester tester, {
    required List<CurrentChore> chores,
    Future<List<GroupMemberProfile>> Function()? members,
    Map<String, Object> prefs = const {},
    Future<List<Group>> Function()? groups,
    bool emitAfterRefresh = false,
  }) async {
    SharedPreferences.setMockInitialValues({
      'current_group_id': _groupId,
      ...prefs,
    });
    await tester.binding.setSurfaceSize(const Size(500, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          cachedGroupsProvider.overrideWith(
            (ref) async => groups != null ? await groups() : [_group],
          ),
          choreRepositoryProvider.overrideWith(
            (ref) async =>
                repo = _Repo(chores, emitAfterRefresh: emitAfterRefresh),
          ),
          choreServiceProviderAsync.overrideWith((ref) async => _Chores()),
          groupServiceProviderAsync.overrideWith(
            (ref) async => _Groups(
              members ??
                  () async => [
                        const GroupMemberProfile(
                          userId: _aylin,
                          displayName: 'Aylin Demir',
                          role: 'member',
                        ),
                        const GroupMemberProfile(
                          userId: _theo,
                          displayName: 'Theo Laurent',
                          role: 'member',
                        ),
                      ],
            ),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) {
              l10n = AppLocalizations.of(context)!;
              return const ChoresScreen();
            },
          ),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('while chores load there is no stray button', (tester) async {
    final never = Completer<List<Group>>();
    await pump(tester, chores: const [], groups: () => never.future);

    // Not "Households": the screen does not know yet whether there is one.
    expect(find.text(l10n.choreAddHouseholds), findsNothing);
    expect(find.text(l10n.choreAddChore), findsNothing);
  });

  testWidgets('opens on everyone when nothing is on me', (tester) async {
    await pump(
      tester,
      chores: [
        _chore('c1', 'Clean the bathroom'),
        _chore('c2', 'Take out the bins'),
      ],
    );

    expect(find.text('Clean the bathroom'), findsOneWidget);
    expect(find.text('Take out the bins'), findsOneWidget);
    expect(find.text(l10n.choreNothingOnYou), findsNothing);
  });

  testWidgets('a saved "Me" still opens on everyone while Me is empty', (
    tester,
  ) async {
    await pump(
      tester,
      chores: [_chore('c1', 'Clean the bathroom')],
      prefs: {'chores_filter_me': true},
    );

    expect(find.text('Clean the bathroom'), findsOneWidget);
  });

  testWidgets('with something on me it opens on Me', (tester) async {
    await pump(
      tester,
      chores: [
        _chore('c1', 'Clean the bathroom'),
        _chore('c2', 'Water the plants', mine: true),
      ],
    );

    expect(find.text('Water the plants'), findsOneWidget);
    expect(find.text('Clean the bathroom'), findsNothing);
  });

  testWidgets('choosing Me with nothing on me says so in one line', (
    tester,
  ) async {
    await pump(tester, chores: [_chore('c1', 'Clean the bathroom')]);

    await tester.tap(find.text(l10n.choreMeLabel(0)));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(find.text('Clean the bathroom'), findsNothing);
    expect(find.text(l10n.choreNothingOnYou), findsOneWidget);
  });

  testWidgets('a row reads "first name · due", the rest lives in the detail', (
    tester,
  ) async {
    await pump(tester, chores: [_chore('c1', 'Clean the bathroom')]);

    expect(find.textContaining(RegExp(r'^Aylin · ')), findsOneWidget);
    // Frequency, next up and full names move to the detail sheet.
    expect(find.text(l10n.choreFrequencyWeekly), findsNothing);
    expect(find.textContaining('Theo'), findsNothing);
    expect(find.textContaining('Aylin Demir'), findsNothing);
  });

  testWidgets('the detail sheet names whose turn it is', (tester) async {
    await pump(tester, chores: [_chore('c1', 'Clean the bathroom')]);

    await tester.tap(find.text('Clean the bathroom'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }

    expect(find.text(l10n.choreDetailAssignee), findsOneWidget);
    expect(find.text('Aylin Demir'), findsWidgets);
    expect(find.text('Theo Laurent'), findsWidgets);
  });

  testWidgets('without the roster the sheet shows no user ids', (tester) async {
    // Offline on a cold start: the members request fails.
    await pump(
      tester,
      chores: [_chore('c1', 'Clean the bathroom')],
      members: () async => throw StateError('offline'),
    );

    await tester.tap(find.text('Clean the bathroom'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }

    expect(find.text(l10n.choreDetailTitle), findsOneWidget);
    expect(find.textContaining('4afc6a03'), findsNothing);
    expect(find.textContaining('742798b9'), findsNothing);
  });

  testWidgets('a section reads soonest first, with its days in words', (
    tester,
  ) async {
    CurrentChore due(String id, String name, int days) {
      final base = _chore(id, name);
      final turn = base.pendingAssignment!;
      final now = DateTime.now();
      return CurrentChore(
        chore: base.chore,
        pendingAssignment: ChoreAssignment(
          id: turn.id,
          choreId: turn.choreId,
          userId: turn.userId,
          status: turn.status,
          dueDate: DateTime(now.year, now.month, now.day + days, 9),
          assignedAt: turn.assignedAt,
          completedAt: null,
        ),
        dueStatus: base.dueStatus,
        assignedToMe: false,
      );
    }

    await pump(tester, chores: [
      due('c1', 'Bathroom', 3),
      due('c2', 'Vacuum', 1),
      due('c3', 'Plants', 2),
    ]);
    final ys = [
      for (final name in ['Vacuum', 'Plants', 'Bathroom'])
        tester.getTopLeft(find.text(name)).dy,
    ];
    expect(ys, [...ys]..sort());
    expect(find.textContaining(l10n.momentDayTomorrow), findsOneWidget);
  });

  // Journey 3: the turn passing on is confirmed where the person looks.
  testWidgets("marking someone else's turn done says who is next", (
    tester,
  ) async {
    await pump(tester, chores: [_chore('c1', 'Clean the bathroom')]);

    await tester.tap(find.byType(InkCheck));
    await settle(tester);

    expect(repo.calls, contains('complete c1'));
    // The turn was due in two days: a week after that. The row says it as
    // the stamp lifts (plan 072); the toast carries Undo.
    final now = DateTime.now();
    final back =
        DateFormat.MMMd().format(DateTime(now.year, now.month, now.day + 9));
    expect(find.text(l10n.momentChoreNext('Theo', back)), findsOneWidget);
    expect(find.text(l10n.choreDoneSnackbar('Clean the bathroom')),
        findsOneWidget);
    // Then the row settles out into the ledger.
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    // The ledger row shows the turn has moved on before the server answers
    // (the ledger starts folded).
    await tester.tap(find.text('Done recently'));
    await settle(tester);
    expect(find.text(l10n.choreSomeonesTurn('Theo Laurent')), findsOneWidget);
  });

  // The server's own rule (choreschedule.NextDueForRule) picks the next
  // turn; the toast names that day, not a plain week out.
  for (final (name, interval, weekdays, days) in [
    // Done two days early (the turn is due in two days): the next turn
    // counts from the turn's own day.
    ('every 2 weeks', 2, const <String>[], 16),
    (
      'weekly on every day',
      1,
      const [
        'monday',
        'tuesday',
        'wednesday',
        'thursday',
        'friday',
        'saturday',
        'sunday'
      ],
      3
    ),
  ]) {
    testWidgets('done on a chore $name names its real next day', (
      tester,
    ) async {
      await pump(tester, chores: [
        _chore('c1', 'Clean the bathroom',
            periodInterval: interval, weekdays: weekdays),
      ]);

      await tester.tap(find.byType(InkCheck));
      await settle(tester);

      // Within the week ahead the row names the weekday, else the date.
      final now = DateTime.now();
      final date = DateTime(now.year, now.month, now.day + days);
      final back = days < 7
          ? DateFormat.EEEE().format(date)
          : DateFormat.MMMd().format(date);
      expect(find.text(l10n.momentChoreNext('Theo', back)), findsOneWidget);
    });
  }

  // Done here, not yet sent: the cache marks the turn completed (that is
  // what the screen redraws from right after Done), and Done recently
  // still says whose turn is next and when it is back.
  testWidgets('a turn done but not yet sent keeps its next turn', (
    tester,
  ) async {
    await pump(tester, chores: [
      _chore('c1', 'Clean the bathroom', status: 'completed'),
    ]);

    // Done recently starts folded.
    await tester.tap(find.text('Done recently'));
    await settle(tester);
    expect(find.text(l10n.choreSomeonesTurn('Theo Laurent')), findsOneWidget);
    // Due in two days, done now: a week after the turn's day.
    final now = DateTime.now();
    final back =
        DateFormat.MMMd().format(DateTime(now.year, now.month, now.day + 9));
    expect(find.textContaining(back), findsWidgets);
  });

  // Skipped here, not yet sent: the chore stays on the list as the next
  // person's turn (as the server will make it), so its sheet, and Undo,
  // are still there.
  testWidgets('a turn skipped but not yet sent shows the next turn', (
    tester,
  ) async {
    await pump(tester, chores: [
      _chore('c1', 'Clean the bathroom', status: 'skipped'),
    ]);

    expect(find.text('Clean the bathroom'), findsOneWidget);
    // The row's line names whose turn it is by first name.
    expect(find.textContaining('Theo'), findsOneWidget);
    expect(find.textContaining('Aylin'), findsNothing);
    // On the day the cache holds for it (Move to tomorrow changes that day).
    final now = DateTime.now();
    final day =
        DateFormat.MMMd().format(DateTime(now.year, now.month, now.day + 9));
    expect(find.textContaining(day), findsWidgets);

    // Its sheet agrees: Theo's turn, not the one Aylin skipped.
    await tester.tap(find.text('Clean the bathroom'));
    await settle(tester);
    expect(find.textContaining('Aylin'), findsNothing);
    expect(find.textContaining('Theo'), findsWidgets);
  });

  // Skipped here (the turn was due in two days), the row is the next
  // person's turn, due a week after that day; Done on it now counts from
  // that turn's day, as the server will: sixteen days out.
  testWidgets('Done on a turn skipped here names the day after that turn', (
    tester,
  ) async {
    await pump(tester, chores: [
      _chore('c1', 'Clean the bathroom', status: 'skipped'),
    ]);

    await tester.tap(find.byType(InkCheck));
    await settle(tester);

    final now = DateTime.now();
    final back =
        DateFormat.MMMd().format(DateTime(now.year, now.month, now.day + 16));
    expect(find.textContaining(back), findsWidgets);
  });

  testWidgets('skipping says who is next and can be undone', (tester) async {
    await pump(tester, chores: [_chore('c1', 'Clean the bathroom')]);

    await tester.tap(find.text('Clean the bathroom'));
    await settle(tester);
    await tester.tap(find.text(l10n.commonSkip));
    await settle(tester);
    // The reason dialog's own Skip.
    await tester.tap(find.text(l10n.commonSkip).last);
    await settle(tester);

    expect(repo.calls, contains('skip c1'));
    expect(
      find.text(l10n.choreSkippedNextSnackbar('Clean the bathroom', 'Theo')),
      findsOneWidget,
    );
    await tester.tap(find.text(l10n.commonUndo));
    await settle(tester);
    expect(repo.calls, contains('undo c1'));
  });

  // The row moves to tomorrow where the person is looking: no toast repeats
  // it (plan 072).
  testWidgets('moving a chore to tomorrow says nothing more', (tester) async {
    await pump(tester, chores: [_chore('c1', 'Clean the bathroom')]);

    await tester.tap(find.text('Clean the bathroom'));
    await settle(tester);
    await tester.tap(find.text(l10n.choreDetailMoveToTomorrow));
    await settle(tester);

    expect(repo.calls, contains('reschedule c1'));
    expect(
      find.text(l10n.choreMovedToTomorrowSnackbar('Clean the bathroom')),
      findsNothing,
    );
  });

  testWidgets('undoing the last turn from the sheet confirms it', (
    tester,
  ) async {
    await pump(tester, chores: [
      _chore('c1', 'Clean the bathroom', doneBefore: true),
      _chore('c2', 'Take out the bins'),
    ]);

    // Nothing to take back on a chore never done.
    await tester.tap(find.text('Take out the bins'));
    await settle(tester);
    expect(find.text(l10n.choreDetailUndoLast), findsNothing);
    await tester.binding.handlePopRoute();
    await settle(tester);

    await tester.tap(find.text('Clean the bathroom'));
    await settle(tester);
    await tester.ensureVisible(find.text(l10n.choreDetailUndoLast));
    await tester.pump();
    await tester.tap(find.text(l10n.choreDetailUndoLast));
    await settle(tester);

    expect(repo.calls, contains('undo c1'));
    expect(
      find.text(l10n.choreUndoneSnackbar('Clean the bathroom')),
      findsOneWidget,
    );
  });

  testWidgets('pull to refresh keeps the chores on screen', (tester) async {
    await pump(tester, chores: [_chore('c1', 'Clean the bathroom')]);

    repo.gate = Completer<void>();
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, 400),
      1000,
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Clean the bathroom'), findsOneWidget,
          reason: 'frame $i');
    }
    repo.gate!.complete();
    await settle(tester);
    expect(repo.calls, contains('refresh'));
    expect(find.text('Clean the bathroom'), findsOneWidget);
  });

  testWidgets('one short summary over the queue; the split is a tap away', (
    tester,
  ) async {
    await pump(tester, chores: [_chore('c1', 'Bins', mine: true)]);

    // No split row and no "all clear" line competing with the chores.
    expect(find.text(l10n.choreHowItSplits), findsNothing);
    expect(find.textContaining('overdue'), findsNothing);

    await tester.tap(find.text(l10n.choreYoureClear));
    await settle(tester);
    expect(find.text(l10n.choreLoadTitle), findsOneWidget);
  });

  testWidgets('How it splits is also in the options menu', (tester) async {
    await pump(tester, chores: [_chore('c1', 'Bins', mine: true)]);

    await tester.tap(find.byTooltip(l10n.commonOptions));
    await settle(tester);
    await tester.tap(find.text(l10n.choreHowItSplits));
    await settle(tester);
    expect(find.text(l10n.choreLoadTitle), findsOneWidget);
  });

  testWidgets('a household with no chores yet: common chores, or your own', (
    tester,
  ) async {
    await pump(tester, chores: const [], emitAfterRefresh: true);

    expect(find.text(l10n.choreStarterOpen), findsOneWidget);
    expect(find.text(l10n.choreAddAChore), findsOneWidget);
    // Zones and the split have nothing to work on yet.
    expect(find.byTooltip(l10n.commonOptions), findsNothing);
    expect(find.text(l10n.choreAddChore), findsNothing);
  });

  // A joiner's first look at Chores is the queue; the house's last two days
  // of finished chores wait behind one line.
  testWidgets('Done recently starts folded to its header; a tap opens it',
      (tester) async {
    final now = DateTime.now();
    final bins = _chore('c1', 'Bins out');
    await pump(tester, chores: [
      CurrentChore(
        chore: bins.chore,
        pendingAssignment: bins.pendingAssignment,
        lastAssignment: ChoreAssignment(
          id: 'done-c1',
          choreId: 'c1',
          userId: _aylin,
          status: 'completed',
          dueDate: now.subtract(const Duration(hours: 3)),
          assignedAt: now.subtract(const Duration(days: 7)),
          completedAt: now.subtract(const Duration(hours: 3)),
        ),
        dueStatus: bins.dueStatus,
        assignedToMe: false,
        nextAssigneeUserId: _theo,
      ),
    ]);

    expect(find.text('Done recently'), findsOneWidget);
    // Only the queue's row: the ledger's is folded away.
    expect(find.text('Bins out'), findsOneWidget);

    await tester.tap(find.text('Done recently'));
    await settle(tester);
    expect(find.text('Bins out'), findsNWidgets(2));
  });
}
