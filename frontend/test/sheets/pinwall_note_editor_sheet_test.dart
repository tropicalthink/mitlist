import 'dart:convert';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/pinwall_models.dart';
import 'package:mitlist/providers/pinwall_provider.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/sheets/pinwall_note_editor_sheet.dart';
import 'package:mitlist/storage/app_database.dart';

import '../support/fakes.dart';

const _groupId = '11111111-1111-1111-1111-111111111111';

final _post = PinwallPost(
  id: '33333333-3333-3333-3333-333333333333',
  groupId: _groupId,
  userId: '22222222-2222-2222-2222-222222222222',
  content: 'Plumber on Friday',
  createdAt: DateTime.utc(2026, 1, 2, 12),
);

void main() {
  late AppDatabase db;
  late PinwallRepository repo;

  setUp(() async {
    db = AppDatabase(
      drift.DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    repo = PinwallRepository(db: db, remote: FakePinwallService());
    await db.upsertPinwallPosts(
      groupId: _groupId,
      postsJson: jsonEncode([_post.toJson()]),
    );
  });

  tearDown(() => db.close());

  // The board shows every note but gives a note no menu of its own: tapping
  // one opens this editor, so this is where a note older than Home's newest
  // two can be removed.
  Future<void> openEditor(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pinwallRepositoryProvider.overrideWith((ref) async => repo),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showPinwallNoteEditorSheet(
                  context,
                  groupId: _groupId,
                  post: _post,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('a note can be deleted from its editor, after a confirm', (
    tester,
  ) async {
    await openEditor(tester);

    await tester.ensureVisible(find.text('Delete note'));
    await tester.tap(find.text('Delete note'));
    await tester.pumpAndSettle();
    expect(find.text('Delete pin'), findsOneWidget);

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    // The dialog and the editor are gone, and so is the note, with its
    // delete queued for the server.
    expect(find.text('Delete pin'), findsNothing);
    expect(find.text('Edit note'), findsNothing);
    expect(await repo.getPostsOnce(_groupId), isEmpty);
    expect(await db.outboxCount(), 1);
  });

  testWidgets('cancelling the confirm keeps the note and the editor', (
    tester,
  ) async {
    await openEditor(tester);

    await tester.ensureVisible(find.text('Delete note'));
    await tester.tap(find.text('Delete note'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.text('Delete pin'), findsNothing);
    expect(find.text('Edit note'), findsOneWidget);
    expect(await repo.getPostsOnce(_groupId), hasLength(1));
    expect(await db.outboxCount(), 0);
  });
}
