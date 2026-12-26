import 'package:flutter/material.dart';

import '../theme/spacing.dart';
import 'app_icon.dart';
import 'app_tap.dart';

/// One thing to do, at the end of a sheet: its icon and its words on one
/// line, in line with the text above, without a frame of its own. For what is
/// rarely pressed; what a sheet is for is an [AppButton].
class QuietActionRow extends StatelessWidget {
  const QuietActionRow({
    super.key,
    required this.icon,
    required this.text,
    required this.onTap,
    this.destructive = false,
  });

  final String icon;
  final String text;
  final VoidCallback? onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = destructive
        ? theme.colorScheme.error
        : theme.colorScheme.onSurfaceVariant;
    return AppTap(
      ink: true,
      label: text,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: MitlistSpacing.space12,
          minWidth: double.infinity,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.xs),
          child: Row(
            children: [
              AppIcon(name: icon, size: MitlistSpacing.space5, color: color),
              const SizedBox(width: MitlistSpacing.space3),
              Expanded(
                child: Text(
                  text,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: destructive ? color : theme.colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
