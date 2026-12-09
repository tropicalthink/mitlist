import 'package:flutter/material.dart';
import 'colors.dart';

class MitlistShadows {
  /// The one soft shadow: for things that float over the screen (a toast).
  /// In-flow cards, buttons and fields have none.
  static final List<BoxShadow> lifted = [
    BoxShadow(
      color: MitlistColors.neutral950.withValues(alpha: 0.16),
      offset: const Offset(0, 4),
      blurRadius: 16,
    ),
  ];

  static const List<BoxShadow> shadowNone = [
    BoxShadow(color: Colors.transparent, offset: Offset(0, 0), blurRadius: 0),
  ];

  static const List<BoxShadow> shadowSoft = [
    BoxShadow(
      color: MitlistColors.neutral950,
      offset: Offset(2, 2),
      blurRadius: 0,
    ),
  ];

  static const List<BoxShadow> shadowMedium = [
    BoxShadow(
      color: MitlistColors.neutral950,
      offset: Offset(4, 4),
      blurRadius: 0,
    ),
  ];

  static const List<BoxShadow> shadowStrong = [
    BoxShadow(
      color: MitlistColors.neutral950,
      offset: Offset(6, 6),
      blurRadius: 0,
    ),
  ];

  static const List<BoxShadow> shadowFloating = [
    BoxShadow(
      color: MitlistColors.neutral950,
      offset: Offset(8, 8),
      blurRadius: 0,
    ),
  ];
}
