import 'package:flutter/material.dart';
import '../app_tap.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/app_localizations.dart';
import '../../models/activity_models.dart';
import '../../theme/spacing.dart';
import '../../utils/activity_lines.dart';
import '../../utils/hub_helpers.dart';
import '../app_button.dart';
import '../member_badge.dart';
import '../../utils/member_names.dart';

/// How many lines Home shows; "See all" opens the whole feed.
const activityWallLines = 5;

class ActivityWall extends StatelessWidget {
  const ActivityWall({
    super.key,
    required this.activities,
    required this.activityError,
    this.currentUserId,
    this.names = const {},
    this.letters = const {},
    this.former = const {},
    this.onSeeAll,
  });

  final List<ActivityLogModel> activities;
  final bool activityError;
  final String? currentUserId;

  /// Opens the whole feed; no link without it.
  final VoidCallback? onSeeAll;

  /// Everybody of the household by id, so each person wears the colour and
  /// the name they have on Money and the calendar.
  final Map<String, String> names;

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
          Text(
            l10n.hubActivityError,
            style: textTheme.bodySmall
                ?.copyWith(color: colorScheme.onSurfaceVariant),
          )
        else if (activities.isEmpty)
          Text(
            l10n.hubActivityEmptyDesc,
            style: textTheme.bodySmall
                ?.copyWith(color: colorScheme.onSurfaceVariant),
          )
        else
          for (final (i, line)
              in activityLines(activities).take(activityWallLines).indexed) ...[
            if (i > 0 && line.first)
              Divider(height: 1, color: colorScheme.outlineVariant),
            ActivityRow(
              line,
              currentUserId: currentUserId,
              names: names,
              letters: letters,
              former: former,
              when: relativeDay(line.day, l10n),
            ),
          ],
      ],
    );
  }
}

/// One thing somebody did, which opens what it is about. The first of what a
/// person did in a row carries their badge and name; the others stand under
/// it. Home's wall and the whole feed share it.
class ActivityRow extends StatelessWidget {
  const ActivityRow(
    this.line, {
    super.key,
    this.currentUserId,
    required this.names,
    this.letters = const {},
    this.former = const {},
    this.when,
  });

  final ActivityLine line;
  final String? currentUserId;

  /// Everybody of the household by id, as housemates call each other.
  final Map<String, String> names;

  /// What each person's badge says ([badgeLetters]).
  final Map<String, String> letters;

  /// Who no longer lives there: their badge stays, faded (plan 072).
  final Set<String> former;

  /// The day beside the name, where no heading above says it.
  final String? when;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    final item = line.event;
    final id = item.userId ?? '';
    final what = Text(
      formatActivityLine(item, l10n, currentUserId: currentUserId),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: textTheme.bodyMedium,
    );
    final row = Padding(
      padding: EdgeInsets.only(
        top: line.first ? MitlistSpacing.sm : 0,
        bottom: line.last ? MitlistSpacing.sm : 0,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: MitlistSpacing.space9),
        child: Row(
          // Under the line above, each as far from it as the next.
          crossAxisAlignment:
              line.first ? CrossAxisAlignment.center : CrossAxisAlignment.end,
          children: [
            if (line.first)
              MemberBadge(
                userId: id,
                // The person's own initials, also on the reader's rows ("You").
                initials: letters[id] ?? memberInitials(item.userName),
                roster: names.keys,
                size: MitlistSpacing.space9,
                faded: former.contains(id),
              )
            else
              const SizedBox(width: MitlistSpacing.space9),
            const SizedBox(width: MitlistSpacing.space3),
            Expanded(
              child: line.first
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [_who(context, l10n, id, item.userName), what],
                    )
                  : what,
            ),
          ],
        ),
      ),
    );
    return isNavigableAction(item.entityType)
        ? AppTap(ink: true, onTap: () => _open(context, item), child: row)
        : MergeSemantics(child: row);
  }

  Widget _who(BuildContext context, AppLocalizations l10n, String id,
      String? fullName) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Flexible(
          child: Text(
            formatUserLabel(id, currentUserId, l10n,
                name: names[id] ?? fullName),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall,
          ),
        ),
        if (when != null)
          Text(
            ' · $when',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
      ],
    );
  }

  void _open(BuildContext context, ActivityLogModel item) {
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
}
