import 'dart:async';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/pinwall_media_models.dart';
import 'package:mitlist/models/pinwall_models.dart';
import 'package:mitlist/moments/pieces/ink_arrival.dart';
import 'package:mitlist/moments/pieces/settle_move.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/meal_plan_provider.dart';
import 'package:mitlist/providers/pinwall_provider.dart';
import 'package:mitlist/providers/presence_provider.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/screens/pinwall/pinwall_board_canvas.dart';
import 'package:mitlist/screens/pinwall/pinwall_board_controls.dart';
import 'package:mitlist/screens/pinwall/pinwall_board_screen.dart';
import 'package:mitlist/services/pinwall_service.dart';
import 'package:mitlist/services/sse_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/utils/haptics.dart';
import 'package:mitlist/widgets/pinwall/pinwall_composer.dart';
import 'package:mitlist/widgets/pinwall/pinwall_note_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The pinwall's moments (plan 072): a note pinned here drops on and says
/// "Pinned.", a housemate's note or move arrives in their ink with their
/// name and no buzz (D-84), a note let go of settles in the person's ink and
/// is saved once, on the drop. Light, dark and reduced motion.

const groupId = '11111111-1111-1111-1111-111111111111';
const meId = '22222222-2222-2222-2222-222222222222';
const samId = '33333333-3333-3333-3333-333333333333';
final now = DateTime.utc(2026, 1, 2, 12);

final me = User(
  id: meId,
  email: 'mira@example.com',
  firstName: 'Mira',
  lastName: 'Schmidt',
  isActive: true,
  isVerified: true,
  isGuest: false,
  createdAt: now,
  updatedAt: now,
);

PinwallPost note(String id, String userId, String content,
        {double? x, double? y}) =>
    PinwallPost(
      id: id,
      groupId: groupId,
      userId: userId,
      content: content,
      createdAt: now,
      posX: x,
      posY: y,
      media: const [],
    );

class _NoSse extends SseService {
  final _c = StreamController<SseEvent>.broadcast();
  @override
  Future<void> connect(String groupId) async {}
  @override
  Stream<SseEvent> get events => _c.stream;
  @override
  void dispose() => _c.close();
}

class _NoRemote implements PinwallService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('unexpected call: ${invocation.memberName}');
}

/// The repository as the board sees it: moves announced by hand, ids that
/// sync by hand, and every saved place counted.
class FakePinwallRepository extends PinwallRepository {
  FakePinwallRepository(AppDatabase db) : super(db: db, remote: _NoRemote());

  final moves = StreamController<PinwallNoteMove>.broadcast();
  final synced = <String, String>{};
  final saved = <({String postId, double x, double y})>[];

  @override
  Stream<PinwallNoteMove> get noteMoves => moves.stream;

  Future<void> close() => moves.close();

  @override
  String resolveId(String id) => synced[id] ?? id;

  @override
  void attachSse(SseService sseService, String groupId) {}

  @override
  Future<void> updatePostPositionOfflineFirst(
      String groupId, String postId, double x, double y) async {
    saved.add((postId: postId, x: x, y: y));
  }

  @override
  void noteLocalWrite() {}
}

enum Mode { light, dark, reduced }

/// Haptics the platform was asked for, by type.
final haptics = <String>[];

void recordHaptics() {
  haptics.clear();
  Haptics.resetNative();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'HapticFeedback.vibrate') {
      haptics.add(call.arguments as String);
    }
    return null;
  });
}

int lights() => haptics.where((h) => h.contains('lightImpact')).length;

class Board {
  Board(this.db) : repo = FakePinwallRepository(db);
  final AppDatabase db;
  final FakePinwallRepository repo;
  final posts = StreamController<List<PinwallPost>>();

