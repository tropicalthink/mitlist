import 'package:flutter/material.dart';

import '../../theme/spacing.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/app_tap.dart';
import '../../widgets/skeleton.dart';

// What stands round the note and the rows of the Chores tab.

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
                  '$title · $count',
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

/// A line under the sentences of the note, in the note's own voice: who is
/// away, whose last day comes, or the one thing the tab asks. With up to two
/// ways to answer.
class ChoreNoteLine extends StatelessWidget {
  const ChoreNoteLine({
    super.key,
    required this.text,
    this.yes,
    this.onYes,
    this.no,
    this.onNo,
  });

  final String text;
  final String? yes;
  final VoidCallback? onYes;
  final String? no;
  final VoidCallback? onNo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: MitlistSpacing.space3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            text,
            style: theme.textTheme.bodyLarge
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          if (yes != null || no != null)
            Padding(
              padding: const EdgeInsets.only(top: MitlistSpacing.sm),
              child: Wrap(
                spacing: MitlistSpacing.xs,
                runSpacing: MitlistSpacing.xs,
                children: [
                  if (yes case final yes?)
                    AppButton(
                      text: yes,
                      variant: AppButtonVariant.outline,
                      onPressed: onYes,
                    ),
                  if (no case final no?)
                    AppButton(
                      text: no,
                      variant: AppButtonVariant.ghost,
                      color: AppButtonColor.neutral,
                      onPressed: onNo,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The note while the chores are read for the first time on this device.
class ChoreNoteSkeleton extends StatelessWidget {
  const ChoreNoteSkeleton({super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(MitlistSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final width in const [0.4, 0.75, 0.6])
              Padding(
                padding: const EdgeInsets.only(bottom: MitlistSpacing.md),
                child: FractionallySizedBox(
                  widthFactor: width,
                  child: const AppSkeleton(
                    width: double.infinity,
                    height: MitlistSpacing.space6,
                  ),
                ),
              ),
          ],
        ),
      );
}
