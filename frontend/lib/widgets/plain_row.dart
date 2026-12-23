import 'package:flutter/material.dart';

import '../theme/spacing.dart';
import 'app_tap.dart';

/// A tappable row in a plain list: a hairline under it and no box around
/// it (D-20: borders are for primary buttons and one highlight card). For
/// lists of things such as recipes or cookbooks, where AppCard made every
/// row a box. The row's words go in a [TapWords]: they are its name, and a
/// menu or a tick box beside them stays a control of its own.
class PlainRow extends StatelessWidget {
  const PlainRow({
    super.key,
    required this.child,
    this.onTap,
  });

  final Widget child;
  final VoidCallback? onTap;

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
    if (onTap == null) return row;
    return AppTapAround(ink: true, onTap: onTap, child: row);
  }
}
