import 'package:flutter/material.dart';

class MitlistColors {
  static const Color primary50 = Color(0xFFFFF7ED);
  static const Color primary100 = Color(0xFFFFEDD5);
  static const Color primary200 = Color(0xFFFED7AA);
  static const Color primary300 = Color(0xFFFDBA74);
  static const Color primary400 = Color(0xFFFB923C);
  static const Color primary500 = Color(0xFFF97316);
  static const Color primary600 = Color(0xFFEA580C);
  static const Color primary700 = Color(0xFFC2410C);
  static const Color primary800 = Color(0xFF9A3412);
  static const Color primary900 = Color(0xFF7C2D12);
  static const Color primary950 = Color(0xFF431407);

  static const Color success50 = Color(0xFFECFDF5);
  static const Color success100 = Color(0xFFD1FAE5);
  static const Color success200 = Color(0xFFA7F3D0);
  static const Color success300 = Color(0xFF6EE7B7);
  static const Color success400 = Color(0xFF34D399);
  static const Color success500 = Color(0xFF10B981);
  static const Color success600 = Color(0xFF059669);
  static const Color success700 = Color(0xFF047857);
  static const Color success800 = Color(0xFF065F46);
  static const Color success900 = Color(0xFF064E3B);
  static const Color success950 = Color(0xFF022C22);

  static const Color warning50 = Color(0xFFFFFBEB);
  static const Color warning100 = Color(0xFFFEF3C7);
  static const Color warning200 = Color(0xFFFDE68A);
  static const Color warning300 = Color(0xFFFCD34D);
  static const Color warning400 = Color(0xFFFBBF24);
  static const Color warning500 = Color(0xFFF59E0B);
  static const Color warning600 = Color(0xFFD97706);
  static const Color warning700 = Color(0xFFB45309);
  static const Color warning800 = Color(0xFF92400E);
  static const Color warning900 = Color(0xFF78350F);
  static const Color warning950 = Color(0xFF4C2209);

  static const Color error50 = Color(0xFFFEF2F2);
  static const Color error100 = Color(0xFFFEE2E2);
  static const Color error200 = Color(0xFFFECACA);
  static const Color error300 = Color(0xFFFCA5A5);
  static const Color error400 = Color(0xFFF87171);
  static const Color error500 = Color(0xFFEF4444);
  static const Color error600 = Color(0xFFDC2626);
  static const Color error700 = Color(0xFFB91C1C);
  static const Color error800 = Color(0xFF991B1B);
  static const Color error900 = Color(0xFF7F1D1D);
  static const Color error950 = Color(0xFF661010);

  static const Color neutral50 = Color(0xFFFFFCF7);
  static const Color neutral100 = Color(0xFFF7F4EC);
  static const Color neutral200 = Color(0xFFEDE8DC);
  static const Color neutral300 = Color(0xFFDCD6C7);
  static const Color neutral400 = Color(0xFFBAB1A1);
  static const Color neutral500 = Color(0xFF988F80);
  static const Color neutral600 = Color(0xFF766C60);
  static const Color neutral700 = Color(0xFF5A5147);
  static const Color neutral800 = Color(0xFF453D36);
  static const Color neutral900 = Color(0xFF26211D);
  static const Color neutral950 = Color(0xFF1A1714);

  static const Color surfacePrimary = Color(0xFFFFFFFF);
  static const Color surfaceSecondary = Color(0xFFF7F4EC);
  static const Color surfaceElevated = Color(0xFFFFFFFF);
  static const Color surfaceHover = Color(0xFFEDE8DC);
  static const Color surfaceSoft = Color(0xFFFFFCF7);

  static const Color textPrimary = Color(0xFF1A1714);
  static const Color textSecondary = Color(0xFF5A5147);
  // neutral600: 4.7:1 on surfaceSoft — passes WCAG AA for hints and small labels.
  static const Color textTertiary = Color(0xFF766C60);
  // Decorative-only muted tone (the old textTertiary); below AA, never for text.
  static const Color textDisabled = Color(0xFF988F80);
  static const Color textOnPrimary = Color(0xFFFFFFFF);
  static const Color textOnError = Color(0xFFFFFFFF);
  static const Color textOnSuccess = Color(0xFFFFFFFF);

