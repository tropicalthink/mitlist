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
import 'package:mitlist/screens/pinwall/pinwall_board_controls.dart';
import 'package:mitlist/screens/pinwall/pinwall_board_screen.dart';
import 'package:mitlist/widgets/pinwall/pinwall_note_card.dart';

import '../../support/frame_clock.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
    PinwallPost(
      id: '33333333-3333-3333-3333-333333333333',
      groupId: groupId,
      userId: userId,
      content: 'Remember milk',
      createdAt: now,
    ),
    PinwallPost(
      id: '44444444-4444-4444-4444-444444444444',
      groupId: groupId,
      userId: userId,
      content: 'Call plumber',
      createdAt: now.add(const Duration(hours: 1)),
      remindAt: now.add(const Duration(days: 1)),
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

  Future<void> pumpBoard(
    WidgetTester tester, {
    Size surface = const Size(1200, 900),
    TextScaler textScaler = TextScaler.noScaling,
  }) async {
    await tester.binding.setSurfaceSize(surface);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    // The board picks its layout from the screen MediaQuery reports.
    tester.view.physicalSize = surface;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: boardOverrides(Completer<PinwallRepository>()),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          // Inside MaterialApp: it installs its own MediaQuery from the view,
          // so an ancestor override would be discarded.
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: textScaler),
            child: child!,
          ),
          home: PinwallBoardScreen(groupId: groupId, me: user, posts: posts),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// The zoom the board opened at, read off the cork canvas: the 3200-wide
  /// board paints at `3200 * scale` on screen.
  double openingScale(WidgetTester tester) {
    final canvas = find.byWidgetPredicate(
      (w) => w is SizedBox && w.width == 3200 && w.height == 2400,
    );
    expect(canvas, findsOneWidget);
    return tester.getRect(canvas).width / 3200;
  }

  testWidgets('renders notes, presence, and household stats', (tester) async {
    await pumpBoard(tester);

    expect(find.text('Remember milk'), findsOneWidget);
    expect(find.text('TU'), findsOneWidget);
    expect(find.text('Chores'), findsOneWidget);
    expect(find.text('Balance'), findsOneWidget);
    expect(find.text('Lists'), findsOneWidget);
    // The caller's own position, in the household currency (USD default).
    expect(find.text('\$25.00'), findsOneWidget);
    expect(find.text('Owed to you'), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
  });

  /// The on-screen rect of the note card that shows [text].
  Rect noteRect(WidgetTester tester, String text) => tester.getRect(
        find
            .ancestor(
              of: find.text(text),
              matching: find.byType(PinwallNoteCard),
            )
            .first,
      );

  testWidgets('on a phone the notes are a readable column, newest first',
      (tester) async {
    const phone = Size(390, 844);
    await pumpBoard(tester, surface: phone);

    // No zoomed-out free board on a phone.
    expect(
      find.byWidgetPredicate(
        (w) => w is SizedBox && w.width == 3200 && w.height == 2400,
      ),
      findsNothing,
    );
    final newest = noteRect(tester, 'Call plumber');
    final older = noteRect(tester, 'Remember milk');
    for (final r in [newest, older]) {
      // Whole note on screen, at close to the screen's width.
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.right, lessThanOrEqualTo(phone.width));
      expect(r.width, greaterThan(phone.width * 0.75));
    }
    // One under the other, the newest on top.
    expect(older.top, greaterThanOrEqualTo(newest.bottom));
    expect(tester.takeException(), isNull);

    await tester.pump(const Duration(seconds: 3));
  });

  // On a phone the board fills the screen and was opened from Pinwall, so a
  // "Pinwall" chip only repeats where you are.
  testWidgets('a phone board does not label itself', (tester) async {
    await pumpBoard(tester, surface: const Size(390, 844));
    expect(find.text('Pinwall'), findsNothing);
    await tester.pump(const Duration(seconds: 3));
  });

  // Without the chip, the add button stays with the close button at the
  // right instead of drifting into the middle of the top row.
  testWidgets('a phone board keeps add and close together at the right',
      (tester) async {
    await pumpBoard(tester, surface: const Size(390, 844));
    final add = tester.getRect(find.byType(BoardAddNoteButton));
    final close = tester.getRect(find.byType(BoardCloseButton));
    expect(close.left - add.right, closeTo(8, 0.5));
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('a tablet board keeps its label', (tester) async {
    await pumpBoard(tester, surface: const Size(834, 1112));
    expect(find.text('Pinwall'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('a tablet keeps the free board at a readable zoom',
      (tester) async {
    await pumpBoard(tester, surface: const Size(834, 1112));

    expect(openingScale(tester), greaterThanOrEqualTo(0.79));
    expect(openingScale(tester), lessThanOrEqualTo(1.0));
    expect(tester.takeException(), isNull);

    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('lays out without overflow at a 1.3x text scale', (tester) async {
    await pumpBoard(
      tester,
      surface: const Size(400, 800),
      textScaler: const TextScaler.linear(1.3),
    );

    expect(find.text('Remember milk'), findsOneWidget);
    // Any RenderFlex overflow inside a note or the board chrome would surface
    // here.
    expect(tester.takeException(), isNull);

    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('a 20-note board is open with every note pinned within 300 ms',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final notes = [
      for (var i = 0; i < 20; i++)
        PinwallPost(
          id: '33333333-3333-3333-3333-3333333333${i.toString().padLeft(2, '0')}',
          groupId: groupId,
          userId: userId,
          content: 'Note $i',
          createdAt: now,
        ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: boardOverrides(Completer<PinwallRepository>(), notes: notes),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => PinwallBoardScreen.show(
                  context,
                  groupId: groupId,
                  me: user,
                  posts: notes,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));

    bool pinned(int i) {
      final note = find.text('Note $i');
      if (note.evaluate().isEmpty) return false;
      final fades =
          find.ancestor(of: note, matching: find.byType(FadeTransition));
      return fades
          .evaluate()
          .every((e) => (e.widget as FadeTransition).opacity.value == 1.0);
    }

    bool open() {
      final board = find.byType(PinwallBoardScreen);
      if (board.evaluate().isEmpty) return false;
      final route = ModalRoute.of(tester.element(board))!;
      return route.animation!.status == AnimationStatus.completed &&
          List.generate(notes.length, pinned).every((p) => p);
    }

    final ms = await pumpUntil(tester, open);
    // ignore: avoid_print
    print('A2 board open, 20 notes pinned: $ms ms');
    // The 300 ms pin-in starts on the board's first frame, one or two
    // frames after the tap.
    expect(ms, lessThanOrEqualTo(350));

    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('opened for a reminder, a phone board scrolls to that note',
      (tester) async {
    const surface = Size(390, 844);
    await tester.binding.setSurfaceSize(surface);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.view.physicalSize = surface;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final many = [
      for (var i = 0; i < 10; i++)
        PinwallPost(
          id: '00000000-0000-0000-0000-00000000000$i',
          groupId: groupId,
          userId: userId,
          content: 'Note number $i',
          createdAt: now.add(Duration(hours: i)),
        ),
    ];
    // The oldest note sits at the bottom of the newest-first column.
    final reminded = many.first;

    await tester.pumpWidget(
      ProviderScope(
        overrides: boardOverrides(Completer<PinwallRepository>(), notes: many),
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: PinwallBoardScreen(
            groupId: groupId,
            me: user,
            posts: many,
            focusPostId: reminded.id,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final rect = tester.getRect(find.text('Note number 0'));
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(surface.height));

    // The note it opened on wears a wash for a moment; no other does.
    await tester.pump(const Duration(milliseconds: 300));
    double washOf(String text) {
      final box = tester.widget<DecoratedBox>(find.ancestor(
        of: find.text(text),
        matching: find.byKey(const ValueKey('pinwall-focus-wash')),
      ));
      return ((box.decoration as BoxDecoration).color ?? Colors.transparent).a;
    }

    expect(washOf('Note number 0'), greaterThan(0));
    expect(washOf('Note number 5'), 0);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 600));
    expect(washOf('Note number 0'), 0);
  });
}
