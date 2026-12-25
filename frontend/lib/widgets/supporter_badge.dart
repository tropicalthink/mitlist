import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/theme.dart';
import 'brand/brand_mark.dart';

/// The small acorn shown next to a supporter's name: what they gave the
/// squirrel.
///
/// This is the social half of the supporter pack: a theme is private, but the
/// badge is what a housemate notices. Drawn in the accent colour so it
/// picks up whatever the viewer has chosen.
class SupporterBadge extends StatelessWidget {
  const SupporterBadge({super.key, this.size = 14});

  final double size;

  @override
  Widget build(BuildContext context) {
    final label = AppLocalizations.of(context)!.supporterBadgeLabel;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        label: label,
        child: BrandAcorn(
          size: size,
          ink: MitlistTones.of(context).primaryText,
        ),
      ),
    );
  }
}