  static const Color borderPrimary = Color(0xFF1A1714);
  static const Color borderSecondary = Color(0xFFEDE8DC);
  static const Color borderSubtle = Color(0xFFDCD6C7);

  // Two border colours. Controls (checkboxes, inputs, chips, switches, outline
  // buttons) need 3:1 against every surface to read as operable; containers
  // and dividers stay soft so a screen of rows does not turn into a grid.
  static const Color borderControl = neutral600;
  static const Color borderSoft = neutral300;
  static const Color borderControlDark = neutral500;
  static const Color borderSoftDark = neutral800;

  static const Color noteYellow = Color(0xFFFFF9C4);
  static const Color notePeach = Color(0xFFFFE0B2);
  static const Color noteMint = Color(0xFFC8E6C9);
  static const Color noteSky = Color(0xFFB3E5FC);
  static const Color noteBlush = Color(0xFFF8BBD0);
  static const Color noteLavender = Color(0xFFE1BEE7);
  static const Color noteYellowDark = Color(0xFF6B5D3A);
  static const Color notePeachDark = Color(0xFF7A5A3A);
  static const Color noteMintDark = Color(0xFF3A5A40);
  static const Color noteSkyDark = Color(0xFF3A5A6B);
  static const Color noteBlushDark = Color(0xFF6B3A4A);
  static const Color noteLavenderDark = Color(0xFF5A4A6B);
  static const List<Color> notePalette = [
    noteYellow,
    notePeach,
    noteMint,
    noteSky,
    noteBlush,
    noteLavender,
  ];
  static const List<Color> notePaletteDark = [
    noteYellowDark,
    notePeachDark,
    noteMintDark,
    noteSkyDark,
    noteBlushDark,
    noteLavenderDark,
  ];

  /// Note palette keyed by the server-side color names on pinwall posts.
  /// Order matches [notePalette] / `kPinwallNoteColors`.
  static const Map<String, Color> notePaletteByName = {
    'yellow': noteYellow,
    'peach': notePeach,
    'mint': noteMint,
    'sky': noteSky,
    'blush': noteBlush,
    'lavender': noteLavender,
  };
  static const Map<String, Color> notePaletteByNameDark = {
    'yellow': noteYellowDark,
    'peach': notePeachDark,
    'mint': noteMintDark,
    'sky': noteSkyDark,
    'blush': noteBlushDark,
    'lavender': noteLavenderDark,
  };

  static const Color pinwallBoard = Color(0xFFC8A97A);
  static const Color pinwallBoardDark = Color(0xFF2A211A);
  static const Color pinwallBoardBorder = Color(0xFF8B5E3C);
  static const Color pinwallBoardBorderDark = Color(0xFF4A3C2E);

  /// The plaster wall the board hangs on, darker than the board in both modes.
  static const Color pinwallWall = Color(0xFF7C7064);
  static const Color pinwallWallDark = Color(0xFF14110E);

  static const Color scrimLight = Color(0xB31A1714);
  static const Color scrimDark = Color(0xB3000000);

  static const Color pinwallNoteTextLight = Color(0xFF5D4037);
  static const Color pinwallNoteTextDark = Color(0xFF8B7355);
  static const Color pinwallNoteErrorDark = Color(0xFF3A2A1A);

  static const Color composerBgLight = Color(0xFFFFF9C4);
  static const Color composerBgDark = Color(0xFF5D5000);
  static const Color composerBorderLight = Color(0xFFB8A800);
  static const Color composerBorderDark = Color(0xFF8B7A00);

  /// The four of Google's own mark (widgets/google_logo.dart), the same on
  /// light and dark as Google asks.
  static const Color googleRed = Color(0xFFEA4335);
  static const Color googleBlue = Color(0xFF4285F4);
  static const Color googleYellow = Color(0xFFFBBC05);
  static const Color googleGreen = Color(0xFF34A853);
}
