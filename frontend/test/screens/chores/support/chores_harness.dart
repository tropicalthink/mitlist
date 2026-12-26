import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'package:mitlist/utils/calendar_days.dart';
import 'package:mitlist/utils/chore_turn.dart';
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

/// A chore whose turn is [who]'s (null: whoever gets to it), due in [due]
/// days, done by [did] so many days ago each; [did] null is a server that
/// does not say.
CurrentChore rhythmChore(
  String id,
  String name, {
  String? who = 'me',
  int? due = 0,
  List<(String, int)>? did = const [],
  String frequency = 'weekly',
  int interval = 1,
  List<String> weekdays = const [],
  String? category,
  String next = theoId,
  bool active = true,
  ChoreOffer? offer,
}) {
  final now = DateTime.now();
  DateTime day(int days) =>
      DateTime(now.year, now.month, now.day + days, days < 0 ? 18 : 12);
  return CurrentChore(
    chore: Chore(
      id: id,
      groupId: choresGroupId,
      name: name,
      rotationType: 'sequential',
      assignmentType: who == null ? 'no-assignment' : 'round-robin',
      frequency: frequency,
      periodInterval: interval,
      periodConfig: weekdays,
      category: category,
      isActive: active,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    ),
    pendingAssignment: due == null
        ? null
        : ChoreAssignment(
            id: 'a-$id',
            choreId: id,
            userId: who ?? '',
            status: 'pending',
            dueDate: day(due),
            assignedAt: day(due - 7),
            completedAt: null,
          ),
    dueStatus: 'due_soon',
    assignedToMe: who == 'me',
    nextAssigneeUserId: who == null ? null : next,
    marks: did == null
        ? null
        : [for (final (by, ago) in did) TimeDone(by: by, on: day(-ago))],
    offer: offer,
  );
}

class FakeChoreRepo implements ChoreRepository {
  FakeChoreRepo(this.chores);
  List<CurrentChore> chores;
  final List<String> calls = [];

  /// The turn each undo named; null is the one finished on this device.
  final List<String?> undoneTurns = [];
  final List<CreateChoreRequest> created = [];
  final _changes = StreamController<void>.broadcast(sync: true);

  /// The chores as they were before each one was done, for the undo.
  final Map<String, CurrentChore> _before = {};

  /// Answers again once a refresh lands, as the cache does when the
  /// server's copy is written (an empty household stops loading then), and
  /// with every change.
  @override
  Stream<List<CurrentChore>> watchCurrentChores(String groupId) async* {
    yield chores;
    yield* _changes.stream.map((_) => chores);
  }

  /// What the household's chores are from now on, however that came about.
  void become(List<CurrentChore> next) {
    chores = next;
    _changes.add(null);
  }

  void _put(String choreId, CurrentChore Function(CurrentChore c) change) =>
      become([
        for (final c in chores) c.chore.id == choreId ? change(c) : c,
      ]);

  @override
  Future<List<CurrentChore>> getCurrentChoresOnce(String groupId) async =>
      chores;

