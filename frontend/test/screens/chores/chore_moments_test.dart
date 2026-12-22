import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/moments/pieces/closing_line.dart';
import 'package:mitlist/moments/pieces/ink_arrival.dart';
import 'package:mitlist/moments/pieces/ink_check.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/external_calendar_provider.dart'
    show currentUserIdProvider;
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/screens/chores/chores_screen.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/chores_harness.dart';

/// Plan 072, Chores: a turn done is stamped in the person's ink and the next
/// turn slides into its slot; a housemate's done turn arrives in their ink
/// with their name and no buzz; the week's last turn done says so once.
/// Light, dark and reduced motion.

/// A turn due today, so it belongs to this week whatever day it is.
CurrentChore todayChore(String id, String name, {String assignee = aylinId}) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day, 12);
  return CurrentChore(
    chore: Chore(
      id: id,
      groupId: choresGroupId,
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
      userId: assignee,
      status: 'pending',
      dueDate: today,
      assignedAt: today.subtract(const Duration(days: 7)),
      completedAt: null,
    ),
    dueStatus: 'due_today',
    assignedToMe: false,
    nextAssigneeUserId: theoId,
  );
}

/// [entry] with its open turn done by [by] just now.
CurrentChore doneBy(CurrentChore entry, String by) {
  final turn = entry.pendingAssignment!;
  return CurrentChore(
    chore: entry.chore,
    pendingAssignment: ChoreAssignment(
      id: turn.id,
      choreId: turn.choreId,
      userId: turn.userId,
      status: 'completed',
      dueDate: turn.dueDate,
      assignedAt: turn.assignedAt,
      completedAt: DateTime.now(),
      completedBy: by,
    ),
    dueStatus: entry.dueStatus,
    assignedToMe: entry.assignedToMe,
    nextAssigneeUserId: entry.nextAssigneeUserId,
  );
}

/// A household whose cache answers like the real one: a done turn is
/// written at once and every reader of the queue hears it.
class LiveChoreRepo extends FakeChoreRepo {
  LiveChoreRepo(super.chores);

  final _rows = StreamController<List<CurrentChore>>.broadcast();

  void push(List<CurrentChore> next) {
    chores
      ..clear()
      ..addAll(next);
    _rows.add(List.of(next));
  }

  @override
  Stream<List<CurrentChore>> watchCurrentChores(String groupId) async* {
    yield List.of(chores);
    yield* _rows.stream;
  }

  @override
  Future<void> refreshCurrentChores(String groupId) async =>
      calls.add('refresh');

  @override
  Future<void> completeOfflineFirst(String choreId, {String? groupId}) async {
    calls.add('complete $choreId');
    push([
      for (final c in chores) c.chore.id == choreId ? doneBy(c, '') : c,
    ]);
  }
}

class Tab {
  late LiveChoreRepo repo;
  late AppLocalizations l10n;
  final haptics = <String>[];

  Future<void> pump(
    WidgetTester tester, {
    required List<CurrentChore> chores,
    ThemeMode mode = ThemeMode.light,
    bool reduceMotion = false,
    String? userId,
    Size size = const Size(390, 844),
  }) async {
    SharedPreferences.setMockInitialValues({
      'current_group_id': choresGroupId,
      'chores_filter_me': false,
    });
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        haptics.add('${call.arguments}');
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    // The native patterns: none here, so the plain haptics stand in.
    const native = MethodChannel('me.mitlist/haptics');
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(native, (call) async => false);
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(native, null));
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    repo = LiveChoreRepo(List.of(chores));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          currentUserIdProvider.overrideWith((ref) async => userId),
          cachedGroupsProvider.overrideWith((ref) async => [choresGroup]),
          choreRepositoryProvider.overrideWith((ref) async => repo),
          groupRepositoryProvider
              .overrideWith((ref) async => FakeGroupRepo(choresGroup)),
          choreServiceProviderAsync
              .overrideWith((ref) async => OfflineChoreService()),
          groupServiceProviderAsync
              .overrideWith((ref) async => FakeGroupService()),
        ],
        child: MaterialApp(
          theme: MitlistTheme.light,
          darkTheme: MitlistTheme.dark,
          themeMode: mode,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(builder: (context) {
            l10n = AppLocalizations.of(context)!;
            return MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(disableAnimations: reduceMotion),
              child: const ChoresScreen(),
            );
          }),
        ),
      ),
    );
    await frames(tester, 8);
  }

  Future<void> frames(WidgetTester tester, int n,
      {Duration each = const Duration(milliseconds: 100)}) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(each);
    }
  }

  /// Long enough for the stamp, the next turn's hold and the settle.
  Future<void> letGo(WidgetTester tester) async {
    await frames(tester, 30);
    await tester.pump(const Duration(seconds: 2));
    await frames(tester, 10);
  }
}