  List<Override> overrides(List<PinwallPost> all) => [
        pinwallRepositoryProvider.overrideWith((ref) async => repo),
        sseServiceProvider.overrideWithValue(_NoSse()),
        pinwallPostsByGroupProvider(groupId)
            .overrideWith((ref) => posts.stream),
        for (final p in all)
          pinwallMediaByPostProvider((groupId: groupId, postId: p.id))
              .overrideWith((ref) async => const <PinwallMediaItem>[]),
        boardMembersProvider(groupId).overrideWith((ref) async => const [
              GroupMemberProfile(
                  userId: meId, displayName: 'Mira Schmidt', role: 'member'),
              GroupMemberProfile(
                  userId: samId, displayName: 'Sam Okafor', role: 'member'),
            ]),
        presentMembersProvider((groupId: groupId, meId: meId))
            .overrideWithValue(const []),
        cachedCurrentChoresByGroupProvider(groupId)
            .overrideWith((ref) => Stream.value(const [])),
        cachedFinanceSummaryByGroupProvider(groupId)
            .overrideWith((ref) => Stream.value(null)),
        cachedListsByGroupProvider(groupId)
            .overrideWith((ref) => Stream.value(const [])),
        cachedExpensesByGroupProvider(groupId)
            .overrideWith((ref) => Stream.value(const [])),
        todayMealPlansProvider(groupId).overrideWith((ref) async => const []),
      ];

  /// Opens the board on [first], with every note any step may show.
  Future<void> open(
    WidgetTester tester, {
    required List<PinwallPost> first,
    required List<PinwallPost> all,
    Mode mode = Mode.light,
    Size size = const Size(390, 844),
    Locale locale = const Locale('en'),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    posts.add(first);
    await tester.pumpWidget(ProviderScope(
      overrides: overrides(all),
      child: MaterialApp(
        locale: locale,
        theme: MitlistTheme.light,
        darkTheme: MitlistTheme.dark,
        themeMode: mode == Mode.dark ? ThemeMode.dark : ThemeMode.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(disableAnimations: mode == Mode.reduced),
          child: child!,
        ),
        home: PinwallBoardScreen(groupId: groupId, me: me, posts: first),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(seconds: 3));
  }

  Future<void> live(WidgetTester tester, List<PinwallPost> next) async {
    posts.add(next);
    // The list lands, the moment starts after its first frame, its words
    // show on the next.
    await tester.pump();
    await tester.pump();
    await tester.pump();
  }
}

Future<Board> board(WidgetTester tester) async {
  final db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
      closeStreamsSynchronously: true));
  addTearDown(db.close);
  final b = Board(db);
  addTearDown(b.repo.close);
  addTearDown(b.posts.close);
  return b;
}

Finder settling(String text) =>
    find.ancestor(of: find.text(text), matching: find.byType(SettleMove));

