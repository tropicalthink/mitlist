import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/app_localizations.dart';
import '../../models/auth_models.dart';
import '../../providers/app_areas_provider.dart';
import '../../providers/list_provider.dart';
import '../../sheets/chore_creation_sheet.dart';
import '../../moments/moment_director.dart';
import '../app_bottom_sheet.dart';
import '../link_row.dart';
import '../row_group.dart';
import '../pinwall/pinwall_composer.dart';
import 'hub_create_actions.dart';

/// Quick add from Home. Every option creates something on the spot (its
/// creation sheet, the list composer, the note composer) instead of only
/// switching tabs.
///
/// [context] and [ref] belong to the hub, not the sheet: each action runs
/// after the sheet has closed.
Future<void> showQuickAddSheet(
  BuildContext context,
  WidgetRef ref, {
  required String groupId,
  required User? me,
}) async {
  final l10n = AppLocalizations.of(context)!;
  MomentDirector.of(context).touch();

  await showAppBottomSheet<void>(
    context: context,
    title: l10n.hubQuickAddTitle,
    body: Consumer(
      builder: (sheetContext, sheetRef, _) {
        void run(Future<void> Function() action) {
          Navigator.of(sheetContext).pop();
          unawaited(action());
        }

        // A trip with no lists would only say there is nothing to shop for.
        final hasLists = sheetRef
                .watch(cachedListsByGroupProvider(groupId))
                .valueOrNull
                ?.any((l) => !l.isArchived) ??
            false;

        // Only the parts of the app this person uses.
        final areas = sheetRef.watch(visibleAreasProvider);
        final options = <(String, String, Future<void> Function())>[
          if (areas.contains(AppArea.money))
            (
              l10n.hubQuickAddExpense,
              'banknotes',
              () => addExpenseAndNotify(context, ref, groupId: groupId),
            ),
          if (areas.contains(AppArea.lists))
            (
              l10n.hubQuickAddToList,
              'listBullet',
              () => addToAList(context, ref, groupId: groupId),
            ),
          if (areas.contains(AppArea.chores))
            (
              l10n.hubQuickAddChore,
              'clipboardDocumentList',
              () => ChoreCreationSheet.show(context),
            ),
          (
            l10n.hubQuickAddNote,
            'pushPinOutline',
            () => PinwallComposer.show(context, groupId: groupId, me: me),
          ),
          // On-device OCR reads receipts and lists.
          if (areas.contains(AppArea.money) || areas.contains(AppArea.lists))
            (
              l10n.hubQuickAddScan,
              'documentScanner',
              () async => context.pushNamed('scanner'),
            ),
        ];

        return RowGroup(
          children: [
            for (final (label, icon, action) in options)
              LinkRow(
                icon: icon,
                label: label,
                chevron: false,
                onTap: () => run(action),
              ),
            if (hasLists && areas.contains(AppArea.lists))
              LinkRow(
                icon: 'shoppingCart',
                label: l10n.hubQuickAddShoppingTrip,
                chevron: false,
                onTap: () => run(() => context.pushNamed('shoppingTrip')),
              ),
          ],
        );
      },
    ),
  );
}
