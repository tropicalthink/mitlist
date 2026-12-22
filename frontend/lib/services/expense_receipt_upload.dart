import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/attachment_provider.dart';
import '../providers/finance_provider.dart';
import '../repositories/finance_repository.dart';
import 'background_uploads.dart';

/// Uploads a receipt's photo behind the sheet it came from and attaches it
/// once the expense has its server id. The expense shows the upload, and a
/// retry when it fails; the expense itself is saved and queued either way.
/// [container] outlives the sheet.
void uploadExpenseReceipt({
  required ProviderContainer container,
  required FinanceRepository repo,
  required String groupId,
  required String expenseId,
  required String filename,
  required String contentType,
  required Uint8List bytes,
}) {
  container.read(backgroundUploadsProvider).add(
        ownerId: expenseId,
        bytes: bytes,
        resolveOwnerId: repo.resolveId,
        upload: () async {
          final attachments =
              await container.read(attachmentRepositoryProvider.future);
          final attachment = await attachments.uploadAttachment(
            groupId: groupId,
            purpose: 'expense_receipt',
            filename: filename,
            contentType: contentType,
            bytes: bytes,
          );
          return attachment.id;
        },
        attach: (attachmentId) async {
          // Attaching needs the server id, so push the queued create now.
          final serverId = await repo.syncExpenseNow(expenseId);
          if (serverId == null) {
            if (await repo.waitsToSync(expenseId)) {
              throw const OwnerNotSyncedYet();
            }
            throw StateError('expense cannot sync');
          }
          final financeService =
              await container.read(financeServiceProviderAsync.future);
          await financeService.attachExpenseReceipt(
            groupId: groupId,
            expenseId: serverId,
            attachmentId: attachmentId,
          );
        },
      );
}
