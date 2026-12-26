import 'package:flutter/material.dart';

import '../theme/spacing.dart';
import 'app_icon.dart';
import 'app_tap.dart';

/// A way to somewhere else in the app, wherever one stands among other
/// things (Home, Money, Kitchen): its icon, where it goes, what is there now
/// under it, and a chevron. No box; a setting is a `SettingsRow`.
class LinkRow extends StatelessWidget {
  const LinkRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.value,
    this.trailing,
    this.expanded,
    this.padding = EdgeInsets.zero,
    required this.onTap,
  });

  /// An [AppIcon] name.
  final String icon;
  final String title;
  final String? subtitle;

  /// A few words at the row's end, before the chevron ("5 bills"); under the
  /// title where the two do not fit side by side.
  final String? value;

  /// A button of the row's own, in the chevron's place.
  final Widget? trailing;

  /// For a row that opens what is under it instead of another page: whether
  /// it is open now.
  final bool? expanded;

  /// The page's margin, where the row reaches the screen's edges.
  final EdgeInsets padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final small = theme.textTheme.bodySmall?.copyWith(color: muted);
    final name = Text(
      title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodyLarge,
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
            maxLines: 3,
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
            AppIcon(name: icon, size: MitlistSpacing.space5, color: muted),
            const SizedBox(width: MitlistSpacing.space3),
            Expanded(
              child: trailing == null ? words : TapWords(child: words),
            ),
            const SizedBox(width: MitlistSpacing.sm),
            trailing ??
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
        ),
      ),
    );
    // With a button of its own the row is two things to press.
    return trailing == null
        ? AppTap(ink: true, onTap: onTap, expanded: expanded, child: row)
        : AppTapAround(ink: true, onTap: onTap, child: row);
  }
}
