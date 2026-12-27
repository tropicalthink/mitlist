import 'package:flutter/material.dart';

import '../theme/spacing.dart';
import 'app_icon.dart';
import 'app_tap.dart';
import 'whole_words.dart';
import 'app_button_pair.dart';

/// One line that leads somewhere or changes something: its icon, its name,
/// what is there now at the end, and a chevron. The app's only such row, on
/// Home, over Money and the Kitchen, and on every settings page.
class LinkRow extends StatelessWidget {
  const LinkRow({
    super.key,
    this.icon,
    required this.label,
    this.name,
    this.value,
    this.subtitle,
    this.subtitleLines = 3,
    this.trailing,
    this.button,
    this.chevron = true,
    this.onTap,
    this.color,
    this.semanticsLabel,
    this.selected,
    this.expanded,
    this.padding = EdgeInsets.zero,
  });

  /// An [AppIcon] name.
  final String? icon;
  final String label;

  /// [label] as it is drawn, where plain words are not enough (a chore,
  /// marked in the colour of whose turn it is).
  final Widget? name;

  /// A few words at the row's end, before the chevron ("5 bills"); under the
  /// label where the two do not fit side by side.
  final String? value;

  /// A quiet second line, for the few rows whose name alone does not say
  /// what is behind them.
  final String? subtitle;
  final int subtitleLines;

  /// Takes the chevron's place and is worked by the row (a switch, a tick).
  final Widget? trailing;

  /// Takes the chevron's place and is pressed for itself ("Done").
  final Widget? button;

  /// Off in a sheet of things to do, where a row does something at once
  /// instead of leading to a page.
  final bool chevron;

  /// Null for a row that only says something.
  final VoidCallback? onTap;

  /// The label's colour, for a row that does something drastic.
  final Color? color;

  /// What a screen reader says instead of the row's words.
  final String? semanticsLabel;

  /// For a row that picks one of several (a household).
  final bool? selected;

  /// For a row that opens what is under it instead of another page: whether
  /// it is open now.
  final bool? expanded;

  /// The page's margin, where the row reaches the screen's edges.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final small = theme.textTheme.bodySmall?.copyWith(color: muted);
    final button = this.button;
    final trailing = this.trailing;
    final name = this.name ??
        WholeWords(
          label,
          maxLines: 3,
          style: theme.textTheme.bodyLarge?.copyWith(color: color),
        );
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (value == null)
          name
        else
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: MitlistSpacing.space3,
            children: [name, Text(value!, style: small)],
          ),
        if (subtitle != null)
          Text(
            subtitle!,
            maxLines: subtitleLines,
            overflow: TextOverflow.ellipsis,
            style: small,
          ),
      ],
    );
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: MitlistSpacing.space12),
      child: Padding(
        padding:
            padding + const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
        child: Row(
          children: [
            if (icon != null) ...[
              AppIcon(
                  name: icon!,
                  size: MitlistSpacing.space5,
                  color: color ?? muted),
              const SizedBox(width: MitlistSpacing.space3),
            ],
            Expanded(
              child: button == null
                  ? words
                  : WordsWithButton(
                      words: TapWords(child: words), button: button),
            ),
            if (button != null)
              const SizedBox.shrink()
            else if (trailing != null) ...[
              const SizedBox(width: MitlistSpacing.sm),
              ExcludeFocus(child: trailing),
            ] else if (onTap != null && chevron) ...[
              const SizedBox(width: MitlistSpacing.sm),
              AppIcon(
                name: switch (expanded) {
                  null => 'chevronRight',
                  true => 'chevronUp',
                  false => 'chevronDown',
                },
                size: MitlistSpacing.space5,
                color: muted,
              ),
            ],
          ],
        ),
      ),
    );
    // With a button of its own the row is two things to press.
    if (button != null) {
      return AppTapAround(ink: true, onTap: onTap, child: row);
    }
    final said = semanticsLabel ??
        [label, if (value != null) value!, if (subtitle != null) subtitle!]
            .join(', ');
    // Nothing to press: words, not a button that is off.
    if (onTap == null && trailing is! Switch) {
      return Semantics(
        container: true,
        selected: selected,
        label: said,
        excludeSemantics: true,
        child: row,
      );
    }
    return AppTap(
      ink: true,
      onTap: onTap,
      selected: selected,
      expanded: expanded,
      toggled: trailing is Switch ? trailing.value : null,
      label: said,
      child: row,
    );
  }
}