Future<void> rest(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 3));
  await tester.pump(const Duration(milliseconds: 600));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    recordHaptics();
  });

  final fridge = note('44444444-4444-4444-4444-444444444444', meId,
      'Wifi code is on the fridge');

  for (final mode in Mode.values) {
    final moving = mode != Mode.reduced;
    group(mode.name, () {
      testWidgets('an empty board offers one way to pin the first note',
          (tester) async {
        final b = await board(tester);
        await b.open(tester, first: const [], all: const [], mode: mode);

        expect(find.byType(BoardEmptyHint), findsOneWidget);
        expect(find.byKey(const ValueKey('pinwall-empty-add')), findsOneWidget);
        // Not a second one in the top row.
        expect(find.byType(BoardAddNoteButton), findsNothing);
        expect(find.text('Add a note'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const ValueKey('pinwall-empty-add')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(PinwallComposer), findsOneWidget);
        await tester.pump(const Duration(seconds: 3));
      });

      testWidgets('a note pinned here drops on and says Pinned.',
          (tester) async {
        final b = await board(tester);
        final mine = note('local-1', meId, 'Bins out on Thursday');
        await b.open(tester, first: [fridge], all: [fridge, mine], mode: mode);
        haptics.clear();

        await b.live(tester, [mine, fridge]);
        expect(settling('Bins out on Thursday'), findsOneWidget);
        // Its words, in the person's ink, unless motion is off (the piece
        // tells a screen reader instead).
        expect(find.text('Pinned.'), moving ? findsOneWidget : findsNothing);
        // Nothing buzzes before it lands.
        if (moving) expect(lights(), 0);
        await rest(tester);
        // One light haptic, as it came to rest; no tap haptic besides.
        expect(lights(), 1);
        expect(haptics.where((h) => h.contains('selection')), isEmpty);
        expect(tester.binding.hasScheduledFrame, isFalse);
      });

      testWidgets("a housemate's note drops on with their name, no buzz",
          (tester) async {
        final b = await board(tester);
        final theirs = note('55555555-5555-5555-5555-555555555555', samId,
            'Plumber comes at ten');
        await b.open(tester,
            first: [fridge], all: [fridge, theirs], mode: mode);
        haptics.clear();

        await b.live(tester, [theirs, fridge]);
        expect(settling('Plumber comes at ten'), findsOneWidget);
        expect(find.text('Sam pinned this.'),
            moving ? findsOneWidget : findsNothing);
        final arrival = tester.widget<InkArrival>(find.ancestor(
            of: find.text('Plumber comes at ten'),
            matching: find.byType(InkArrival)));
        expect(arrival.announcement, 'Sam pinned this.');
        // Its pin in Sam's ink.
        final card = tester.widget<PinwallNoteCard>(find.ancestor(
            of: find.text('Plumber comes at ten'),
            matching: find.byType(PinwallNoteCard)));
        expect(card.pinInk, isNotNull);
        await rest(tester);
        expect(haptics, isEmpty);
      });

      testWidgets("a burst of housemates' notes lands without motion",
          (tester) async {
        final b = await board(tester);
        final many = [
          for (var i = 0; i < 6; i++)
            note('66666666-6666-6666-6666-00000000000$i', samId, 'Note $i'),
        ];
        await b.open(tester,
            first: [fridge], all: [fridge, ...many], mode: mode);
        haptics.clear();
        await b.live(tester, [...many, fridge]);
        expect(find.text('Sam pinned this.'), findsNothing);
        for (var i = 0; i < 6; i++) {
          expect(
              find.ancestor(
                  of: find.text('Note $i'), matching: find.byType(InkArrival)),
              findsNothing);
        }
        await rest(tester);
        expect(haptics, isEmpty);
      });

      testWidgets("a housemate's move glides there with their name",
          (tester) async {
        final b = await board(tester);
        final placed = note(fridge.id, meId, fridge.content, x: 200, y: 500);
        await b.open(tester,
            first: [placed],
            all: [placed],
            mode: mode,
            size: const Size(1200, 900));
        haptics.clear();
        final before = tester.getTopLeft(find.text(fridge.content));

        b.repo.moves.add((groupId: groupId, postId: fridge.id, userId: samId));
        await tester.pump();
        await b.live(
            tester, [note(fridge.id, meId, fridge.content, x: 700, y: 600)]);
        expect(find.text('Sam moved this.'),
            moving ? findsOneWidget : findsNothing);
        final glide = tester.widget<SettleMove>(settling(fridge.content));
        expect(glide.by, const Offset(-500, -100));
        // Laid out at its new place at once (nothing moves under a finger);
        // only its picture travels, from where it was.
        expect(tester.getTopLeft(find.text(fridge.content)),
            isNot(equals(before)));
        if (moving) expect(tester.binding.hasScheduledFrame, isTrue);
        await rest(tester);
        expect(tester.getTopLeft(find.text(fridge.content)),
            isNot(equals(before)));
        expect(haptics, isEmpty);
        // Moves are a housemate's: nothing was saved from this phone.
        expect(b.repo.saved, isEmpty);
      });

      testWidgets(
          "a note let go of settles in the person's ink, saved once on the drop",
          (tester) async {
        final b = await board(tester);
        await b.open(tester,
            first: [fridge],
            all: [fridge],
            mode: mode,
            size: const Size(1200, 900));
        haptics.clear();
        final pan = tester.widget<GestureDetector>(find
            .ancestor(
                of: find.text(fridge.content),
                matching: find.byWidgetPredicate(
                    (w) => w is GestureDetector && w.onPanUpdate != null))
            .first);
        pan.onPanStart!(DragStartDetails());
        await tester.pump(const Duration(milliseconds: 16));
        for (var i = 0; i < 12; i++) {
          pan.onPanUpdate!(DragUpdateDetails(
              globalPosition: Offset.zero, delta: const Offset(8, 5)));
          await tester.pump(const Duration(milliseconds: 16));
        }
        // Never saved while it moves.
        expect(b.repo.saved, isEmpty);
        expect(lights(), 0);
        pan.onPanEnd!(DragEndDetails());
        await tester.pump();
        expect(b.repo.saved, hasLength(1));
        final card = tester.widget<PinwallNoteCard>(find.ancestor(
            of: find.text(fridge.content),
            matching: find.byType(PinwallNoteCard)));
        expect(card.pinInk, isNotNull);
        await rest(tester);
        // The lift's press, then one light haptic as it came to rest.
        expect(haptics.where((h) => h.contains('selection')), hasLength(1));
        expect(lights(), 1);
        expect(b.repo.saved, hasLength(1));
      });

      testWidgets('a note held while its create syncs stays in the hand',
          (tester) async {
        final b = await board(tester);
        final temp = note('local-3', meId, 'Spare key is at Mo’s');
        final server = note('88888888-8888-8888-8888-888888888888', meId,
            'Spare key is at Mo’s');
        await b.open(tester,
            first: [fridge],
            all: [fridge, temp, server],
            mode: mode,
            size: const Size(1200, 900));
        await b.live(tester, [temp, fridge]);
        await rest(tester);
        final text = find.text('Spare key is at Mo’s');
        final start = tester.getTopLeft(text);
        final finger = await tester.startGesture(tester.getCenter(text));
        for (var i = 0; i < 6; i++) {
          await finger.moveBy(const Offset(10, 5));
          await tester.pump(const Duration(milliseconds: 16));
        }
        final held = tester.getTopLeft(text);
        expect(held.dx, greaterThan(start.dx));

        b.repo.synced['local-3'] = server.id;
        await b.live(tester, [server, fridge]);
        for (var i = 0; i < 6; i++) {
          await finger.moveBy(const Offset(10, 5));
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(tester.getTopLeft(text).dx, greaterThan(held.dx + 30));
        expect(b.repo.saved, isEmpty, reason: 'still held');
        await finger.up();
        await tester.pump();
        expect(b.repo.saved, hasLength(1));
        await rest(tester);
        expect(tester.takeException(), isNull);
      });

      testWidgets('a note pinned here keeps its place when its create syncs',
          (tester) async {
        final b = await board(tester);
        final temp = note('local-2', meId, 'Candles in the drawer');
        final server = note('77777777-7777-7777-7777-777777777777', meId,
            'Candles in the drawer');
        await b.open(tester,
            first: [fridge],
            all: [fridge, temp, server],
            mode: mode,
            size: const Size(1200, 900));
        await b.live(tester, [temp, fridge]);
        await rest(tester);
        final placed = tester.getTopLeft(find.text('Candles in the drawer'));
        haptics.clear();

        b.repo.synced['local-2'] = server.id;
        await b.live(tester, [server, fridge]);
        // The same note where it was: no second drop, no words, no buzz.
        expect(settling('Candles in the drawer'), findsNothing);
        expect(find.text('Pinned.'), findsNothing);
        expect(tester.getTopLeft(find.text('Candles in the drawer')), placed);
        await rest(tester);
        expect(haptics, isEmpty);
      });
    });
  }

  group('without a pointer', () {
    const wide = Size(1200, 900);
    final placed = note(
        '55555555-5555-5555-5555-555555555555', meId, 'Boiler man on Friday',
        x: 400, y: 700);

    Future<void> reach(WidgetTester tester, String text) async {
      for (var i = 0; i < 40; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final focused = FocusManager.instance.primaryFocus?.context;
        if (focused != null &&
            find
                .descendant(
                    of: find.byElementPredicate((e) => e == focused),
                    matching: find.text(text))
                .evaluate()
                .isNotEmpty) {
          return;
        }
      }
      fail('Tab never reached "$text"');
    }

    testWidgets('Tab reaches a note, the arrow keys move it, saved once',
        (tester) async {
      final b = await board(tester);
      await b.open(tester,
          first: [placed, fridge], all: [placed, fridge], size: wide);
      await reach(tester, 'Boiler man on Friday');
      await rest(tester);
      final before = tester.getTopLeft(find.text('Boiler man on Friday'));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await rest(tester);
      final after = tester.getTopLeft(find.text('Boiler man on Friday'));
      expect(after.dx, greaterThan(before.dx));
      expect(after.dy, greaterThan(before.dy));
      expect(b.repo.saved, hasLength(1));
      expect((b.repo.saved.single.x, b.repo.saved.single.y), (448, 724));
    });

    testWidgets('a screen reader hears the notes as a column, newest first',
        (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(accessibleNavigation: true);
      addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final b = await board(tester);
      await b.open(tester,
          first: [placed, fridge], all: [placed, fridge], size: wide);
      expect(find.byType(InteractiveViewer), findsNothing);
      expect(find.text('Boiler man on Friday'), findsOneWidget);
      expect(find.text('Wifi code is on the fridge'), findsOneWidget);
    });
  });
}
