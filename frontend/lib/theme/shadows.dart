import 'package:flutter/material.dart';
import 'colors.dart';

/// The design system has one shadow: no offset shadows, and nothing in the
/// screen's flow casts one (AGENTS.md). The pinwall board draws its own paper
/// and pin shadows.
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
}
