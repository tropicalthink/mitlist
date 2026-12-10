import 'package:flutter/material.dart';

import '../theme/spacing.dart';

/// A tappable row in a plain list: a hairline under it and no box around
/// it (D-20: borders are for primary buttons and one highlight card). For
/// lists of things such as recipes or cookbooks, where AppCard made every
/// row a box.
class PlainRow extends StatelessWidget {
  const PlainRow({
    super.key,
    required this.child,
    this.onTap,
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final row = Container(
      constraints: const BoxConstraints(minHeight: MitlistSpacing.space14),
      padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
      decoration: BoxDecoration(
        border: Border(
          bottom:
              BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: child,
    );
    return Semantics(
      button: onTap != null,
      label: semanticLabel,
      child: onTap == null ? row : InkWell(onTap: onTap, child: row),
    );
  }
}
