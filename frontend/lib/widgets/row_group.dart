import 'package:flutter/material.dart';

import 'app_divider.dart';
import 'day_heading.dart';

/// Rows that belong together: an optional heading over them, a line between
/// them and no box round them. Every settings page is made of these, and
/// what is open between people on Money.
class RowGroup extends StatelessWidget {
  const RowGroup({super.key, this.title, this.about, required this.children});

  final String? title;

  /// A quiet line under the title.
  final String? about;

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (title != null) ListHeading(title!, first: true),
        if (about != null)
          Text(
            about!,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const AppDivider(),
          children[i],
        ],
      ],
    );
  }
}
