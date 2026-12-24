import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mitlist/models/attachment_models.dart';
import 'package:mitlist/models/pinwall_models.dart';
import 'package:mitlist/providers/attachment_provider.dart';
import 'package:mitlist/providers/pinwall_provider.dart';
import 'package:mitlist/repositories/attachment_repository.dart';
import 'package:mitlist/repositories/pinwall_repository.dart';
import 'package:mitlist/services/background_uploads.dart';
import 'package:mitlist/services/pinwall_service.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:mitlist/widgets/pinwall/pinwall_photo_upload.dart';

const _groupId = '11111111-1111-1111-1111-111111111111';
const _serverNote = '33333333-3333-3333-3333-333333333333';

/// A server that is briefly overloaded (one 503) when the note goes out.
class _Pinwall implements PinwallService {
  var creates = 0;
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
    if (creates++ == 0) {
      throw DioException.badResponse(
        statusCode: 503,
        requestOptions: RequestOptions(path: '/pinwall/posts'),
        response: Response(
          requestOptions: RequestOptions(path: '/pinwall/posts'),
          statusCode: 503,
          data: {'error': 'busy'},
        ),
      );
    }
    return PinwallPost(
      id: _serverNote,
      groupId: groupId,
      userId: 'me',
      content: content,
      createdAt: DateTime.utc(2026, 12, 17),
    );
  }

  @override
  Future<void> attachPostAttachment({
    required String groupId,
    required String postId,
    required String attachmentId,
  }) async =>
      attached.add((postId, attachmentId));

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _Attachments implements AttachmentRepository {
  @override
  Future<Attachment> uploadAttachment({
    required String groupId,
    required String purpose,
    required String filename,
    required String contentType,
    required Uint8List bytes,
  }) async =>
      Attachment(
        id: 'att-1',
        groupId: groupId,
        userId: 'me',
        purpose: purpose,
        objectKey: 'k',
        contentType: contentType,
        byteSize: bytes.length,
        status: 'ready',
        createdAt: DateTime.utc(2026, 12, 17),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

void main() {
  // A photo pinned with a note whose create the server could not take just
  // then waits for the note, like the rest of the outbox, instead of ending
  // "failed" with a retry for the person to tap.
  testWidgets('a photo waits for its note when the note cannot sync yet',
      (tester) async {
    final db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    addTearDown(db.close);
    final service = _Pinwall();
    final repo =
        PinwallRepository(db: db, remote: service, onLocalWrite: () {});
    final container = ProviderContainer(overrides: [
      pinwallServiceProviderAsync.overrideWith((ref) async => service),
      attachmentRepositoryProvider.overrideWith((ref) async => _Attachments()),
    ]);
    addTearDown(container.dispose);
    final uploads = BackgroundUploads();
    addTearDown(uploads.dispose);

    final noteId = await tester.runAsync(() =>
        repo.createPostOfflineFirst(_groupId, content: 'Fridge', userId: 'me'));
    uploadPinwallPhotos(
      container: container,
      uploads: uploads,
      repo: repo,
      groupId: _groupId,
      postId: noteId!,
      photos: [
        (
          file: XFile.fromData(Uint8List.fromList(const [1, 2, 3]),
              name: 'fridge.png', mimeType: 'image/png'),
          bytes: Uint8List.fromList(const [1, 2, 3]),
        ),
      ],
    );

    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(seconds: 5));
    }

    expect(uploads.of(noteId).where((p) => p.failed), isEmpty,
        reason: 'the photo gave up while its note was still on its way');
    expect(service.attached, [(_serverNote, 'att-1')]);

    // This server answers no reads, so the refresh after the sync tries a few
    // more times before it leaves it to the next visit.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(minutes: 3));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    }
  });
}
