import 'package:flutter/material.dart';
import '../app_tap.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/app_localizations.dart';
import '../../models/activity_models.dart';
import '../../theme/spacing.dart';
import '../../utils/hub_helpers.dart';
import '../../utils/member_names.dart';
import '../alert.dart';
import '../app_button.dart';
import '../member_badge.dart';

/// How many lines Home shows; "See all" opens the whole feed.
const activityWallLines = 5;

class ActivityWall extends StatelessWidget {
  const ActivityWall({
    super.key,
    required this.activities,
    required this.activityError,
    this.currentUserId,
    this.roster = const [],
    this.letters = const {},
    this.former = const {},
    this.onSeeAll,
  });

  final List<ActivityLogModel> activities;
  final bool activityError;
  final String? currentUserId;

  /// Opens the whole feed; no link without it.
  final VoidCallback? onSeeAll;

  /// The household's member ids, so each person wears the colour they have
  /// on Money and the calendar ([MemberColors]).
  final Iterable<String> roster;

  /// What each person's badge says ([badgeLetters]).
  final Map<String, String> letters;

  /// Who no longer lives there: their lines keep their colour, faded.
  final Set<String> former;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The button goes under the title when large text leaves no room.
        OverflowBar(
          alignment: MainAxisAlignment.spaceBetween,
          overflowAlignment: OverflowBarAlignment.end,
          children: [
            Semantics(
              header: true,
              child: Text(
                l10n.hubActivityTitle,
                style: textTheme.titleMedium,
              ),
            ),
            if (onSeeAll != null && activities.isNotEmpty)
              // The button's own padding would hold its word off the edge
              // the rows below end on.
              Transform.translate(
                offset: const Offset(MitlistSpacing.space3, 0),
                child: AppButton(
                  text: l10n.hubActivitySeeAll,
                  variant: AppButtonVariant.ghost,
                  size: AppButtonSize.sm,
                  onPressed: onSeeAll,
                ),
              ),
          ],
        ),
        const SizedBox(height: MitlistSpacing.sm),
        if (activityError)
          AppAlert(
            type: AppAlertType.error,
            message: l10n.hubActivityError,
          )
        else if (activities.isEmpty)
          Text(
            l10n.hubActivityEmpty,
            style: textTheme.bodySmall
                ?.copyWith(color: colorScheme.onSurfaceVariant),
          )
        else
          Column(
            children: [
              for (var i = 0;
                  i < activities.take(activityWallLines).length;
                  i++) ...[
                if (i > 0)
                  Divider(height: 1, color: colorScheme.outlineVariant),
                ActivityRow(
                  item: activities[i],
                  currentUserId: currentUserId,
                  roster: roster,
                  letters: letters,
                  former: former,
                ),
              ],
            ],
          ),
      ],
    );
  }
}

/// One line of the household feed: who, what and when; tapping it opens
/// what it is about. Home's wall and the whole feed share it.
class ActivityRow extends StatelessWidget {
  const ActivityRow({
    super.key,
    required this.item,
    this.currentUserId,
    required this.roster,
    this.letters = const {},
    this.former = const {},
  });

  final ActivityLogModel item;
  final String? currentUserId;
  final Iterable<String> roster;

  /// What each person's badge says ([badgeLetters]).
  final Map<String, String> letters;

  /// Who no longer lives there: their badge stays, faded (plan 072).
  final Set<String> former;

  void _onTap(BuildContext context) {
    final entityType = item.entityType;
    final entityId = item.entityId;

    switch (entityType) {
      case 'list':
        context.pushNamed('listDetail', pathParameters: {'listId': entityId});
      case 'expense':
      case 'settlement':
        context.goNamed('money');
      case 'pinwall_post':
        context.pushNamed('pinwallBoard', queryParameters: {'note': entityId});
      case 'chore':
        context.goNamed('chores', queryParameters: {'item': entityId});
      case 'recipe':
        context.goNamed('recipes');
      case 'meal_plan':
        context.pushNamed('mealPlan', extra: item.groupId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final userLabel = formatUserLabel(item.userId ?? '', currentUserId, l10n,
        name: item.userName);
    final message =
        formatActivityLine(item, l10n, currentUserId: currentUserId);
    final tappable = isNavigableAction(item.entityType);

    return _line(
      context,
      tappable,
      Padding(
        padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MemberBadge(
              userId: item.userId ?? '',
              // From the person's own name, also on the reader's rows
              // ("You").
              initials: letters[item.userId] ??
                  firstLetter(item.userName?.trim().isNotEmpty == true
                      ? item.userName!
                      : userLabel),
              roster: roster,
              size: MitlistSpacing.space9,
              faded: former.contains(item.userId),
            ),
            const SizedBox(width: MitlistSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    userLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.labelMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: MitlistSpacing.xs),
                  Text(
                    message,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _line(BuildContext context, bool tappable, Widget child) => tappable
      ? AppTap(ink: true, onTap: () => _onTap(context), child: child)
      : MergeSemantics(child: child);
}
