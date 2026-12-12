import 'dart:convert';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/models/pinwall_media_models.dart';
import 'package:mitlist/models/pinwall_models.dart';
import 'package:mitlist/providers/pinwall_provider.dart';
import 'package:mitlist/providers/presence_provider.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/sheets/pinwall_note_editor_sheet.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/widgets/pinwall/pinwall_note_card.dart';
import 'package:mitlist/widgets/pinwall_link_chip.dart';

import '../../support/fakes.dart';

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

const _groupId = '11111111-1111-1111-1111-111111111111';
const _userId = '22222222-2222-2222-2222-222222222222';
final _now = DateTime.utc(2026, 1, 2, 12);

final _me = User(
  id: _userId,
  email: 'test@example.com',
  firstName: 'Test',
  lastName: 'User',
  isActive: true,
  isVerified: true,
  isGuest: false,
  createdAt: _now,
  updatedAt: _now,
);

PinwallPost _post({
  String id = '33333333-3333-3333-3333-333333333333',
  String userId = _userId,
  String content = 'Remember the milk',
  DateTime? remindAt,
  DateTime? reminderSentAt,
  String? linkedEntityType,
  String? linkedEntityId,
}) =>
    PinwallPost(
      id: id,
      groupId: _groupId,
      userId: userId,
      content: content,
      createdAt: _now,
      remindAt: remindAt,
      reminderSentAt: reminderSentAt,
      linkedEntityType: linkedEntityType,
      linkedEntityId: linkedEntityId,
    );

