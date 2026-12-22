import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/pinwall_models.dart';
import 'package:mitlist/providers/onboarding_provider.dart';
import 'package:mitlist/providers/pinwall_provider.dart';
import 'package:mitlist/providers/presence_provider.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/moments/pieces/ink_arrival.dart';
import 'package:mitlist/moments/pieces/settle_move.dart';
import 'package:mitlist/widgets/app_button.dart';
import 'package:mitlist/widgets/hub/pinwall_section.dart';
import 'package:mitlist/widgets/pinwall/pinwall_composer.dart';

void main() {
  const groupId = '11111111-1111-1111-1111-111111111111';
  const miraId = '22222222-2222-2222-2222-222222222222';
  const jonasId = '33333333-3333-3333-3333-333333333333';
  const aylinId = '44444444-4444-4444-4444-444444444444';
  const theoId = '55555555-5555-5555-5555-555555555555';
  final now = DateTime.utc(2026, 1, 8, 12);

  final mira = User(
    id: miraId,
    email: 'mira@example.com',
    firstName: 'Mira',
    lastName: 'Schmidt',
    isActive: true,
    isVerified: true,
    isGuest: false,
    createdAt: now,
    updatedAt: now,
  );

  PinwallPost note(String id, String userId, String content, int daysAgo) =>
      PinwallPost(
        id: id,
        groupId: groupId,
        userId: userId,
        content: content,
        createdAt: now.subtract(Duration(days: daysAgo)),
        media: const [],
      );

  // Server order is not relied on: the oldest comes first here.
  final notes = [
    note('p1', miraId, 'Wifi password is on the fridge', 6),
    note('p2', jonasId, 'Oat milk is for the cake', 4),
    note('p3', aylinId, 'Plumber comes at ten', 1),
    note('p4', theoId, 'Bins out on Thursday', 0),
  ];

  const roster = [
    GroupMemberProfile(
        userId: miraId, displayName: 'Mira Schmidt', role: 'admin'),
    GroupMemberProfile(
        userId: jonasId, displayName: 'Jonas Weber', role: 'member'),
    GroupMemberProfile(
        userId: aylinId, displayName: 'Aylin Kaya', role: 'member'),
    GroupMemberProfile(
        userId: theoId, displayName: 'Theo Laurent', role: 'member'),
  ];

  Future<void> pumpSection(WidgetTester tester,
      {List<PinwallPost>? posts, bool inUse = true}) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pinwallRepositoryProvider
              .overrideWith((ref) => Completer<PinwallRepository>().future),
          pinwallPostsByGroupProvider(groupId)
              .overrideWith((ref) => Stream.value(posts ?? notes)),
          boardMembersProvider(groupId).overrideWith((ref) async => roster),
          householdInUseProvider(groupId).overrideWithValue(inUse),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: PinwallSection(groupId: groupId, me: mira),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('Home shows the two newest notes and an "All notes" action',
      (tester) async {
    await pumpSection(tester);

    expect(find.text('Bins out on Thursday'), findsOneWidget);
    expect(find.text('Plumber comes at ten'), findsOneWidget);
    expect(find.text('Oat milk is for the cake'), findsNothing);
    expect(find.text('Wifi password is on the fridge'), findsNothing);
    expect(
      find.byWidgetPredicate((w) => w is AppButton && w.text == 'All notes'),
      findsOneWidget,
    );
    // Notes are pinned from Quick add or the board, not an inline composer.
    expect(find.byType(PinwallComposer), findsNothing);
  });

  testWidgets('"All notes" sits at the end of the header, across from it',
      (tester) async {
    await pumpSection(tester);

    final header = tester.getTopLeft(find.text('Pinwall'));
    final action = tester.getTopRight(find.text('All notes'));
    final width = tester.getSize(find.byType(Scaffold)).width;
    expect(header.dx, lessThan(width / 4));
    // Within the button's own padding of the right edge, not mid-row.
    expect(action.dx, greaterThan(width - 64));
  });

  testWidgets('a household in use with no notes yet shows no pinwall on Home',
      (tester) async {
    await pumpSection(tester, posts: const []);

    // No heading, no "All notes" to an empty board, no box saying where
    // notes go: the first note is pinned from Quick add.
    expect(find.text('Pinwall'), findsNothing);
    expect(
      find.byWidgetPredicate((w) => w is AppButton && w.text == 'All notes'),
      findsNothing,
    );
  });

  testWidgets(
      'a household with nothing in it yet shows no board until the first note',
      (tester) async {
    await pumpSection(tester, posts: const [], inUse: false);
    expect(find.text('Pinwall'), findsNothing);
  });

  testWidgets('a note pinned in a household not yet in use still shows',
      (tester) async {
    await pumpSection(tester, inUse: false);
    expect(find.text('Bins out on Thursday'), findsOneWidget);
  });

  testWidgets("Home names each housemate's note by first name", (tester) async {
    await pumpSection(tester);

    expect(find.textContaining('Theo'), findsOneWidget);
    expect(find.textContaining('Aylin'), findsOneWidget);
    expect(find.textContaining('Member'), findsNothing);
  });

  // Plan 072: Home is where a note pinned from Quick add lands, the first
  // one too (the wall only shows once there is a note).
  Future<void Function(List<PinwallPost>)> pumpLive(WidgetTester tester,
      {bool boardOpen = false}) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final live = StreamController<List<PinwallPost>>();
    addTearDown(live.close);
    live.add(const []);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pinwallRepositoryProvider
              .overrideWith((ref) => Completer<PinwallRepository>().future),
          pinwallPostsByGroupProvider(groupId)
              .overrideWith((ref) => live.stream),
          boardMembersProvider(groupId).overrideWith((ref) async => roster),
          householdInUseProvider(groupId).overrideWithValue(true),
          if (boardOpen)
            pinwallBoardsOpenProvider
                .overrideWithValue(PinwallBoardsOpen()..count = 1),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: PinwallSection(groupId: groupId, me: mira),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    return live.add;
  }

  testWidgets('the first note pinned on this phone lands on Home: Pinned.',
      (tester) async {
    final add = await pumpLive(tester);
    expect(find.text('Pinwall'), findsNothing);

    add([note('local-1', miraId, 'Bins out on Thursday', 0)]);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(find.text('Bins out on Thursday'), findsOneWidget);
    expect(
        find.ancestor(
            of: find.text('Bins out on Thursday'),
            matching: find.byType(SettleMove)),
        findsOneWidget);
    expect(find.text('Pinned.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('a newer note does not pin the one before it again',
      (tester) async {
    final buzzes = <Object?>[];
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') buzzes.add(call.arguments);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    final add = await pumpLive(tester);
    final mine = note('local-1', miraId, 'Bins out on Thursday', 1);
    add([mine]);
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // The words fade out where they were.
    bool saysPinned(String content) => tester
        .widgetList<FadeTransition>(find.descendant(
            of: find.ancestor(
                of: find.text(content), matching: find.byType(InkArrival)),
            matching: find.ancestor(
                of: find.text('Pinned.'),
                matching: find.byType(FadeTransition))))
        .any((f) => f.opacity.value > 0);
    expect(saysPinned('Bins out on Thursday'), isFalse,
        reason: 'said and gone');
    expect(buzzes, hasLength(1));

    add([note('local-2', miraId, 'Oat milk is for the cake', 0), mine]);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      expect(saysPinned('Bins out on Thursday'), isFalse);
    }
    expect(saysPinned('Oat milk is for the cake'), isTrue);
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(buzzes, hasLength(2), reason: 'one for each note');
  });

  testWidgets("a housemate's note on Home just shows", (tester) async {
    final add = await pumpLive(tester);
    add([note('p9', jonasId, 'Oat milk is for the cake', 0)]);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(find.text('Oat milk is for the cake'), findsOneWidget);
    expect(find.byType(SettleMove), findsNothing);
    expect(find.text('Pinned.'), findsNothing);
  });

  testWidgets('with a board open over Home, the note lands there instead',
      (tester) async {
    final add = await pumpLive(tester, boardOpen: true);
    add([note('local-2', miraId, 'Bins out on Thursday', 0)]);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(find.text('Bins out on Thursday'), findsOneWidget);
    expect(find.byType(SettleMove), findsNothing);
    expect(find.text('Pinned.'), findsNothing);
  });
}
