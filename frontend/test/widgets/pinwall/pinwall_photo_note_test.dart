// A note with a photo shows at once, with the photo from this device; the
// upload runs behind it, and a failed one stays on the note to retry.

import 'dart:io';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/attachment_models.dart';
import 'package:mitlist/models/pinwall_media_models.dart';
import 'package:mitlist/models/pinwall_models.dart';
import 'package:mitlist/providers/attachment_provider.dart';
import 'package:mitlist/providers/chore_provider.dart';
import 'package:mitlist/providers/finance_provider.dart';
import 'package:mitlist/providers/list_provider.dart';
import 'package:mitlist/providers/outbox_provider.dart'
    show connectivityServiceProvider;
import 'package:mitlist/providers/pinwall_provider.dart';
import 'package:mitlist/providers/presence_provider.dart';
import 'package:mitlist/repositories/attachment_repository.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/services/pinwall_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/widgets/pinwall/pinwall_composer.dart';
import 'package:mitlist/widgets/pinwall/pinwall_note_card.dart';

import '../../support/fakes.dart' as fakes;

const _groupId = '11111111-1111-1111-1111-111111111111';
const _userId = '22222222-2222-2222-2222-222222222222';
const _serverPostId = '33333333-3333-3333-3333-333333333333';

// Simulated network latencies (fake clock): what pinning used to wait for.
const _createLatency = Duration(milliseconds: 400);
const _uploadLatency = Duration(milliseconds: 1500);
const _attachLatency = Duration(milliseconds: 300);

// A 1x1 PNG.
final _png = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0xF0,
  0x1F, 0x00, 0x05, 0x00, 0x01, 0xFF, 0x89, 0x99, 0x3D, 0x1D, 0x00, 0x00,
  0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

/// The pinwall API: one household's notes and the photos attached to them.
class _Server implements PinwallService {
  final posts = <PinwallPost>[];
  final attached = <(String, String)>[];

  @override
  Future<PinwallPost> createPost(
    String groupId, {
    required String content,
    DateTime? remindAt,
    String? linkedEntityType,
    String? linkedEntityId,
    String? color,
    String? idempotencyKey,
  }) async {
    await Future<void>.delayed(_createLatency);
    final post = PinwallPost(
      id: _serverPostId,
      groupId: groupId,
      userId: _userId,
      content: content,
      createdAt: DateTime.utc(2026, 1, 2),
      media: const [],
    );
    posts.add(post);
    return post;
  }

  @override
  Future<void> attachPostAttachment({
    required String groupId,
    required String postId,
    required String attachmentId,
  }) async {
    await Future<void>.delayed(_attachLatency);
    attached.add((postId, attachmentId));
    final i = posts.indexWhere((p) => p.id == postId);
    final p = posts[i];
    posts[i] = PinwallPost(
      id: p.id,
      groupId: p.groupId,
      userId: p.userId,
      content: p.content,
      createdAt: p.createdAt,
      media: [
        ...?p.media,
        PinwallMediaItem(
          attachmentId: attachmentId,
          contentType: 'image/png',
          byteSize: _png.length,
          createdAt: DateTime.utc(2026, 1, 2),
          url: 'https://storage.invalid/$attachmentId',
        ),
      ],
    );
  }

  @override
  Future<List<PinwallPost>> listPosts(String groupId,
          {int limit = 50, int offset = 0}) async =>
      List.of(posts.reversed);

