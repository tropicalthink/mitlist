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
import 'package:mitlist/widgets/app_button.dart';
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

CurrentChore _chore(String id, String name, {bool mine = false}) {
  final now = DateTime.now();
  return CurrentChore(
    chore: Chore(
      id: id,
      groupId: _groupId,
      name: name,
      rotationType: 'sequential',
      frequency: 'weekly',
      isActive: true,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    ),
    pendingAssignment: ChoreAssignment(
      id: 'a-$id',
      choreId: id,
      userId: mine ? 'me' : _aylin,
      status: 'pending',
      dueDate: now.add(const Duration(days: 2)),
      assignedAt: now,
      completedAt: null,
    ),
    dueStatus: 'due_soon',
    assignedToMe: mine,
    nextAssigneeUserId: _theo,
  );
}

class _Repo implements ChoreRepository {
  _Repo(this.chores);
  final List<CurrentChore> chores;

  @override
  Stream<List<CurrentChore>> watchCurrentChores(String groupId) async* {
    yield chores;
  }

  @override
  Future<List<CurrentChore>> getCurrentChoresOnce(String groupId) async =>
      chores;

  @override
  Future<void> refreshCurrentChores(String groupId) async {}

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

Finder _button(String text) =>
    find.byWidgetPredicate((w) => w is AppButton && w.text == text);

void main() {
  late AppLocalizations l10n;

  Future<void> pump(
    WidgetTester tester, {
    required List<CurrentChore> chores,
    Future<List<GroupMemberProfile>> Function()? members,
    Map<String, Object> prefs = const {},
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
          cachedGroupsProvider.overrideWith((ref) async => [_group]),
          choreRepositoryProvider.overrideWith((ref) async => _Repo(chores)),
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
    // The one-line row has no second "see everyone" button: the Everyone
    // chip right above it does that.
    expect(_button(l10n.choreSeeEveryonesChores), findsNothing);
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
}
