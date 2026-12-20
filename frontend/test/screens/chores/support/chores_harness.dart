import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/repositories/group_repository.dart';
import 'package:mitlist/screens/chores/chores_screen.dart';
import 'package:mitlist/services/chore_service.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A Chores tab over an in-memory household, for the 064 chores tests.
const choresGroupId = '11111111-1111-1111-1111-111111111111';
const aylinId = '4afc6a03-1111-4111-8111-111111111111';
const theoId = '742798b9-2222-4222-8222-222222222222';

final choresGroup = Group(
  id: choresGroupId,
  name: 'Lindenstrasse 12',
  memberCount: 3,
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

CurrentChore houseChore(
  String id,
  String name, {
  bool mine = false,
  String? assignee,
  String? category,
  ChoreAssignment? last,
  String frequency = 'weekly',
}) {
  final now = DateTime.now();
  return CurrentChore(
    chore: Chore(
      id: id,
      groupId: choresGroupId,
      name: name,
      rotationType: 'sequential',
      frequency: frequency,
      category: category,
      isActive: true,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    ),
    pendingAssignment: ChoreAssignment(
      id: 'a-$id',
      choreId: id,
      userId: mine ? 'me' : (assignee ?? aylinId),
      status: 'pending',
      dueDate: now.add(const Duration(days: 2)),
      assignedAt: now,
      completedAt: null,
    ),
    lastAssignment: last,
    dueStatus: 'due_soon',
    assignedToMe: mine,
    nextAssigneeUserId: theoId,
  );
}

class FakeChoreRepo implements ChoreRepository {
  FakeChoreRepo(this.chores);
  final List<CurrentChore> chores;
  final List<String> calls = [];
  final List<CreateChoreRequest> created = [];
  final Completer<void> _refreshed = Completer<void>();

  /// Answers again once a refresh lands, as the cache does when the
  /// server's copy is written (an empty household stops loading then).
  @override
  Stream<List<CurrentChore>> watchCurrentChores(String groupId) async* {
    yield chores;
    await _refreshed.future;
    yield chores;
  }

  @override
  Future<List<CurrentChore>> getCurrentChoresOnce(String groupId) async =>
      chores;

  @override
  Future<void> refreshCurrentChores(String groupId) async {
    calls.add('refresh');
    if (!_refreshed.isCompleted) _refreshed.complete();
  }

  @override
  Future<ChoreCreateResult> createOfflineFirst(
    CreateChoreRequest req, {
    Duration syncWindow = Duration.zero,
  }) async {
    created.add(req);
    return ChoreCreateResult(
      chore: Chore(
        id: 'local-${created.length}',
        groupId: req.groupId,
        name: req.name,
        rotationType: 'sequential',
        frequency: req.frequency,
        isActive: true,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
      synced: false,
    );
  }

  @override
  Future<void> completeOfflineFirst(String choreId, {String? groupId}) async =>
      calls.add('complete $choreId');

  @override
  Future<void> undoOfflineFirst(String choreId, {String? groupId}) async =>
      calls.add('undo $choreId');

  @override
  String resolveId(String id) => id;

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

class FakeGroupRepo implements GroupRepository {
  FakeGroupRepo(this.group);
  Group group;
  final List<List<String>> savedZones = [];

  @override
  Future<List<Group>> getGroupsOnce() async => [group];

  @override
  Future<({Group? group, bool queued})> updateGroupOfflineFirst(
    String groupId,
    UpdateGroupRequest request,
  ) async {
    savedZones.add(request.choreZones!);
    group = Group(
      id: group.id,
      name: group.name,
      memberCount: group.memberCount,
      choreZones: request.choreZones!,
      createdAt: group.createdAt,
      updatedAt: group.updatedAt,
    );
    return (group: group, queued: true);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class FakeGroupService implements GroupService {
  FakeGroupService([this.more = const [], this.solo = false]);

  /// Housemates besides Aylin and Theo.
  final List<GroupMemberProfile> more;

  /// Aylin lives alone.
  final bool solo;

  @override
  Future<List<GroupMemberProfile>> listMembers(String groupId) async => [
        const GroupMemberProfile(
            userId: aylinId, displayName: 'Aylin Demir', role: 'member'),
        if (!solo)
          const GroupMemberProfile(
              userId: theoId, displayName: 'Theo Laurent', role: 'member'),
        ...more,
      ];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class OfflineChoreService implements ChoreService {
  OfflineChoreService({this.load, this.away});

  /// Who did how many chores; null answers like an unreachable server.
  final List<ChoreLoadEntry>? load;

  /// The household's time away; null answers like a server without away
  /// mode.
  final List<MemberAway>? away;

  @override
  Future<List<MemberAway>?> listAway(String groupId) async => away;

  @override
  Future<List<ChoreLoadEntry>> getChoreLoad(String groupId,
      {int days = 30}) async {
    final l = load;
    if (l == null) throw StateError('offline: getChoreLoad');
    return l;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

class ChoresHarness {
  late AppLocalizations l10n;
  late FakeChoreRepo repo;
  late FakeGroupRepo groups;

  Future<void> pump(
    WidgetTester tester, {
    required List<CurrentChore> chores,
    Group? group,
    Size size = const Size(500, 1400),
    Locale? locale,
    Map<String, Object> prefs = const {},
    List<ChoreLoadEntry>? load,
    List<MemberAway>? away,
    List<GroupMemberProfile> moreMembers = const [],
    String? userId,
    bool solo = false,
    List<Override> overrides = const [],
    ThemeMode? mode,
    Widget Function(Widget child)? wrap,
  }) async {
    SharedPreferences.setMockInitialValues({
      'current_group_id': choresGroupId,
      'chores_filter_me': false,
      ...prefs,
    });
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    repo = FakeChoreRepo(chores);
    groups = FakeGroupRepo(group ?? choresGroup);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          // Who reads the tab; none unless a test asks (no first-visit line).
          currentUserIdProvider.overrideWith((ref) async => userId),
          cachedGroupsProvider
              .overrideWith((ref) async => [group ?? choresGroup]),
          choreRepositoryProvider.overrideWith((ref) async => repo),
          groupRepositoryProvider.overrideWith((ref) async => groups),
          choreServiceProviderAsync.overrideWith(
              (ref) async => OfflineChoreService(load: load, away: away)),
          groupServiceProviderAsync
              .overrideWith((ref) async => FakeGroupService(moreMembers, solo)),
          ...overrides,
        ],
        child: MaterialApp(
          locale: locale,
          debugShowCheckedModeBanner: false,
          theme: mode == null ? null : MitlistTheme.light,
          darkTheme: mode == null ? null : MitlistTheme.dark,
          themeMode: mode ?? ThemeMode.system,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) {
              l10n = AppLocalizations.of(context)!;
              const screen = ChoresScreen();
              return wrap?.call(screen) ?? screen;
            },
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }
}
