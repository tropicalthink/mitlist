import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/auth_provider.dart';
import '../../providers/group_provider.dart';
import '../../sheets/save_account_sheet.dart';
import 'list_quiet_line.dart';

/// "Keep Home safe: save your account" (D-79): for a guest once someone else
/// lives in the household, and from then on until the account is saved. One
/// quiet line, never a dialog; nothing waits on it.
class SaveAccountLine extends ConsumerWidget {
  const SaveAccountLine({
    super.key,
    required this.groupId,
    this.padding = EdgeInsets.zero,
    this.inList = true,
    this.pictures = true,
  });

  final String groupId;
  final EdgeInsets padding;

  /// On a list's columns ([ListQuietLine.inList]); false on Home.
  final bool inList;
  final bool pictures;

  /// Whether the line shows: a guest in a household of two or more.
  static bool shows({required bool isGuest, required int? memberCount}) =>
      isGuest && (memberCount ?? 0) >= 2;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isGuest = ref.watch(isGuestProvider);
    final count = ref.watch(householdMemberCountProvider(groupId));
    if (!shows(isGuest: isGuest, memberCount: count)) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context)!;
    final household = ref
            .watch(cachedGroupsProvider)
            .valueOrNull
            ?.where((g) => g.id == groupId)
            .firstOrNull
            ?.name ??
        l10n.coldStartHouseholdName;
    return Padding(
      padding: padding,
      child: ListQuietLine(
        key: const ValueKey('save-account-line'),
        icon: 'lockClosed',
        text: l10n.saveAccountLine(household),
        actionLabel: l10n.saveAccountAction,
        inList: inList,
        pictures: pictures,
        onAction: () => showSaveAccountSheet(context, householdName: household),
      ),
    );
  }
}
