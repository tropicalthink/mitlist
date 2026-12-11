import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/group_provider.dart' show cachedGroupsProvider;
import '../../router.dart' show currentGroupIdProvider;
import '../../sheets/group_settings_sheet.dart';
import '../../theme/spacing.dart';
import '../../utils/active_group_context.dart';
import '../../widgets/mitlist_app_bar.dart';

/// Household settings as a page (/you/household): name, members and
/// invites, money, chore zones, leaving. More than a sheet's worth, and the
/// place people look for "settings", so it has an address of its own.
/// [groupId] defaults to the household in use.
class HouseholdSettingsScreen extends ConsumerWidget {
  const HouseholdSettingsScreen({super.key, this.groupId});

  final String? groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final groups = ref.watch(cachedGroupsProvider).valueOrNull ?? const [];
    final id =
        groupId ?? resolveActiveGroupId(groups, ref.watch(currentGroupIdProvider));
    return Scaffold(
      appBar: MitlistAppBar.titleText(
        l10n.sheetGroupSettingsTitle,
        showStandardActions: false,
      ),
      body: id == null
          ? const SizedBox.shrink()
          : SingleChildScrollView(
              padding: const EdgeInsets.all(MitlistSpacing.md),
              child: GroupSettingsSheet(groupId: id),
            ),
    );
  }
}
