import 'package:flutter/material.dart';

import '../theme/spacing.dart';
import 'app_card.dart';
import 'app_icon.dart';
import 'app_tap.dart';

/// A settings page's group: an optional small heading over one surface whose
/// rows are split by hairlines. You, Your data, About and household settings
/// all use it, so every settings page reads the same and stays short.
class SettingsSection extends StatelessWidget {
  const SettingsSection({super.key, this.title, required this.children});

  final String? title;

  /// The rows, usually [SettingsRow]s.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final divider = Divider(
      height: 1,
      thickness: 1,
      indent: MitlistSpacing.md,
      color: theme.colorScheme.outlineVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.only(
              left: MitlistSpacing.xs,
              bottom: MitlistSpacing.sm,
            ),
            child: Semantics(
              header: true,
              child: Text(
                title!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        AppCard(
          padding: AppCardPadding.none,
          // The rows' ink shows on the card, not under it.
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) divider,
                  children[i],
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// One setting on one line: its name, what it is set to on the right, and a
/// chevron when it opens something. [subtitle] is a quiet second line for
/// the few rows whose name alone does not say what is behind them.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    this.icon,
    required this.label,
    this.value,
    this.subtitle,
    this.subtitleLines = 3,
    this.trailing,
    this.onTap,
    this.color,
    this.semanticsLabel,
    this.selected,
  });

  final Widget? icon;
  final String label;

  /// The current value, muted, at the row's end.
  final String? value;
  final String? subtitle;
  final int subtitleLines;

  /// Replaces the chevron (a switch).
  final Widget? trailing;
  final VoidCallback? onTap;

  /// The label's colour, for a row that does something drastic.
  final Color? color;

  /// What a screen reader says instead of the row's words.
  final String? semanticsLabel;

  /// For a row that picks one of several (a household).
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final parts = [
      label,
      if (value != null) value!,
      if (subtitle != null) subtitle!
    ];
    final trailing = this.trailing;
    final body = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: MitlistSpacing.space12),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: MitlistSpacing.md,
          vertical: MitlistSpacing.sm,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) => Row(
            children: [
              if (icon != null) ...[
                IconTheme.merge(
                  data: IconThemeData(color: color),
                  child: icon!,
                ),
                const SizedBox(width: MitlistSpacing.md),
              ],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(color: color),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        maxLines: subtitleLines,
                        overflow: TextOverflow.ellipsis,
                        style:
                            theme.textTheme.bodySmall?.copyWith(color: muted),
                      ),
                  ],
                ),
              ),
              // At most a good third of the row, so the name keeps room
              // in German and at large text.
              if (value != null) ...[
                const SizedBox(width: MitlistSpacing.sm),
                ConstrainedBox(
                  constraints:
                      BoxConstraints(maxWidth: constraints.maxWidth * 0.42),
                  child: Text(
                    value!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                  ),
                ),
              ],
              if (trailing != null) ...[
                const SizedBox(width: MitlistSpacing.sm),
                // Part of the row, which works it.
                ExcludeFocus(child: trailing),
              ] else if (onTap != null) ...[
                const SizedBox(width: MitlistSpacing.xs),
                AppIcon(name: 'chevronRight', color: muted),
              ],
            ],
          ),
        ),
      ),
    );
    final said = semanticsLabel ?? parts.join(', ');
    // Nothing to press: words, not a button that is off.
    if (onTap == null && trailing is! Switch) {
      return Semantics(
        container: true,
        selected: selected,
        label: said,
        excludeSemantics: true,
        child: body,
      );
    }
    return AppTap(
      ink: true,
      onTap: onTap,
      selected: selected,
      toggled: trailing is Switch ? trailing.value : null,
      label: said,
      child: body,
    );
  }
}
