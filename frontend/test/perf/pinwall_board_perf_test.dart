// Runtime perf harness (plans/050, 055 last pass): what dragging one note
// on the free board costs the other notes.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/finance_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/models/pinwall_media_models.dart';
import 'package:mitlist/models/pinwall_models.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/providers/pinwall_provider.dart';
import 'package:mitlist/providers/presence_provider.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/screens/pinwall/pinwall_board_screen.dart';

import 'perf_probe.dart';

void main() {
  const groupId = '11111111-1111-1111-1111-111111111111';
  const userId = '22222222-2222-2222-2222-222222222222';
  final now = DateTime.utc(2026, 1, 2, 12);
  final user = User(
    id: userId,
    email: 'test@example.com',
    firstName: 'Test',
    lastName: 'User',
    isActive: true,
    isVerified: true,
    isGuest: false,
    createdAt: now,
    updatedAt: now,
  );
  final posts = [
    for (var i = 0; i < 20; i++)
      PinwallPost(
        id: 'post-$i',
        groupId: groupId,
        userId: userId,
        content: 'Note $i',
        createdAt: now.add(Duration(minutes: i)),
      ),
  ];

  /// The board's own provider wiring, shared by every case below.
  List<Override> boardOverrides(
    Completer<PinwallRepository> pending, {
    List<PinwallPost>? notes,
  }) =>
      [
        pinwallRepositoryProvider.overrideWith((ref) => pending.future),
        pinwallPostsByGroupProvider(groupId).overrideWith(
          (ref) => Stream.value(notes ?? posts),
        ),
        for (final post in notes ?? posts)
          pinwallMediaByPostProvider(
            (groupId: groupId, postId: post.id),
          ).overrideWith(
            (ref) async => const <PinwallMediaItem>[],
          ),
        boardMembersProvider(groupId).overrideWith(
          (ref) async => const [
            GroupMemberProfile(
              userId: userId,
              displayName: 'Test User',
              role: 'admin',
            ),
          ],
        ),
        presentMembersProvider((groupId: groupId, meId: userId))
            .overrideWithValue(
          const [
            GroupMemberProfile(
              userId: userId,
              displayName: 'Test User',
              role: 'admin',
            ),
          ],
        ),
        cachedCurrentChoresByGroupProvider(groupId).overrideWith(
          (ref) => Stream.value([
            CurrentChore(
              chore: Chore(
                id: '55555555-5555-5555-5555-555555555555',
                groupId: groupId,
                name: 'Vacuum',
                description: null,
                rotationType: 'none',
                frequency: 'daily',
                isActive: true,
                createdAt: now,
                updatedAt: now,
              ),
              pendingAssignment: ChoreAssignment(
                id: '66666666-6666-6666-6666-666666666666',
                choreId: '55555555-5555-5555-5555-555555555555',
                userId: userId,
                dueDate: now,
                status: 'pending',
                assignedAt: now,
                completedAt: null,
              ),
              dueStatus: 'due',
              assignedToMe: true,
            ),
          ]),
        ),
        cachedFinanceSummaryByGroupProvider(groupId).overrideWith(
          (ref) => Stream.value(
            const FinanceSummary(
              balances: [
                BalanceEntry(
                  userId: userId,
                  displayName: 'Test User',
                  paid: 2500,
                  owed: 0,
                  total: 2500,
                ),
              ],
              reimbursements: [],
            ),
          ),
        ),
        cachedListsByGroupProvider(groupId).overrideWith(
          (ref) => Stream.value([
            ItemList(
              id: '77777777-7777-7777-7777-777777777777',
              groupId: groupId,
              name: 'Groceries',
              type: 'shopping',
              createdAt: now,
              updatedAt: now,
            ),
          ]),
        ),
        todayMealPlansProvider(groupId).overrideWith(
          (ref) async => const [],
        ),
      ];

  testWidgets('pinwall board: rebuilds while dragging one note',
      (tester) async {
    const surface = Size(1200, 900);
    await tester.binding.setSurfaceSize(surface);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.view.physicalSize = surface;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: boardOverrides(Completer<PinwallRepository>()),
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: PinwallBoardScreen(groupId: groupId, me: user, posts: posts),
      ),
    ));
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final note = find.text('Note 19');
    expect(note, findsOneWidget);

    final builds = BuildCounter()..start();
    // The note's own pan handlers, as a finger on the note drives them.
    final pan = tester.widget<GestureDetector>(find
        .ancestor(
            of: note,
            matching: find.byWidgetPredicate(
                (w) => w is GestureDetector && w.onPanUpdate != null))
        .first);
    pan.onPanStart!(DragStartDetails());
    await tester.pump(const Duration(milliseconds: 16));
    for (var i = 0; i < 10; i++) {
      pan.onPanUpdate!(DragUpdateDetails(
          globalPosition: Offset.zero, delta: const Offset(6, 4)));
      await tester.pump(const Duration(milliseconds: 16));
    }
    // While it moves, no card's face is built again.
    final whileDragging = builds.of('PinwallNoteCard');
    pan.onPanEnd!(DragEndDetails());
    await tester.pump(const Duration(milliseconds: 16));
    builds.stop();
    // ignore: avoid_print
    print(
        'PERF pinwall drag 10 moves: board=${builds.of('PinwallBoardScreen')} '
        'items=${builds.of('_BoardDraggableItem')} '
        'cards=${builds.of('PinwallNoteCard')} '
        'builds=${builds.total}\n  top: ${builds.top()}');
    // Only the moved note changes place; no card's face is built again
    // while it moves. Let go, its pin takes the person's ink (plan 072):
    // that one card, once.
    expect(whileDragging, 0);
    expect(builds.of('PinwallNoteCard'), 1);
    await tester.pump(const Duration(seconds: 5));
  });
}
