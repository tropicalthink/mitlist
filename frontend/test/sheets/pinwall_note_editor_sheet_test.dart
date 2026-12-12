import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/pinwall_models.dart';
import 'package:mitlist/providers/attachment_provider.dart';
import 'package:mitlist/providers/oauth_provider.dart';
import 'package:mitlist/providers/pinwall_provider.dart';
import 'package:mitlist/repositories/attachment_repository.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/services/background_uploads.dart';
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
  /// What the server says it offers; by default one that takes a note's
  /// reminder on an edit.
  const newServer = <String, dynamic>{'pinwall_reminder_edit': true};

  Future<void> openEditor(
    WidgetTester tester, {
    Size screen = const Size(390, 844),
    Future<List<XFile>> Function()? pickImages,
    PinwallPost? post,
    Map<String, dynamic>? server = newServer,
    Future<DateTime?> Function(BuildContext context, DateTime? initial)?
        pickReminder,
  }) async {
    final note = post ?? _post;
    if (post != null) {
      await db.upsertPinwallPosts(
        groupId: _groupId,
        postsJson: jsonEncode([post.toJson()]),
      );
    }
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pinwallRepositoryProvider.overrideWith((ref) async => repo),
          serverProvidersAnswerProvider.overrideWith((ref) async => server),
          // An upload that never finishes: the photo stays on the note,
          // uploading, with no retry timer left behind.
          attachmentRepositoryProvider
              .overrideWith((ref) => Completer<AttachmentRepository>().future),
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
                  post: note,
                  pickImages: pickImages,
                  pickReminder: pickReminder,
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
    expect(
      find.text('Everyone in the household stops seeing it.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    // The dialog and the editor are gone, and so is the note, with its
    // delete queued for the server.
    expect(
      find.text('Everyone in the household stops seeing it.'),
      findsNothing,
    );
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

    expect(
      find.text('Everyone in the household stops seeing it.'),
      findsNothing,
    );
    expect(find.text('Edit note'), findsOneWidget);
    expect(await repo.getPostsOnce(_groupId), hasLength(1));
    expect(await db.outboxCount(), 0);
  });

  testWidgets('on a phone the editor has no size: notes there are full width',
      (tester) async {
    await openEditor(tester);

    expect(find.text('Color'), findsOneWidget);
    expect(find.text('Size'), findsNothing);
    expect(find.text('Large'), findsNothing);
  });

  testWidgets('on a tablet, where the free board is, size is there',
      (tester) async {
    await openEditor(tester, screen: const Size(1024, 1366));

    expect(find.text('Size'), findsOneWidget);
    expect(find.text('Large'), findsOneWidget);
  });

  testWidgets('photos added from the editor go on the note at once',
      (tester) async {
    late BackgroundUploads uploads;
    await openEditor(
      tester,
      pickImages: () async => [
        XFile.fromData(Uint8List.fromList(const [1, 2, 3]),
            name: 'fridge.png', mimeType: 'image/png'),
      ],
    );
    uploads = ProviderScope.containerOf(
      tester.element(find.text('Edit note')),
    ).read(backgroundUploadsProvider);

    await tester.ensureVisible(find.text('Add photo'));
    await tester.tap(find.text('Add photo'));
    await tester.pump();
    await tester.pump();

    expect(find.text('1 photo added'), findsOneWidget);
    expect(uploads.of(_post.id), hasLength(1));
  });

  group('reminder', () {
    final friday = DateTime(2030, 1, 4, 15);

    Future<Map<String, dynamic>> queuedEdit() async {
      final op = (await db.getOutboxOpsByType('updatePinwallPost')).single;
      return (jsonDecode(op.payloadJson) as Map).cast<String, dynamic>();
    }

    testWidgets('a note without one is offered one, saved with the note',
        (tester) async {
      await openEditor(tester, pickReminder: (_, __) async => friday);

      await tester.tap(find.text('Add reminder'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Reminder · Jan 4'), findsOneWidget);

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final saved = (await repo.getPostsOnce(_groupId)).single;
      expect(saved.remindAt?.toUtc(), friday.toUtc());
      expect(await queuedEdit(), containsPair('reminder', isNotNull));
    });

    testWidgets('a reminder can be moved to another time', (tester) async {
      final note = PinwallPost(
        id: _post.id,
        groupId: _groupId,
        userId: _post.userId,
        content: _post.content,
        createdAt: _post.createdAt,
        remindAt: DateTime(2030, 1, 3, 9),
      );
      DateTime? offered;
      await openEditor(tester, post: note, pickReminder: (_, initial) async {
        offered = initial;
        return friday;
      });

      await tester.tap(find.textContaining('Reminder · Jan 3'));
      await tester.pumpAndSettle();
      expect(offered, DateTime(2030, 1, 3, 9));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect((await repo.getPostsOnce(_groupId)).single.remindAt?.toUtc(),
          friday.toUtc());
    });

    testWidgets('a reminder can be cleared', (tester) async {
      final note = PinwallPost(
        id: _post.id,
        groupId: _groupId,
        userId: _post.userId,
        content: _post.content,
        createdAt: _post.createdAt,
        remindAt: DateTime(2030, 1, 3, 9),
      );
      await openEditor(tester, post: note);

      await tester.tap(find.byTooltip('Clear reminder'));
      await tester.pumpAndSettle();
      expect(find.text('Add reminder'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect((await repo.getPostsOnce(_groupId)).single.remindAt, isNull);
    });

    testWidgets('a reminder that went out can be set again for a new time',
        (tester) async {
      final note = PinwallPost(
        id: _post.id,
        groupId: _groupId,
        userId: _post.userId,
        content: _post.content,
        createdAt: _post.createdAt,
        remindAt: DateTime(2026, 1, 3, 9),
        reminderSentAt: DateTime(2026, 1, 3, 9),
      );
      await openEditor(tester,
          post: note, pickReminder: (_, __) async => friday);

      await tester.tap(find.textContaining('Reminded · Jan 3'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Reminder · Jan 4'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final saved = (await repo.getPostsOnce(_groupId)).single;
      expect(saved.remindAt?.toUtc(), friday.toUtc());
      expect(saved.reminderSentAt, isNull, reason: 'the new time is to come');
    });

    testWidgets(
        'on an older server, which refuses the change, the editor does not '
        'offer it and the edit leaves the reminder alone', (tester) async {
      final note = PinwallPost(
        id: _post.id,
        groupId: _groupId,
        userId: _post.userId,
        content: _post.content,
        createdAt: _post.createdAt,
        remindAt: DateTime(2030, 1, 3, 9),
      );
      await openEditor(tester, post: note, server: const {});

      expect(find.text('Add reminder'), findsNothing);
      expect(find.byTooltip('Clear reminder'), findsNothing);
      expect(find.textContaining('Jan 3'), findsNothing);

      await tester.enterText(find.byType(TextField), 'Plumber on Saturday');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(await queuedEdit(), isNot(contains('reminder')));
      expect((await repo.getPostsOnce(_groupId)).single.remindAt,
          DateTime(2030, 1, 3, 9));
    });
  });
}