/// Pumps [PinwallNoteCard] for [post] inside a localized, provider-scoped
/// [MaterialApp]. Media resolves to an empty list unless [media] is given.
Future<void> _pumpCard(
  WidgetTester tester, {
  required PinwallNoteCardVariant variant,
  required PinwallPost post,
  List<PinwallMediaItem> media = const [],
  void Function(BuildContext)? onOpenLinkedEntity,
  double? width,
  List<GroupMemberProfile> roster = const [],
  VoidCallback? onEdit,
  Locale locale = const Locale('en'),
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        pinwallMediaByPostProvider((groupId: _groupId, postId: post.id))
            .overrideWith((ref) async => media),
        boardMembersProvider(_groupId).overrideWith((ref) async => roster),
      ],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: PinwallNoteCard(
            variant: variant,
            index: 0,
            groupId: _groupId,
            me: _me,
            post: post,
            width: width,
            onOpenLinkedEntity: onOpenLinkedEntity ?? (_) {},
            onEdit: onEdit,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  group('PinwallNoteCard (hub variant)', () {
    testWidgets('lays out at the width the hub gives it', (tester) async {
      await _pumpCard(
        tester,
        variant: PinwallNoteCardVariant.hub,
        post: _post(),
        width: 142,
      );

      // The hub derives this width so its columns fill the row exactly; if the
      // card ignored it and kept its fixed 160dp, the wrap would go one-up.
      final card = find
          .descendant(
            of: find.byType(PinwallNoteCard),
            matching: find.byType(Container),
          )
          .first;
      expect(tester.getSize(card).width, 142);
    });

    testWidgets('falls back to its fixed width when none is given',
        (tester) async {
      await _pumpCard(
        tester,
        variant: PinwallNoteCardVariant.hub,
        post: _post(),
      );

      final card = find
          .descendant(
            of: find.byType(PinwallNoteCard),
            matching: find.byType(Container),
          )
          .first;
      expect(tester.getSize(card).width, 160);
    });

    testWidgets('renders content and "You" for the post author',
        (tester) async {
      await _pumpCard(
        tester,
        variant: PinwallNoteCardVariant.hub,
        post: _post(content: 'Buy oat milk'),
      );

      expect(find.text('Buy oat milk'), findsOneWidget);
      expect(find.textContaining('You'), findsOneWidget);
    });

    testWidgets('shows a reminder row when remindAt is set', (tester) async {
      await _pumpCard(
        tester,
        variant: PinwallNoteCardVariant.hub,
        post: _post(remindAt: _now.add(const Duration(days: 1))),
      );

      expect(find.byIcon(Icons.alarm_on_outlined), findsOneWidget);
    });

    testWidgets('a Home note has no menu of its own', (tester) async {
      await _pumpCard(
        tester,
        variant: PinwallNoteCardVariant.hub,
        post: _post(),
        onEdit: () {},
      );

      // Its actions (edit, add photo, delete) are in the editor a tap
      // opens, as on the board.
      expect(find.byIcon(Icons.more_horiz), findsNothing);
      expect(find.byTooltip('Post options'), findsNothing);
    });

    testWidgets('a linked note carries the same link chip as on the board',
        (tester) async {
      var opened = false;
      await _pumpCard(
        tester,
        variant: PinwallNoteCardVariant.hub,
        post: _post(linkedEntityType: 'list', linkedEntityId: 'list-1'),
        onOpenLinkedEntity: (_) => opened = true,
      );

      expect(find.byType(PinwallLinkChip), findsOneWidget);
      expect(find.text('Linked list'), findsOneWidget);
      await tester.tap(find.byType(PinwallLinkChip));
      await tester.pump();
      expect(opened, isTrue);
    });

    testWidgets('tapping the note opens its editor, as on the board',
        (tester) async {
      var edited = 0;
      await _pumpCard(
        tester,
        variant: PinwallNoteCardVariant.hub,
        post: _post(content: 'Buy oat milk'),
        onEdit: () => edited++,
      );

      await tester.tap(find.text('Buy oat milk'));
      await tester.pump();
      expect(edited, 1);
    });

    testWidgets('the reminder time reads the way the language writes it',
        (tester) async {
      // 15:00 local on Jan 3.
      final remindAt = DateTime(2026, 1, 3, 15);
      await _pumpCard(
        tester,
        variant: PinwallNoteCardVariant.hub,
        post: _post(remindAt: remindAt),
        locale: const Locale('de'),
      );
      expect(find.textContaining('15:00'), findsOneWidget);
      expect(find.textContaining('PM'), findsNothing);
    });
  });

  group('PinwallNoteCard delete confirmation', () {
    // The hub is the root route of a go_router shell branch, so it renders
    // inside a nested Navigator while the confirm dialog is pushed on the root
    // one. Popping the nearest Navigator therefore tore the hub off its branch
    // (blank screen) and left the dialog unanswered, so nothing was deleted.
    testWidgets('confirming deletes the post from inside a shell branch',
        (tester) async {
      final db = AppDatabase(
        drift.DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      addTearDown(db.close);
      final repo = PinwallRepository(db: db, remote: FakePinwallService());
      final post = _post();
      await db.upsertPinwallPosts(
        groupId: _groupId,
        postsJson: jsonEncode([post.toJson()]),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pinwallMediaByPostProvider((groupId: _groupId, postId: post.id))
                .overrideWith((ref) async => const <PinwallMediaItem>[]),
            pinwallRepositoryProvider.overrideWith((ref) async => repo),
            boardMembersProvider(_groupId)
                .overrideWith((ref) async => const <GroupMemberProfile>[]),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Navigator(
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) => Scaffold(
                  body: Builder(
                    builder: (context) => PinwallNoteCard(
                      variant: PinwallNoteCardVariant.hub,
                      index: 0,
                      groupId: _groupId,
                      me: _me,
                      post: post,
                      onOpenLinkedEntity: (_) {},
                      onEdit: () => showPinwallNoteEditorSheet(
                        context,
                        groupId: _groupId,
                        post: post,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      // The note opens its editor, where it is deleted.
      await tester.tap(find.text('Remember the milk'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Delete note').last);
      await tester.tap(find.text('Delete note').last);
      await tester.pumpAndSettle();

      // Confirm.
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      // The dialog closed and the hub page is still on its branch.
      expect(find.text('Everyone in the household stops seeing it.'),
          findsNothing);
      expect(find.byType(PinwallNoteCard), findsOneWidget);
      // ...and the note is gone from the cache, with the delete queued.
      expect(await repo.getPostsOnce(_groupId), isEmpty);
      expect(await db.outboxCount(), 1);
    });

    testWidgets('cancelling keeps the post', (tester) async {
      final db = AppDatabase(
        drift.DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      addTearDown(db.close);
      final repo = PinwallRepository(db: db, remote: FakePinwallService());
      final post = _post();
      await db.upsertPinwallPosts(
        groupId: _groupId,
        postsJson: jsonEncode([post.toJson()]),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            pinwallMediaByPostProvider((groupId: _groupId, postId: post.id))
                .overrideWith((ref) async => const <PinwallMediaItem>[]),
            pinwallRepositoryProvider.overrideWith((ref) async => repo),
            boardMembersProvider(_groupId)
                .overrideWith((ref) async => const <GroupMemberProfile>[]),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Navigator(
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) => Scaffold(
                  body: Builder(
                    builder: (context) => PinwallNoteCard(
                      variant: PinwallNoteCardVariant.hub,
                      index: 0,
                      groupId: _groupId,
                      me: _me,
                      post: post,
                      onOpenLinkedEntity: (_) {},
                      onEdit: () => showPinwallNoteEditorSheet(
                        context,
                        groupId: _groupId,
                        post: post,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      // The note opens its editor, where it is deleted.
      await tester.tap(find.text('Remember the milk'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Delete note').last);
      await tester.tap(find.text('Delete note').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('Everyone in the household stops seeing it.'),
          findsNothing);
      expect(find.byType(PinwallNoteCard), findsOneWidget);
      expect(await repo.getPostsOnce(_groupId), hasLength(1));
      expect(await db.outboxCount(), 0);
    });
  });

  group('PinwallNoteCard author', () {
    const jonasId = '55555555-5555-5555-5555-555555555555';
    const samBId = '66666666-6666-6666-6666-666666666666';
    const samOId = '77777777-7777-7777-7777-777777777777';

    testWidgets("names a housemate's note by their first name", (tester) async {
      await _pumpCard(
        tester,
        variant: PinwallNoteCardVariant.hub,
        post: _post(userId: jonasId),
        roster: const [
          GroupMemberProfile(
              userId: _userId, displayName: 'Test User', role: 'admin'),
          GroupMemberProfile(
              userId: jonasId, displayName: 'Jonas Weber', role: 'member'),
        ],
      );

      expect(find.textContaining('Jonas'), findsOneWidget);
      expect(find.textContaining('Weber'), findsNothing);
      expect(find.textContaining('Member'), findsNothing);
    });

    testWidgets('housemates who share a first name get a last initial',
        (tester) async {
      await _pumpCard(
        tester,
        variant: PinwallNoteCardVariant.board,
        post: _post(userId: samOId),
        roster: const [
          GroupMemberProfile(
              userId: samBId, displayName: 'Sam Becker', role: 'member'),
          GroupMemberProfile(
              userId: samOId, displayName: 'Sam Ortiz', role: 'member'),
        ],
      );

      expect(find.textContaining('Sam O.'), findsOneWidget);
    });

    testWidgets('never shows a raw id when the roster has no name',
        (tester) async {
      await _pumpCard(
        tester,
        variant: PinwallNoteCardVariant.hub,
        post: _post(userId: jonasId),
        // What GroupMemberProfile.fromJson makes of a row without a name.
        roster: const [
          GroupMemberProfile(
              userId: jonasId, displayName: jonasId, role: 'member'),
        ],
      );

      expect(find.textContaining(jonasId), findsNothing);
      expect(find.textContaining('Member'), findsOneWidget);
    });
  });

  group('PinwallNoteCard (board variant)', () {
    testWidgets('renders content and calls back for linked entities',
        (tester) async {
      var tapped = false;
      await _pumpCard(
        tester,
        variant: PinwallNoteCardVariant.board,
        post: _post(
          content: 'Call the plumber',
          linkedEntityType: 'chore',
          linkedEntityId: 'chore-1',
        ),
        onOpenLinkedEntity: (_) => tapped = true,
      );

      expect(find.text('Call the plumber'), findsOneWidget);
      // Board variant has no post-options menu — it's a read-only card; the
      // board's own draggable wrapper handles interaction/positioning.
      expect(find.byIcon(Icons.more_horiz), findsNothing);

      await tester.tap(find.byType(PinwallLinkChip));
      await tester.pump();
      expect(tapped, isTrue);
    });

    testWidgets('does not show a reminder row when remindAt is unset',
        (tester) async {
      await _pumpCard(
        tester,
        variant: PinwallNoteCardVariant.board,
        post: _post(),
      );

      expect(find.byIcon(Icons.alarm_on_outlined), findsNothing);
    });

    testWidgets('a reminder that already went out reads as sent, as on Home',
        (tester) async {
      await _pumpCard(
        tester,
        variant: PinwallNoteCardVariant.board,
        post: _post(
          remindAt: _now.subtract(const Duration(hours: 2)),
          reminderSentAt: _now.subtract(const Duration(hours: 2)),
        ),
      );

      expect(find.textContaining('Reminded'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
      expect(find.byIcon(Icons.alarm_on_outlined), findsNothing);
    });

    testWidgets('a reminder still to come says so', (tester) async {
      await _pumpCard(
        tester,
        variant: PinwallNoteCardVariant.board,
        post: _post(remindAt: _now.add(const Duration(days: 1))),
      );

      expect(find.textContaining('Reminder'), findsOneWidget);
      expect(find.byIcon(Icons.alarm_on_outlined), findsOneWidget);
    });
  });
}
