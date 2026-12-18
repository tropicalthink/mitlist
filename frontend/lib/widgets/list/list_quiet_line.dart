import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/animations.dart';
import '../../theme/spacing.dart';
import '../app_button.dart';
import '../app_icon.dart';

/// One quiet line under a list: a sentence, one outline action (and maybe a
/// quieter second one) and, when it can be put away, a dismiss. What the
/// first run says in place of dialogs and checklists (D-79): who to share
/// the list with, saving the account, hearing about a housemate's changes.
/// Fades in once; under reduced motion it is simply there.
class ListQuietLine extends StatelessWidget {
  const ListQuietLine({
    super.key,
    required this.text,
    this.actionLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
    this.onDismiss,
    this.icon,
    this.leading,
  });

  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// A second, quieter choice on the same line ("Show a code").
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final VoidCallback? onDismiss;
  final String? icon;

  /// Drawn before the sentence instead of [icon] (an avatar).
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final hasActions = actionLabel != null || secondaryLabel != null;
    final line = Padding(
      padding: EdgeInsets.fromLTRB(
        MitlistSpacing.md,
        MitlistSpacing.sm,
        onDismiss == null ? MitlistSpacing.md : MitlistSpacing.xs,
        hasActions ? MitlistSpacing.xs : MitlistSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (leading != null) ...[
                leading!,
                const SizedBox(width: MitlistSpacing.sm),
              ] else if (icon != null) ...[
                AppIcon(name: icon!, size: 18, color: scheme.onSurfaceVariant),
                const SizedBox(width: MitlistSpacing.sm),
              ],
              Expanded(
                child: Text(
                  text,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (onDismiss != null)
                IconButton(
                  icon: AppIcon(
                    name: 'xMark',
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                  tooltip: l10n.commonDismiss,
                  onPressed: onDismiss,
                ),
            ],
          ),
          if (hasActions)
            Wrap(
              spacing: MitlistSpacing.sm,
              runSpacing: MitlistSpacing.xs,
              children: [
                if (actionLabel != null)
                  AppButton(
                    text: actionLabel!,
                    variant: AppButtonVariant.outline,
                    color: AppButtonColor.neutral,
                    size: AppButtonSize.sm,
                    onPressed: onAction,
                  ),
                if (secondaryLabel != null)
                  AppButton(
                    text: secondaryLabel!,
                    variant: AppButtonVariant.ghost,
                    color: AppButtonColor.neutral,
                    size: AppButtonSize.sm,
                    onPressed: onSecondary,
                  ),
              ],
            ),
        ],
      ),
    );
    if (!MitlistAnimations.enabled(context)) return line;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: MitlistAnimations.medium,
      curve: MitlistAnimations.easeEnter,
      builder: (context, t, child) => Opacity(opacity: t, child: child),
      child: line,
    );
  }
}
