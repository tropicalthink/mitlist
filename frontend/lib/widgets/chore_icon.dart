import 'package:flutter/material.dart';

import '../utils/chore_catalog.dart';
import 'app_icon.dart';

/// What kind of chore this is, at a glance: an icon worked out on the device
/// from the chore's name or zone ([ChoreCatalog.iconFor]). Decoration only;
/// the row's text already says it. Nothing when the chore cannot be read.
class ChoreIcon extends StatelessWidget {
  const ChoreIcon({
    super.key,
    required this.name,
    this.zone,
    this.size = 20,
  });

  final String name;
  final String? zone;
  final double size;

  @override
  Widget build(BuildContext context) {
    final icon = ChoreCatalog.iconFor(name, zone: zone);
    if (icon == null) return const SizedBox.shrink();
    return ExcludeSemantics(
      child: AppIcon(
        name: icon,
        size: size,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}
