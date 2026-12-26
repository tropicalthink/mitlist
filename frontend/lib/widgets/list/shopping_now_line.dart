import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../models/group_models.dart';
import '../../providers/presence_provider.dart' show boardMembersProvider;
import '../../providers/shopping_presence_provider.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../../utils/member_names.dart' show badgeLetters, firstLetter;
import '../member_badge.dart';

/// "Sam is shopping now": one quiet line with the housemate's badge in their
/// colour, shown while someone else is on a shopping trip with [listId].
/// Nothing at all otherwise (and against a server that never says).
class ShoppingNowLine extends ConsumerWidget {
  const ShoppingNowLine({
    super.key,
    required this.groupId,
    required this.listId,
    this.compact = false,
    this.color,
  });

  final String groupId;
  final String listId;

  /// The list card's size: a smaller badge and label text.
  final bool compact;

  /// Text colour; the screen's muted text when null.
  final Color? color;

  /// The line's words for [shoppers] (at least one).
  static String label(
      AppLocalizations l10n, List<GroupMemberProfile> shoppers) {
    final first = _firstName(shoppers.first);
    return shoppers.length == 1
        ? l10n.listShoppingNow(first)
        : l10n.listShoppingNowMore(first, shoppers.length - 1);
  }

  static String _firstName(GroupMemberProfile m) {
    final name = m.displayName.trim();
    return name.isEmpty ? name : name.split(RegExp(r'\s+')).first;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shoppers = ref
        .watch(listShoppersProvider((groupId: groupId, listId: listId)))
        .where((m) => m.displayName.trim().isNotEmpty)
        .toList();
    final theme = Theme.of(context);
    final Widget child;
    if (shoppers.isEmpty) {
      child = const SizedBox(width: double.infinity);
    } else {
      final names = {
        for (final m in ref.watch(boardMembersProvider(groupId)).valueOrNull ??
            const <GroupMemberProfile>[])
          m.userId: m.displayName,
      };
      final first = shoppers.first;
      final text = Text(
        label(AppLocalizations.of(context)!, shoppers),
        key: const ValueKey('shopping-now'),
        // A card's column is narrow: the words may take a second line there.
        maxLines: compact ? 2 : 1,
        overflow: TextOverflow.ellipsis,
        style:
            (compact ? theme.textTheme.labelSmall : theme.textTheme.bodySmall)
                ?.copyWith(color: color ?? theme.colorScheme.onSurfaceVariant),
      );
      child = Padding(
        padding: compact
            ? const EdgeInsets.only(top: MitlistSpacing.sm)
            : const EdgeInsets.fromLTRB(MitlistSpacing.md, MitlistSpacing.sm,
                MitlistSpacing.md, MitlistSpacing.xs),
        child: Row(
          children: [
            MemberBadge(
              userId: first.userId,
              initials: badgeLetters(names)[first.userId] ??
                  firstLetter(first.displayName),
              roster: names.keys,
              size: compact ? MitlistSpacing.space4 : MitlistSpacing.space5,
            ),
            const SizedBox(width: MitlistSpacing.sm),
            Expanded(child: text),
          ],
        ),
      );
    }
    return AnimatedSize(
      duration: MitlistAnimations.resolve(
          context, SpringCurve.settleTime(MitlistSprings.snap)),
      curve: const SpringCurve(MitlistSprings.snap),
      alignment: Alignment.topCenter,
      child: child,
    );
  }
}
