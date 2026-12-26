import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/spacing.dart';
import '../../utils/chore_day.dart';
import '../../utils/chore_words.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_tap.dart';
import '../../widgets/chores/rhythm_strip.dart';
import '../../widgets/member_badge.dart';
import '../../widgets/skeleton.dart';
import 'chore_row.dart';

/// What stands between the rows of the Chores tab.

/// The days over the rows: how far back they reach, and today. It stays at
/// the top while the rows pass under it.
class RhythmAxis extends SliverPersistentHeaderDelegate {
  const RhythmAxis({
    required this.layout,
    required this.height,
    required this.back,
    required this.today,
  });

  final ChoreRowLayout layout;
  final double height;

  /// "2 weeks ago" and "today", in the reader's language.
  final String back;
  final String today;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrink, bool overlaps) {
    final theme = Theme.of(context);
    final scale = layout.scale;
    final style = theme.textTheme.labelMedium
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    // Every row says its own days to a screen reader.
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          border: Border(
            bottom: BorderSide(
              color: overlaps
                  ? theme.colorScheme.outlineVariant
                  : theme.colorScheme.surface,
            ),
          ),
        ),
        child: Align(
          alignment: Alignment.centerRight,
          child: SizedBox(
            width: scale.width,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.centerLeft,
              children: [
                SizedBox(
                  width: scale.today - MitlistSpacing.space7,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(back, maxLines: 1, style: style),
                  ),
                ),
                Positioned(
                  left: scale.today - MitlistSpacing.space16,
                  width: MitlistSpacing.space16 * 2,
                  child: Text(
                    today,
                    maxLines: 1,
                    textAlign: TextAlign.center,
                    style: style?.copyWith(
                      color: theme.colorScheme.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(RhythmAxis old) =>
      old.layout != layout ||
      old.height != height ||
      old.back != back ||
      old.today != today;
}

/// A part of the tab, with today's line running through it.
class ChoreSectionHead extends StatelessWidget {
  const ChoreSectionHead(
      {super.key, required this.title, required this.layout});

  final String title;
  final ChoreRowLayout layout;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final words = Padding(
      padding: const EdgeInsets.fromLTRB(
        MitlistSpacing.md,
        MitlistSpacing.space3,
        MitlistSpacing.md,
        MitlistSpacing.space1,
      ),
      child: Semantics(
        header: true,
        child: Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ),
    );
    if (layout.stacked) return words;
    return TodayLine(
      scale: layout.scale,
      child: Row(
        children: [
          Expanded(child: words),
          SizedBox(width: layout.scale.width),
        ],
      ),
    );
  }
}

/// "Nothing for you today", and what comes next.
class NothingForYou extends StatelessWidget {
  const NothingForYou({super.key, required this.layout, this.next});

  final ChoreRowLayout layout;
  final String? next;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final words = Padding(
      padding: const EdgeInsets.fromLTRB(
        MitlistSpacing.md,
        MitlistSpacing.space3,
        MitlistSpacing.space0,
        MitlistSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            AppLocalizations.of(context)!.choreNothingToday,
            style: theme.textTheme.titleMedium,
          ),
          if (next case final next?)
            Padding(
              padding: const EdgeInsets.only(top: MitlistSpacing.space0_5),
              child: Text(
                next,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
    if (layout.stacked) return words;
    return TodayLine(
      scale: layout.scale,
      child: Row(
        children: [
          Expanded(child: words),
          SizedBox(width: layout.scale.width),
        ],
      ),
    );
  }
}

/// A part that stays folded until it is asked for.
class ChoreFoldHead extends StatelessWidget {
  const ChoreFoldHead({
    super.key,
    required this.title,
    required this.count,
    required this.open,
    required this.onToggle,
  });

  final String title;
  final int count;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppTap(
      ink: true,
      expanded: open,
      onTap: onToggle,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: MitlistSpacing.space12),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: MitlistSpacing.md,
            vertical: MitlistSpacing.sm,
          ),
          child: Row(
            children: [
              Flexible(
                child: Text(
                  '$title $count',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
              const SizedBox(width: MitlistSpacing.xs),
              AppIcon(
                name: open ? 'chevronUp' : 'chevronDown',
                size: 16,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The one thing the tab asks at a time: a change to the plan the household
/// seems to live by already, or a fresh start once a lot has waited. Yes, or
/// as it is.
class ChoreAsk extends StatelessWidget {
  const ChoreAsk({
    super.key,
    required this.text,
    required this.yes,
    required this.no,
    required this.onYes,
    required this.onNo,
  });

  final String text;
  final String yes;
  final String no;
  final VoidCallback onYes;
  final VoidCallback onNo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: MitlistSpacing.md,
          vertical: MitlistSpacing.space3,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(text, style: theme.textTheme.bodyLarge),
            const SizedBox(height: MitlistSpacing.sm),
            Wrap(
              spacing: MitlistSpacing.xs,
              runSpacing: MitlistSpacing.xs,
              children: [
                AppButton(
                  text: yes,
                  variant: AppButtonVariant.outline,
                  color: AppButtonColor.neutral,
                  onPressed: onYes,
                ),
                AppButton(
                  text: no,
                  variant: AppButtonVariant.ghost,
                  color: AppButtonColor.neutral,
                  onPressed: onNo,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Who did what in the last days, one line each, so nobody has to ask. The
/// whole of it opens the last weeks where the server keeps them.
class DoneLately extends StatelessWidget {
  const DoneLately({
    super.key,
    required this.did,
    required this.people,
    this.onOpen,
  });

  final List<PersonDid> did;
  final ChorePeople people;
  final VoidCallback? onOpen;

  /// Beyond this a big house is told how many more there are.
  static const _shown = 5;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final shown = did.length <= _shown + 1 ? did : did.sublist(0, _shown);
    final rest = did.length - shown.length;
    final body = Padding(
      padding: const EdgeInsets.fromLTRB(
        MitlistSpacing.md,
        MitlistSpacing.md,
        MitlistSpacing.md,
        MitlistSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.choreDoneLatelyTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(color: muted),
                ),
              ),
              if (onOpen != null)
                AppIcon(name: 'chevronRight', size: 16, color: muted),
            ],
          ),
          for (final person in shown)
            Padding(
              padding: const EdgeInsets.only(top: MitlistSpacing.space3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MemberBadge(
                    userId: person.who,
                    initials: people.initials(person.who),
                    roster: people.names.keys,
                    inked: true,
                    faded: people.former.contains(person.who),
                  ),
                  const SizedBox(width: MitlistSpacing.space3),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: people.called(l10n, person.who),
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const TextSpan(text: '  '),
                          TextSpan(
                            text: [
                              for (final c in person.chores)
                                c.times > 1
                                    ? l10n.choreDidTimes(c.name, c.times)
                                    : c.name,
                            ].join(', '),
                          ),
                        ],
                      ),
                      maxLines: 6,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
          if (rest > 0)
            Padding(
              padding: const EdgeInsets.only(top: MitlistSpacing.space3),
              child: Text(
                l10n.choreMorePeople(rest),
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ),
        ],
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child:
          onOpen == null ? body : AppTap(ink: true, onTap: onOpen, child: body),
    );
  }
}

/// Who is away, said quietly above the chores: your own time away with a
/// way to end it, or the housemates away today.
class ChoreAwayLine extends StatelessWidget {
  const ChoreAwayLine({
    super.key,
    required this.text,
    this.actionLabel,
    this.onAction,
  });

  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: MitlistSpacing.space11),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          MitlistSpacing.md,
          MitlistSpacing.sm,
          MitlistSpacing.sm,
          0,
        ),
        child: Row(
          children: [
            AppIcon(
              name: 'calendarDays',
              size: 18,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: MitlistSpacing.sm),
            Expanded(
              child: Text(
                text,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ),
            if (actionLabel case final label?)
              AppButton(
                text: label,
                variant: AppButtonVariant.ghost,
                color: AppButtonColor.neutral,
                size: AppButtonSize.sm,
                onPressed: onAction,
              ),
          ],
        ),
      ),
    );
  }
}

/// Quiet notice shown when a background refresh fails but saved chores are
/// still on screen, so the person knows they may be old and can try again.
class ChoreStaleNotice extends StatelessWidget {
  const ChoreStaleNotice({
    super.key,
    required this.message,
    required this.retryLabel,
    required this.onRetry,
  });

  final String message;
  final String retryLabel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: colorScheme.secondaryContainer,
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      padding: const EdgeInsets.fromLTRB(
        MitlistSpacing.md,
        MitlistSpacing.sm,
        MitlistSpacing.sm,
        MitlistSpacing.sm,
      ),
      child: Row(
        children: [
          AppIcon(
            name: 'arrowPath',
            size: 16,
            color: colorScheme.onSecondaryContainer,
          ),
          const SizedBox(width: MitlistSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSecondaryContainer,
                  ),
            ),
          ),
          const SizedBox(width: MitlistSpacing.sm),
          AppButton(
            text: retryLabel,
            size: AppButtonSize.sm,
            variant: AppButtonVariant.ghost,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}

/// A row while the chores are read for the first time: the words' and the
/// turn's room, on today's line.
class ChoreRowSkeleton extends StatelessWidget {
  const ChoreRowSkeleton({super.key, required this.layout});

  final ChoreRowLayout layout;

  @override
  Widget build(BuildContext context) {
    final scale = layout.scale;
    return SizedBox(
      height: MitlistSpacing.space14 + MitlistSpacing.xs,
      child: Row(
        children: [
          const SizedBox(width: MitlistSpacing.md),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: layout.stacked
                  ? const SizedBox.shrink()
                  : const AppSkeleton(
                      width: MitlistSpacing.space24,
                      height: MitlistSpacing.space4,
                    ),
            ),
          ),
          SizedBox(
            width: scale.width,
            child: Align(
              alignment: Alignment((scale.today * 2 / scale.width) - 1, 0),
              child: const AppSkeleton(
                width: MitlistSpacing.space7,
                height: MitlistSpacing.space7,
                borderRadius: AppSkeletonRadius.sm,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
