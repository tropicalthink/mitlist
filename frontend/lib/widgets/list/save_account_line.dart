import 'package:drift/drift.dart' show Variable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/api_config.dart';
import '../../l10n/app_localizations.dart';
import '../../models/auth_models.dart';
import '../../providers/auth_provider.dart';
import '../../providers/group_provider.dart';
import '../../providers/list_provider.dart' show appDatabaseProvider;
import '../../sheets/save_account_sheet.dart';
import 'list_quiet_line.dart';

/// Whether the guest signed in here has something in the household that a
/// forgotten session would cost them: a line they wrote, an expense they are
/// in, or a second day. Someone who has only just come in has not.
final guestHasStakeProvider =
    StreamProvider.autoDispose.family<bool, String>((ref, groupId) async* {
  final User? me;
  try {
    me = (await ref.watch(authServiceProviderAsync.future)).cachedMe;
  } catch (_) {
    yield true; // no account service here (tests)
    return;
  }
  if (me == null ||
      !DateUtils.isSameDay(me.createdAt.toLocal(), DateTime.now())) {
    yield true;
    return;
  }
  final db = ref.watch(appDatabaseProvider);
  yield* db
      .customSelect(
        'SELECT EXISTS(SELECT 1 FROM list_items_table i '
        'JOIN lists_table l ON l.id = i.list_id '
        'WHERE l.group_id = ?1 AND i.added_by = ?2) '
        'OR EXISTS(SELECT 1 FROM expenses_table '
        "WHERE group_id = ?1 AND (payer_id = ?2 OR splits_json LIKE '%' || ?2 || '%')) "
        'AS stake',
        variables: [Variable(groupId), Variable(me.id)],
        readsFrom: {db.listItemsTable, db.listsTable, db.expensesTable},
      )
      .watchSingle()
      .map((row) => row.read<bool>('stake'))
      .distinct();
});

/// "Keep Home safe: save your account" (D-79): for a guest once someone else
/// lives in the household and they have something to lose there
/// ([guestHasStakeProvider]), and from then on until the account is saved.
/// One quiet line, never a dialog; nothing waits on it. In a browser it says
/// why: nothing but the browser knows who they are, unless they went on from
/// or to another device with a code.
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

  /// Whether the line shows: a guest in a household of two or more, with
  /// something in it.
  static bool shows({
    required bool isGuest,
    required int? memberCount,
    required bool hasStake,
  }) =>
      isGuest && (memberCount ?? 0) >= 2 && hasStake;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isGuest = ref.watch(isGuestProvider);
    final count = ref.watch(householdMemberCountProvider(groupId));
    final hasStake = isGuest &&
        (ref.watch(guestHasStakeProvider(groupId)).valueOrNull ?? false);
    if (!shows(isGuest: isGuest, memberCount: count, hasStake: hasStake)) {
      return const SizedBox.shrink();
    }
    final auth = ApiConfig.isWeb
        ? ref.watch(authServiceProviderAsync).valueOrNull
        : null;
    final me = auth == null || auth.isKnownElsewhere ? null : auth.cachedMe;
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
        text: me != null && me.hasName
            ? l10n.saveAccountLineBrowser(me.firstName)
            : l10n.saveAccountLine(household),
        actionLabel: l10n.saveAccountAction,
        inList: inList,
        pictures: pictures,
        onAction: () => showSaveAccountSheet(context, householdName: household),
      ),
    );
  }
}
