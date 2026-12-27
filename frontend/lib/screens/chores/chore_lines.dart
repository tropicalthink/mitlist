import 'package:flutter/material.dart';

import '../../theme/spacing.dart';
import '../../widgets/app_button.dart';
import '../../widgets/link_row.dart';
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
  Widget build(BuildContext context) => RuledRow(
        child: LinkRow(
          label: title,
          value: '$count',
          expanded: open,
          onTap: onToggle,
        ),
      );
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
            for (var i = 0; i < 4; i++) const RowSkeleton(leading: 0),
          ],
        ),
      );
}

/// A row as wide as the words above it, on a line of its own.
class RuledRow extends StatelessWidget {
  const RuledRow({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
          ),
          child: child,
        ),
      );
}
