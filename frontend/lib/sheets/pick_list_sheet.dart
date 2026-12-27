import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../models/list_models.dart';
import '../providers/list_provider.dart';
import '../utils/home_summary.dart' show listLastTouched;
import '../widgets/app_bottom_sheet.dart';
import '../widgets/link_row.dart';
import '../widgets/row_group.dart';

/// What [pickList] answers for "New list"; list ids are UUIDs.
const newListPicked = '';

/// Asks which of [lists] something goes on, the one used last first. Answers
/// its id, [newListPicked], or null when the sheet was closed.
Future<String?> pickList(
  BuildContext context,
  WidgetRef ref, {
  required String groupId,
  required List<ItemList> lists,
}) async {
  final counts = await ref.read(listItemCountsProvider(groupId).future);
  if (!context.mounted) return null;
  final l10n = AppLocalizations.of(context)!;
  DateTime touched(ItemList list) => listLastTouched(list, counts[list.id]);
  final inOrder = [
    for (final list in lists)
      if (!list.isArchived) list,
  ]..sort((a, b) => touched(b).compareTo(touched(a)));
  return showAppBottomSheet<String>(
    context: context,
    title: l10n.scanReviewAddToWhichList,
    body: Builder(
      builder: (sheet) => RowGroup(
        children: [
          for (final list in inOrder)
            LinkRow(
              icon: 'listBullet',
              label: list.name,
              value: switch (counts[list.id]) {
                final count? => l10n.listOpenCount(count.open),
                null => null,
              },
              chevron: false,
              onTap: () => Navigator.of(sheet).pop(list.id),
            ),
          LinkRow(
            icon: 'plus',
            label: l10n.hubQuickAddList,
            chevron: false,
            onTap: () => Navigator.of(sheet).pop(newListPicked),
          ),
        ],
      ),
    ),
  );
}
