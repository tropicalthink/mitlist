import 'package:flutter/material.dart';

import '../theme/spacing.dart';
import 'whole_words.dart';

enum AppEmptyStatePadding {
  sm,
  md,
  lg,
}

/// The one design for "nothing here yet" and, through `LoadErrorState`, for
/// "this could not load" (D-20, calm): no box, no illustration, a title, one
/// sentence and one action. The household's own content is the loudest
/// thing on a screen, so an empty screen stays quiet.
class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    super.key,
    required this.title,
    this.description,
    this.action,
    this.secondaryAction,
    this.footer,
    this.paddingPreset = AppEmptyStatePadding.lg,
  });

  final String title;
  final String? description;

  /// The one thing to do next.
  final Widget? action;

  /// A quiet second way in (a ghost button), only where two are equally real:
  /// create or join a household, write a recipe or import one.
  final Widget? secondaryAction;

  /// Starting points under the action (suggestion chips), not more buttons.
  final Widget? footer;
  final AppEmptyStatePadding paddingPreset;

  EdgeInsetsGeometry get _padding => switch (paddingPreset) {
        AppEmptyStatePadding.sm => const EdgeInsets.symmetric(
            vertical: MitlistSpacing.space8,
            horizontal: MitlistSpacing.md,
          ),
        AppEmptyStatePadding.md => const EdgeInsets.symmetric(
            vertical: MitlistSpacing.space12,
            horizontal: MitlistSpacing.md,
          ),
        AppEmptyStatePadding.lg => const EdgeInsets.symmetric(
            vertical: MitlistSpacing.space16,
            horizontal: MitlistSpacing.md,
          ),
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: _padding,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (title.isNotEmpty)
              WholeWords(
                title,
                style: theme.textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
            if (description != null) ...[
              const SizedBox(height: MitlistSpacing.sm),
              WholeWords(
                description!,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: MitlistSpacing.md),
              action!,
            ],
            if (secondaryAction != null) ...[
              const SizedBox(height: MitlistSpacing.xs),
              secondaryAction!,
            ],
            if (footer != null) ...[
              const SizedBox(height: MitlistSpacing.md),
              footer!,
            ],
          ],
        ),
      ),
    );
  }
}
