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
    this.trailing,
    this.padding = EdgeInsets.zero,
    required this.onTap,
  });

  /// An [AppIcon] name.
  final String icon;
  final String title;
  final String? subtitle;

  /// A button of the row's own, in the chevron's place.
  final Widget? trailing;

  /// The page's margin, where the row reaches the screen's edges.
  final EdgeInsets padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return AppTapAround(
      ink: true,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: MitlistSpacing.space12),
        child: Padding(
          padding:
              padding + const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
          child: Row(
            children: [
              AppIcon(name: icon, size: MitlistSpacing.space5, color: muted),
              const SizedBox(width: MitlistSpacing.space3),
              Expanded(
                child: TapWords(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge,
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style:
                              theme.textTheme.bodySmall?.copyWith(color: muted),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: MitlistSpacing.sm),
              trailing ??
                  AppIcon(
                    name: 'chevronRight',
                    size: MitlistSpacing.space5,
                    color: muted,
                  ),
            ],
          ),
        ),
      ),
    );
  }
}
