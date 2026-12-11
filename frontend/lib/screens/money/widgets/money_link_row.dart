import 'package:flutter/material.dart';

import '../../../theme/spacing.dart';
import '../../../widgets/app_icon.dart';

/// A plain row that says where it goes and opens it: an icon, the words, a
/// chevron. At least 44 high.
class MoneyLinkRow extends StatelessWidget {
  const MoneyLinkRow({
    super.key,
    required this.icon,
    required this.text,
    required this.onTap,
  });

  /// An [AppIcon] name.
  final String icon;
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: MitlistSpacing.md,
              vertical: MitlistSpacing.sm,
            ),
            child: Row(
              children: [
                AppIcon(name: icon, size: 20, color: scheme.onSurfaceVariant),
                const SizedBox(width: MitlistSpacing.md),
                Expanded(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
                AppIcon(
                  name: 'chevronRight',
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
