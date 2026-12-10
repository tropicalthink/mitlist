import 'package:flutter/material.dart';

import 'colors.dart';

/// Pastel tile backgrounds and a header stripe derived from a stable seed
/// (e.g. list id), using Mitlist palette tokens only.
class ListTileAccent {
  const ListTileAccent({
    required this.tileBackground,
    required this.titleColor,
    required this.iconColor,
    required this.stripe,
  });

  final Color tileBackground;
  final Color titleColor;
  final Color iconColor;
  final Color stripe;

  /// Snippet / secondary lines on the tinted card: blends title into tile
  /// so we never use flat gray on a pastel (better contrast + hue harmony).
  Color get snippetOnTile => Color.alphaBlend(
        titleColor.withValues(alpha: 0.68),
        tileBackground,
      );

  /// Dark tiles are the light ones' hues as a faint tint over the dark
  /// surface. The full 900 shades (rust, forest green, brown) were the
  /// loudest thing on a dark screen (plans/051, smaller notes).
  static final List<Color> _darkBackgrounds = <Color>[
    MitlistColors.neutral800,
    _darkTint(MitlistColors.primary500, 0.16),
    _darkTint(MitlistColors.neutral400, 0.10),
    _darkTint(MitlistColors.success500, 0.14),
    _darkTint(MitlistColors.warning500, 0.12),
  ];

  static Color _darkTint(Color hue, double alpha) =>
      Color.alphaBlend(hue.withValues(alpha: alpha), MitlistColors.neutral900);

  static ListTileAccent fromSeed(String seed, Brightness brightness) {
    final i = seed.hashCode.abs() % 5;
    if (brightness == Brightness.dark) {
      return ListTileAccent(
        tileBackground: _darkBackgrounds[i],
        titleColor: MitlistColors.surfaceSoft,
        iconColor: MitlistColors.primary300,
        stripe: MitlistColors.primary400,
      );
    }

    const backgrounds = <Color>[
      MitlistColors.primary100,
      MitlistColors.success100,
      MitlistColors.warning100,
      MitlistColors.primary50,
      MitlistColors.neutral100,
    ];
    const icons = <Color>[
      MitlistColors.primary600,
      MitlistColors.success700,
      MitlistColors.warning800,
      MitlistColors.primary500,
      MitlistColors.primary500,
    ];
    return ListTileAccent(
      tileBackground: backgrounds[i],
      titleColor: MitlistColors.textPrimary,
      iconColor: icons[i],
      stripe: MitlistColors.primary500,
    );
  }
}
