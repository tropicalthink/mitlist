import 'package:flutter/material.dart';

import 'app_divider.dart';
import 'day_heading.dart';

/// A group on a settings page: an optional heading over its rows, a line
/// between them and no box round them. You, Your data, About and household
/// settings all use it, so every settings page reads the same.
class SettingsSection extends StatelessWidget {
  const SettingsSection({super.key, this.title, required this.children});

  final String? title;

  /// The rows, usually `LinkRow`s.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null) ListHeading(title!, first: true),
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const AppDivider(),
            children[i],
          ],
        ],
      );
}