  @override
  Future<List<PinwallMediaItem>> listPostAttachments({
    required String groupId,
    required String postId,
  }) async =>
      const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Attachments implements AttachmentRepository {
  int failuresLeft = 0;
  int uploads = 0;

  @override
  Future<Attachment> uploadAttachment({
    required String groupId,
    required String purpose,
    required String filename,
    required String contentType,
    required Uint8List bytes,
  }) async {
    await Future<void>.delayed(_uploadLatency);
    if (failuresLeft > 0) {
      failuresLeft--;
      throw StateError('upload failed');
    }
    uploads++;
    return Attachment(
      id: '44444444-4444-4444-4444-44444444444$uploads',
      groupId: groupId,
      userId: _userId,
      purpose: purpose,
      objectKey: 'k',
      contentType: 'image/png',
      byteSize: bytes.length,
      status: 'ready',
      createdAt: DateTime.utc(2026, 1, 2),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late Directory dir;
  late File photo;

  setUp(() {
    db = AppDatabase(drift.DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ));
    dir = Directory.systemTemp.createTempSync('pinwall_photo_note');
    photo = File('${dir.path}/photo.png')..writeAsBytesSync(_png);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/image_picker'),
      (call) async => call.method == 'pickMultiImage' ? [photo.path] : null,
    );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/image_picker'), null);
    await db.close();
    dir.deleteSync(recursive: true);
  });

  /// Frames of fake time until [done], letting real file reads finish
  /// between frames (the picked photo is a real file).
  Future<int> pumpUntil(WidgetTester tester, bool Function() done) async {
    var elapsed = 0;
    while (!done()) {
      if (elapsed >= 10000) fail('still waiting after 10000 ms');
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 16));
      elapsed += 16;
    }
    return elapsed;
  }

  /// The composer above the household's notes, as the hub shows them, with a
  /// photo picked and a line typed.
  Future<void> composeWithPhoto(
    WidgetTester tester, {
    required _Server server,
    required _Attachments attachments,
  }) async {
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = PinwallRepository(db: db, remote: server);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        pinwallServiceProviderAsync.overrideWith((ref) async => server),
        pinwallRepositoryProvider.overrideWith((ref) async => repo),
        boardMembersProvider(_groupId).overrideWith((ref) async => const []),
        attachmentRepositoryProvider.overrideWith((ref) async => attachments),
        connectivityServiceProvider
            .overrideWithValue(fakes.FakeConnectivityService()),
        // Nothing to link the note to.
        cachedListsByGroupProvider(_groupId)
            .overrideWith((ref) => Stream.value(const [])),
        cachedCurrentChoresByGroupProvider(_groupId)
            .overrideWith((ref) => Stream.value(const [])),
        cachedExpensesByGroupProvider(_groupId)
            .overrideWith((ref) => Stream.value(const [])),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Column(children: [
            const Padding(
              padding: EdgeInsets.only(top: 24),
              child: PinwallComposer(groupId: _groupId, me: null),
            ),
            Expanded(
              child: StreamBuilder<List<PinwallPost>>(
                stream: repo.watchPosts(_groupId),
                builder: (context, snap) => ListView(children: [
                  for (final (i, post) in (snap.data ?? const []).indexed)
                    PinwallNoteCard(
                      variant: PinwallNoteCardVariant.hub,
                      index: i,
                      groupId: _groupId,
                      me: null,
                      post: post,
                      onOpenLinkedEntity: (_) {},
                    ),
                ]),
              ),
            ),
          ]),
        ),
      ),
    ));
    await tester.pump();
    await tester.tap(find.byTooltip('Attach photo'));
    await pumpUntil(
        tester, () => find.byTooltip('1 photo added').evaluate().isNotEmpty);
    await tester.enterText(find.byType(TextField), 'New mop is in the hall');
    await tester.pump();
  }

  Finder noteWith(Finder inside) =>
      find.descendant(of: find.byType(PinwallNoteCard), matching: inside);

  testWidgets('a note with a photo shows at once, its photo from this device',
      (tester) async {
    final server = _Server();
    final attachments = _Attachments();
    await composeWithPhoto(tester, server: server, attachments: attachments);

    await tester.tap(find.text('Pin it'));
    final shownAfter = await pumpUntil(
      tester,
      () =>
          noteWith(find.text('New mop is in the hall')).evaluate().isNotEmpty &&
          noteWith(find.byType(Image)).evaluate().isNotEmpty,
    );
    // ignore: avoid_print
    print('P1 photo note: note and photo shown after $shownAfter ms '
        '(simulated create ${_createLatency.inMilliseconds} + upload '
        '${_uploadLatency.inMilliseconds} + attach '
        '${_attachLatency.inMilliseconds} ms)');
    expect(shownAfter, lessThan(100),
        reason: 'the note waits for nothing past the local write');

    // The photo still reaches the server, on the note's server row.
    await pumpUntil(tester, () => server.attached.isNotEmpty);
    expect(server.attached,
        [(_serverPostId, '44444444-4444-4444-4444-444444444441')]);
    await pumpUntil(tester, () => server.posts.single.media!.isNotEmpty);
  });

  testWidgets('a photo that fails to upload stays on the note to retry',
      (tester) async {
    final handle = tester.ensureSemantics();
    final server = _Server();
    final attachments = _Attachments()..failuresLeft = 1;
    await composeWithPhoto(tester, server: server, attachments: attachments);

    await tester.tap(find.text('Pin it'));
    await pumpUntil(
        tester,
        () => find
            .bySemanticsLabel("Photo didn't upload. Tap to retry.")
            .evaluate()
            .isNotEmpty);
    expect(server.attached, isEmpty);
    expect(noteWith(find.text('New mop is in the hall')), findsOneWidget);

    await tester
        .tap(find.bySemanticsLabel("Photo didn't upload. Tap to retry."));
    await pumpUntil(tester, () => server.attached.isNotEmpty);
    expect(server.attached,
        [(_serverPostId, '44444444-4444-4444-4444-444444444441')]);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.bySemanticsLabel("Photo didn't upload. Tap to retry."),
        findsNothing);
    handle.dispose();
  });
}
