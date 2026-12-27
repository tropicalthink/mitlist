import 'dart:async';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/list_provider.dart' show appDatabaseProvider;
import 'package:mitlist/storage/app_database.dart' show AppDatabase;
import 'package:mitlist/widgets/load_error_state.dart';

import 'support/chores_harness.dart';

/// The first read fails, and the watch from it ends only when [gate] lets it.
class _SlowToLetGo extends FakeChoreRepo {
  _SlowToLetGo() : super(const []);
  final gate = Completer<void>();
  int watches = 0;

  @override
  Stream<List<CurrentChore>> watchCurrentChores(String groupId) async* {
    watches++;
    yield chores;
    await gate.future;
    yield chores;
  }

  @override
  Future<List<CurrentChore>> getCurrentChoresOnce(String groupId) async =>
      throw StateError('unreadable');
}

/// The server is asked for the first time, and takes until [answer].
class _FirstRead extends FakeChoreRepo {
  _FirstRead(this.there) : super(const []);

  final List<CurrentChore> there;
  final answer = Completer<void>();

  @override
  Future<void> refreshCurrentChores(String groupId) async {
    await answer.future;
    // The database tells of what was stored a moment after it is.
    chores = there;
    Timer(const Duration(milliseconds: 20), () => become(there));
  }
}

void main() {
  for (final there in [
    <CurrentChore>[],
    [
      rhythmChore('bins', 'Bins', did: [(theoId, 7)])
    ],
  ]) {
    testWidgets(
        'chores never read are not a home without any '
        '(${there.isEmpty ? 'there are none' : 'there are some'})',
        (tester) async {
      final h = ChoresHarness();
      final repo = _FirstRead(there);
      final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(),
          closeStreamsSynchronously: true));
      addTearDown(db.close);
      await h.pump(tester, chores: const [], overrides: [
        appDatabaseProvider.overrideWithValue(db),
        choreRepositoryProvider.overrideWith((ref) async => repo),
      ]);
      expect(h.note(tester), isEmpty);
      expect(find.text(h.l10n.choreStarterOpen), findsNothing);

      repo.answer.complete();
      await h.settle(tester);
      expect(h.note(tester).first,
          there.isEmpty ? h.l10n.choreNoteEmpty : 'You’ve got Bins today.');
      expect(find.text(h.l10n.choreStarterOpen),
          there.isEmpty ? findsOneWidget : findsNothing);
    });
  }

  testWidgets('a tab closed while it loads again watches nothing',
      (tester) async {
    final repo = _SlowToLetGo();
    final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    addTearDown(db.close);
    await ChoresHarness().pump(tester, chores: const [], overrides: [
      appDatabaseProvider.overrideWithValue(db),
      choreRepositoryProvider.overrideWith((ref) async => repo),
    ]);
    final before = repo.watches;

    tester.widget<LoadErrorState>(find.byType(LoadErrorState)).onRetry();
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    repo.gate.complete();
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(repo.watches, before);
  });
}
