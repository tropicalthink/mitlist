import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../providers/attachment_provider.dart';
import '../../providers/pinwall_provider.dart';
import '../../repositories/pinwall_repository.dart';
import '../../services/background_uploads.dart';

/// A photo picked for a note, read once so it can show before it uploads.
typedef PickedPinwallPhoto = ({XFile file, Uint8List bytes});

/// Hands [photos] for note [postId] to the background uploads: each shows on
/// the note from its bytes at once, uploads, and attaches once the note has
/// its server id, so a note pinned offline takes photos too. Shared by the
/// composer (a new note) and the editor (a note already on the wall).
void uploadPinwallPhotos({
  required ProviderContainer container,
  required BackgroundUploads uploads,
  required PinwallRepository repo,
  required String groupId,
  required String postId,
  required List<PickedPinwallPhoto> photos,
}) {
  for (final photo in photos) {
    uploads.add(
      ownerId: postId,
      bytes: photo.bytes,
      resolveOwnerId: repo.resolveId,
      upload: () async {
        final attachments =
            await container.read(attachmentRepositoryProvider.future);
        final a = await attachments.uploadAttachment(
          groupId: groupId,
          purpose: 'pinwall_media',
          filename: photo.file.name,
          contentType: photo.file.mimeType ?? '',
          bytes: photo.bytes,
        );
        return a.id;
      },
      attach: (attachmentId) async {
        final serverId = await repo.syncPostNow(postId);
        if (serverId == null) {
          if (await repo.waitsToSync(postId)) throw const OwnerNotSyncedYet();
          throw StateError('note cannot sync');
        }
        final svc = await container.read(pinwallServiceProviderAsync.future);
        await svc.attachPostAttachment(
          groupId: groupId,
          postId: serverId,
          attachmentId: attachmentId,
        );
        // The attach has landed; the list refresh is best-effort.
        await repo.refreshPosts(groupId).catchError((_) {});
      },
    );
  }
}