  @override
  Future<void> refreshCurrentChores(String groupId) async {
    calls.add('refresh');
    _changes.add(null);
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
  Future<void> completeOfflineFirst(String choreId,
      {String? groupId, String? doneBy}) async {
    calls.add('complete $choreId${doneBy == null ? '' : ' by $doneBy'}');
    _put(choreId, (c) {
      _before[choreId] = c;
      return doneNow(c, by: doneBy ?? '', now: DateTime.now());
    });
  }

  @override
  Future<void> undoOfflineFirst(String choreId,
      {String? groupId, String? turnId}) async {
    calls.add('undo $choreId');
    undoneTurns.add(turnId);
    final before = _before.remove(choreId);
    if (before != null) _put(choreId, (_) => before);
  }

  @override
  Future<void> rescheduleOfflineFirst(String choreId, DateTime dueDate,
      {String? groupId}) async {
    calls.add('move $choreId ${daysBetween(DateTime.now(), dueDate)}');
    _put(choreId, (c) => _turned(c, due: dueDate));
  }

  @override
  Future<void> handTurnOfflineFirst(String choreId, String toUserId,
      {String? groupId, String? me}) async {
    calls.add('hand $choreId $toUserId');
    _put(choreId, (c) => _turned(c, to: toUserId, me: me));
  }

  @override
  Future<void> setActiveOfflineFirst(Chore chore,
          {required bool active}) async =>
      calls.add('${active ? 'take up' : 'put away'} ${chore.id}');

  @override
  Future<void> answerOfferOfflineFirst(Chore chore, ChoreOffer offer,
          {required bool yes, required String me}) async =>
      calls.add('${yes ? 'yes' : 'no'} ${offer.kind} ${chore.id}');

  @override
  Future<void> deleteOfflineFirst(String choreId,
          {String? groupId, String? name}) async =>
      calls.add('delete $choreId');

  static CurrentChore _turned(CurrentChore c,
      {DateTime? due, String? to, String? me}) {
    final turn = c.pendingAssignment!;
    return CurrentChore(
      chore: c.chore,
      pendingAssignment: ChoreAssignment(
        id: turn.id,
        choreId: turn.choreId,
        userId: to ?? turn.userId,
        status: 'pending',
        dueDate: due ?? turn.dueDate,
        assignedAt: turn.assignedAt,
        completedAt: null,
      ),
      lastAssignment: c.lastAssignment,
      dueStatus: c.dueStatus,
      assignedToMe: to == null ? c.assignedToMe : to == me,
      nextAssigneeUserId: c.nextAssigneeUserId,
      marks: c.marks,
      offer: c.offer,
    );
  }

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
  FakeGroupService([this.more = const [], this.solo = false, this.members]);

  /// The whole household, in place of the usual one.
  final List<GroupMemberProfile>? members;

  /// Housemates besides Aylin and Theo.
  final List<GroupMemberProfile> more;

  /// Aylin lives alone.
  final bool solo;

  @override
  Future<List<GroupMemberProfile>> listMembers(String groupId) async =>
      members ??
      [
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
  OfflineChoreService({this.away});

  /// The household's time away; null answers like a server without away
  /// mode.
  final List<MemberAway>? away;

  @override
  Future<List<MemberAway>?> listAway(String groupId) async => away;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('offline: ${invocation.memberName}');
}

class ChoresHarness {
  late AppLocalizations l10n;

  /// What the phone was asked to do since [pump].
  final List<String> haptics = [];
  late FakeChoreRepo repo;
  late FakeGroupRepo groups;

  Future<void> pump(
    WidgetTester tester, {
    required List<CurrentChore> chores,
    Group? group,
    Size size = const Size(500, 1400),
    Locale? locale,
    Map<String, Object> prefs = const {},
    List<MemberAway>? away,
    List<GroupMemberProfile> moreMembers = const [],
    List<GroupMemberProfile>? members,
    double textScale = 1,
    bool still = false,
    String? userId,
    bool solo = false,
    List<Override> overrides = const [],
    ThemeMode? mode,
    Widget Function(Widget child)? wrap,
  }) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    haptics.clear();
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        haptics.add('${call.arguments}');
      }
      return null;
    });
    // The native patterns: none here, so the plain haptics stand in.
    const native = MethodChannel('me.mitlist/haptics');
    messenger.setMockMethodCallHandler(native, (call) async => false);
    addTearDown(() {
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      messenger.setMockMethodCallHandler(native, null);
    });
    SharedPreferences.setMockInitialValues({
      'current_group_id': choresGroupId,
      ...prefs,
    });
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    if (still) {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    }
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
          choreServiceProviderAsync
              .overrideWith((ref) async => OfflineChoreService(away: away)),
          groupServiceProviderAsync.overrideWith(
              (ref) async => FakeGroupService(moreMembers, solo, members)),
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