void main() {
  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    final tag = mode == ThemeMode.dark ? 'dark' : 'light';

    testWidgets('done stamps the turn and the next one slides in ($tag)',
        (tester) async {
      final tab = Tab();
      await tab.pump(tester, chores: [todayChore('c1', 'Bins')], mode: mode);

      await tester.tap(find.byType(InkCheck));
      await tester.pump();
      expect(tab.repo.calls, contains('complete c1'));
      // The row stays where it was while its moment plays; only it redraws.
      expect(find.text('Bins'), findsOneWidget);
      await tab.frames(tester, 8);

      // "Next: Theo, <the weekday a week from today's turn>".
      final next = find.byKey(const ValueKey('chore-next-line'));
      expect(next, findsOneWidget);
      final words = tester.widget<Text>(next).data!;
      expect(words, startsWith('Next: Theo, '));
      expect(words, isNot(contains('!')));
      // Not cut to the width of the line it replaced.
      final painted = tester.renderObject<RenderParagraph>(next);
      expect(painted.didExceedMaxLines, isFalse);
      // The pen's lift was the person's one haptic for it (the toast that
      // carries Undo plays its own).
      expect(tab.haptics, isNotEmpty);
      expect(find.text(tab.l10n.choreDoneSnackbar('Bins')), findsOneWidget);

      await tab.letGo(tester);
      // Settled out into the ledger; nothing runs at rest.
      expect(next, findsNothing);
      expect(find.textContaining(tab.l10n.choreDoneRecently), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'with reduced motion the turn moves at once and the toast says '
      'who is next', (tester) async {
    final tab = Tab();
    await tab.pump(tester,
        chores: [todayChore('c1', 'Bins')], reduceMotion: true);

    await tester.tap(find.byType(InkCheck));
    await tab.frames(tester, 3);

    expect(find.byKey(const ValueKey('chore-next-line')), findsNothing);
    expect(find.textContaining('Next: Theo'), findsOneWidget,
        reason: 'the words stay; only the motion goes');
    expect(find.textContaining(tab.l10n.choreDoneRecently), findsOneWidget);
    await tab.frames(tester, 40);
    expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);
  });

  testWidgets("a housemate's done turn arrives in their ink, without a buzz",
      (tester) async {
    final tab = Tab();
    final bins = todayChore('c1', 'Bins');
    await tab.pump(tester, chores: [bins, todayChore('c2', 'Dishes')]);
    tab.haptics.clear();

    tab.repo.push([doneBy(bins, aylinId), todayChore('c2', 'Dishes')]);
    await tab.frames(tester, 6);

    expect(find.byType(InkArrival), findsOneWidget);
    expect(find.text('Aylin'), findsOneWidget,
        reason: 'their first name, for a moment');
    expect(find.text('Bins'), findsOneWidget, reason: 'held while it lands');
    expect(tab.haptics, isEmpty, reason: 'not the reader\'s hand');

    await tab.letGo(tester);
    expect(find.byType(InkArrival), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets("the week's last turn put off, skipped or deleted is not done",
      (tester) async {
    final bins = todayChore('c1', 'Bins');
    final turn = bins.pendingAssignment!;
    CurrentChore moved({required String id, ChoreAssignment? last}) =>
        CurrentChore(
          chore: bins.chore,
          pendingAssignment: ChoreAssignment(
            id: id,
            choreId: 'c1',
            userId: turn.userId,
            status: 'pending',
            dueDate: turn.dueDate!.add(const Duration(days: 8)),
            assignedAt: turn.assignedAt,
            completedAt: null,
          ),
          lastAssignment: last,
          dueStatus: 'upcoming',
          assignedToMe: false,
          nextAssigneeUserId: theoId,
        );
    final after = <String, List<CurrentChore>>{
      'rescheduled': [moved(id: turn.id)],
      'skipped': [
        moved(
          id: 'a-next',
          last: ChoreAssignment(
            id: turn.id,
            choreId: 'c1',
            userId: turn.userId,
            status: 'skipped',
            dueDate: turn.dueDate,
            assignedAt: turn.assignedAt,
            completedAt: DateTime.now(),
          ),
        ),
      ],
      'deleted': [],
    };
    for (final MapEntry(key: how, value: rows) in after.entries) {
      final tab = Tab();
      await tab.pump(tester, chores: [bins]);
      tab.haptics.clear();
      tab.repo.push(rows);
      await tab.frames(tester, 10);
      expect(find.text(tab.l10n.momentChoresWeekDone), findsNothing,
          reason: how);
      expect(tab.haptics, isEmpty, reason: how);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets("a housemate doing the week's last turn never buzzes (D-84)",
      (tester) async {
    final tab = Tab();
    final bins = todayChore('c1', 'Bins');
    await tab.pump(tester, chores: [bins], userId: theoId);
    tab.haptics.clear();
    tab.repo.push([doneBy(bins, aylinId)]);
    await tab.letGo(tester);
    expect(find.text(tab.l10n.momentChoresWeekDone), findsOneWidget);
    expect(tab.haptics, isEmpty);
  });

  testWidgets('the week\'s last turn done says so once', (tester) async {
    final tab = Tab();
    await tab.pump(tester, chores: [todayChore('c1', 'Bins')]);
    expect(find.byType(ClosingLine), findsNothing,
        reason: 'never on the first read');

    await tester.tap(find.byType(InkCheck));
    await tester.pump();
    await tab.frames(tester, 6);
    expect(find.byType(ClosingLine), findsNothing,
        reason: 'one thing at a time: the row plays first');

    await tab.letGo(tester);
    expect(find.text(tab.l10n.momentChoresWeekDone), findsOneWidget);
    expect(find.text('Everything done this week.'), findsOneWidget);
    await tab.frames(tester, 20);
    expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);
    expect(tester.takeException(), isNull);
  });
}
