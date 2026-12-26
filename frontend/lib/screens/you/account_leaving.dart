import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/list_provider.dart' show appDatabaseProvider;
import '../../repositories/account_repository.dart';
import '../../sheets/conflict_resolution_sheet.dart';
import '../../sheets/failed_changes_sheet.dart';
import '../../theme/spacing.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_dialog.dart';
import '../../widgets/app_toast.dart';

/// Whether leaving the account (Log out on You, Delete account on Your data)
/// may go ahead with what is in the outbox. The account's own queued changes
/// do not count: they go with the session. A change still on its way holds
/// it until it syncs; one the server refused for good never will, so the
/// person is told and chooses between reviewing it and losing it. A change
/// that met a housemate's is in no queue: it waits for the person to say
/// which stays, so they are asked now, and leaving waits for the answer
/// (signing out wipes the device, and with it their side of it).
Future<bool> outboxLetsAccountGo(
  BuildContext context,
  WidgetRef ref, {
  required bool deleting,
}) async {
  final db = ref.read(appDatabaseProvider);
  if (await db.conflictCount() > 0) {
    if (!context.mounted) return false;
    await showConflictResolutionSheet(context);
    if (await db.conflictCount() > 0) return false;
  }
  final counts = await db.outboxCountsExcept(AccountRepository.opTypes);
  if (!context.mounted) return false;
  final l10n = AppLocalizations.of(context)!;
  if (counts.pending > 0) {
    AppToast.info(
      context,
      deleting ? l10n.accountDeleteNeedsSync : l10n.accountLogoutNeedsSync,
    );
    return false;
  }
  if (counts.failed == 0) return true;
  final goAnyway = await showAppDialog<bool>(
    context: context,
    title: l10n.accountFailedChangesTitle(counts.failed),
    body: Text(deleting
        ? l10n.accountDeleteFailedChangesBody
        : l10n.accountLogoutFailedChangesBody),
    actions: [
      AppButton(
        text: l10n.accountReviewFailedChanges,
        variant: AppButtonVariant.outline,
        onPressed: () => Navigator.of(context, rootNavigator: true).pop(false),
      ),
      const SizedBox(width: MitlistSpacing.sm),
      AppButton(
        text: deleting ? l10n.accountDeleteAnyway : l10n.accountLogOutAnyway,
        color: AppButtonColor.error,
        onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
      ),
    ],
  );
  if (goAnyway == false && context.mounted) {
    unawaited(showFailedChangesSheet(context));
  }
  return goAnyway == true;
}
