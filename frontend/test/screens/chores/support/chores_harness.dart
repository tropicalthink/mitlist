import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/moments/pieces/marked_words.dart';
import 'package:mitlist/moments/pieces/word_flow.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart'
    show cleaningPlanOfferedProvider;
import 'package:mitlist/repositories/chore_repository.dart';
import 'package:mitlist/repositories/group_repository.dart';
import 'package:mitlist/screens/chores/chores_screen.dart';
import 'package:mitlist/services/chore_service.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/utils/calendar_days.dart';
import 'package:mitlist/utils/chore_day.dart' show dateOnly;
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
/// does not say. [times] are the same with who it was done for and the
/// thanks, [parts] its subtasks with who ticked each how long ago (null: to
/// do); both come from a server with the note.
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
  List<TimeDone>? times,
  List<(String, String?, Duration)>? parts,
  String? notes,
  List<String> supplies = const [],
  List<String> people = const [],
  ChoreAssignment? turn,
}) {
  final now = DateTime.now();
  DateTime day(int days) =>
      DateTime(now.year, now.month, now.day + days, days < 0 ? 18 : 12);
  return CurrentChore(
    chore: Chore(
      id: id,
      groupId: choresGroupId,
      name: name,
      description: notes,
      supplies: supplies,
      assignmentConfig: people,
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
        : turn ??
            ChoreAssignment(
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
    marks: times?.sorted((a, b) => a.on.compareTo(b.on)) ??
        (did == null
            ? null
            : [
                for (final (by, ago) in did)
                  TimeDone(by: by, on: dateOnly(day(-ago))),
              ]),
    offer: offer,
    sharesSubtasks: parts != null || times != null,
    subtasks: parts == null && times == null
        ? null
        : [
            for (final (i, (title, by, ago)) in (parts ?? const []).indexed)
              ChoreSubtask(
                id: '$id-$i',
                choreId: id,
                title: title,
                position: i,
                completed: by != null,
                tickedBy: by,
                tickedAt: by == null ? null : now.subtract(ago),
              ),
          ],
  );
}

class FakeChoreRepo implements ChoreRepository {
  FakeChoreRepo(this.chores);
  List<CurrentChore> chores;
  final List<String> calls = [];

  /// The turn each undo named; null is the one finished on this device.
  final List<String?> undoneTurns = [];
  final List<CreateChoreRequest> created = [];

  /// The subtasks each was made with.
  final List<List<String>> createdParts = [];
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
  Future<bool> hasReadChores(String groupId) async => chores.isNotEmpty;

  @override
  Future<void> refreshCurrentChores(String groupId) async {
    calls.add('refresh');
    _changes.add(null);
  }

  @override
  Future<ChoreCreateResult> createOfflineFirst(
    CreateChoreRequest req, {
    List<String> subtasks = const [],
    String? startsWith,
    DateTime? startsOn,
    Duration syncWindow = Duration.zero,
  }) async {
    created.add(req);
    createdParts.add(subtasks);
    final chore = Chore(
      id: 'local-${created.length}',
      groupId: req.groupId,
      name: req.name,
      description: req.description,
      rotationType: 'sequential',
      frequency: req.frequency,
      periodInterval: req.periodInterval,
      periodConfig: req.periodConfig,
      assignmentType: req.assignmentType,
      assignmentConfig: req.assignmentConfig,
      supplies: req.supplies,
      category: req.category,
      effort: req.effort,
      isActive: true,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    become([
      ...chores,
      CurrentChore(
        chore: chore,
        dueStatus: 'due_today',
        assignedToMe: startsWith == 'me',
        nextAssigneeUserId: startsWith,
        starting: true,
        startsOn: startsOn,
        marks: const [],
        sharesSubtasks: true,
        subtasks: [
          for (final (i, title) in subtasks.indexed)
            ChoreSubtask(
                id: 'part-$i', choreId: chore.id, title: title, position: i),
        ],
      ),
    ]);
    return ChoreCreateResult(chore: chore, synced: false);
  }

  /// What a chore was changed to, newest last.
  final List<UpdateChoreRequest> updated = [];

  /// The subtasks each edit left it with, and the ones it took away.
  final List<({List<({String? id, String title})> lines, List<String> removed})>
      rewritten = [];

  @override
  Future<void> updateOfflineFirst(
      Chore existing, UpdateChoreRequest req) async {
    calls.add('update ${existing.id}');
    updated.add(req);
  }

  @override
  Future<List<String>> setSubtasksOfflineFirst(
    Chore chore, {
    required List<({String? id, String title})> lines,
    List<String> removed = const [],
  }) async {
    rewritten.add((lines: lines, removed: removed));
    final made = [
      for (final (i, line) in lines.indexed)
        if (line.id == null) 'made-$i',
    ];
    _parts(
      chore.id,
      (_) => [
        for (final (i, line) in lines.indexed)
          ChoreSubtask(
            id: line.id ?? 'made-$i',
            choreId: chore.id,
            title: line.title,
            position: i,
          ),
      ],
    );
    return made;
  }

  void _parts(String choreId,
          List<ChoreSubtask> Function(List<ChoreSubtask> parts) change) =>
      _put(choreId, (c) => c.withSubtasks(change(c.subtasks ?? const [])));

  @override
  Future<void> tickSubtaskOfflineFirst(
      Chore chore, String subtaskId, bool ticked,
      {String? me}) async {
    calls.add('${ticked ? 'tick' : 'untick'} $subtaskId');
    _parts(
      chore.id,
      (parts) => [
        for (final p in parts)
          p.id == subtaskId
              ? ChoreSubtask(
                  id: p.id,
                  choreId: p.choreId,
                  title: p.title,
                  position: p.position,
                  completed: ticked,
                  tickedBy: ticked ? me : null,
                  tickedAt: ticked ? DateTime.now() : null,
                )
              : p,
      ],
    );
  }

  @override
  Future<String> addSubtaskOfflineFirst(Chore chore, String title) async {
    calls.add('add $title');
    _parts(
      chore.id,
      (parts) => [
        ...parts,
        ChoreSubtask(
            id: 'new-${parts.length}',
            choreId: chore.id,
            title: title,
            position: parts.length),
      ],
    );
    return 'new';
  }

  @override
  Future<void> deleteSubtaskOfflineFirst(Chore chore, String id) async {
    calls.add('remove $id');
    _parts(chore.id, (parts) => [...parts.where((p) => p.id != id)]);
  }

  @override
  Future<void> thankOfflineFirst(Chore chore, String turnId,
      {required bool thanks, required String me}) async {
    calls.add('${thanks ? 'thank' : 'unthank'} $turnId');
    _put(
      chore.id,
      (c) => _marked(c, [
        for (final m in c.marks ?? const <TimeDone>[])
          m.turnId != turnId
              ? m
              : TimeDone(
                  by: m.by,
                  on: m.on,
                  turnId: m.turnId,
                  turnOf: m.turnOf,
                  thanks: [
                    ...m.thanks.where((id) => id != me),
                    if (thanks) me,
                  ],
                ),
      ]),
    );
  }

  static CurrentChore _marked(CurrentChore c, List<TimeDone> marks) =>
      CurrentChore(
        chore: c.chore,
        pendingAssignment: c.pendingAssignment,
        lastAssignment: c.lastAssignment,
        dueStatus: c.dueStatus,
        assignedToMe: c.assignedToMe,
        nextAssigneeUserId: c.nextAssigneeUserId,
        marks: marks,
        offer: c.offer,
        subtasks: c.subtasks,
        sharesSubtasks: c.sharesSubtasks,
      );

  @override
  Future<void> readSubtasks(Chore chore) async {}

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
      {String? groupId, String? turnId, String? me}) async {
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
      subtasks: c.subtasks,
      sharesSubtasks: c.sharesSubtasks,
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
    String? item,
    ChoreRepository? choreRepo,
    bool plans = false,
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
          choreRepositoryProvider
              .overrideWith((ref) async => choreRepo ?? repo),
          cleaningPlanOfferedProvider.overrideWith((ref) async => plans),
          groupRepositoryProvider.overrideWith((ref) async => groups),
          choreServiceProviderAsync
              .overrideWith((ref) async => OfflineChoreService(away: away)),
          groupServiceProviderAsync.overrideWith(
              (ref) async => FakeGroupService(moreMembers, solo, members)),
          ...overrides,
        ],
        child: _app(
          item: item,
          locale: locale,
          theme: mode == null ? null : MitlistTheme.light,
          darkTheme: mode == null ? null : MitlistTheme.dark,
          themeMode: mode ?? ThemeMode.system,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: (item) => Builder(
            builder: (context) {
              l10n = AppLocalizations.of(context)!;
              final screen = ChoresScreen(item: item);
              return wrap?.call(screen) ?? screen;
            },
          ),
        ),
      ),
    );
    await settle(tester);
  }

  /// The router over the tab, once it was opened by a link ([pump]'s item).
  late GoRouter router;

  Widget _app({
    required String? item,
    required Locale? locale,
    required ThemeData? theme,
    required ThemeData? darkTheme,
    required ThemeMode themeMode,
    required List<LocalizationsDelegate<dynamic>> localizationsDelegates,
    required List<Locale> supportedLocales,
    required Widget Function(String? item) home,
  }) {
    if (item == null) {
      return MaterialApp(
        locale: locale,
        debugShowCheckedModeBanner: false,
        theme: theme,
        darkTheme: darkTheme,
        themeMode: themeMode,
        localizationsDelegates: localizationsDelegates,
        supportedLocales: supportedLocales,
        home: home(null),
      );
    }
    router = GoRouter(
      initialLocation: '/chores?item=$item',
      routes: [
        GoRoute(
          path: '/chores',
          name: 'chores',
          pageBuilder: (context, state) => NoTransitionPage(
            key: const ValueKey('chores'),
            child: home(state.uri.queryParameters['item']),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    return MaterialApp.router(
      locale: locale,
      debugShowCheckedModeBanner: false,
      theme: theme,
      darkTheme: darkTheme,
      themeMode: themeMode,
      localizationsDelegates: localizationsDelegates,
      supportedLocales: supportedLocales,
      routerConfig: router,
    );
  }

  /// The note as it is read out, paragraph by paragraph.
  List<String> note(WidgetTester tester) => [
        for (final bit in tester.widgetList<FlowBit>(find.byType(FlowBit)))
          if (bit.place == FlowPlace.behind)
            (bit.child as Semantics).properties.label!,
      ];

  /// A chore in the note.
  Finder mark(String id) => find.byKey(ValueKey('note-mark-$id'));

  /// Whether the pen has crossed a chore off where it stands in the note.
  bool crossed(WidgetTester tester, String id) => tester
      .widget<MarkedWords>(
          find.descendant(of: mark(id), matching: find.byType(MarkedWords)))
      .crossed;

  /// Long enough for the note to be written anew and to have come to rest.
  Future<void> rest(WidgetTester tester) async {
    for (var i = 0; i < 25; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }
}
