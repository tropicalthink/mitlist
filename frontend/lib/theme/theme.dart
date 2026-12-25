import 'package:flutter/material.dart';
import 'accent.dart';
import 'colors.dart';
import 'page_transitions.dart';
import 'typography.dart';

class MitlistTheme {
  static const double radiusNone = 0;
  static const double radiusSm = 4;
  static const double radiusMd = 8;
  static const double radiusLg = 12;
  static const double radiusFull = 9999;

  static const Cubic easeMicro = Cubic(0.4, 0.0, 0.2, 1.0);
  static const Cubic easePage = Cubic(0.4, 0.0, 0.6, 1.0);
  static const Cubic easeToast = Cubic(0.25, 0.46, 0.45, 0.94);
  static const Cubic easeSettle = Cubic(0.25, 1.0, 0.5, 1.0);

  /// The light theme in the default accent.
  static ThemeData get light => lightWith(MitlistAccent.defaultAccent);

  /// The dark theme in the default accent.
  static ThemeData get dark => darkWith(MitlistAccent.defaultAccent);

  /// The light theme with [accent] as its primary ramp. Everything but the
  /// primary colours is identical across accents.
  /// [highContrast] is for people whose phone or browser asks for it.
  static ThemeData lightWith(MitlistAccent accent,
      {bool boldText = false, bool highContrast = false}) {
    final p = accent.palette;
    final primary = _readableFill([p.s500, p.s600, p.s700]);
    final colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: primary,
      onPrimary: _labelOn(primary),
      primaryContainer: p.s100,
      onPrimaryContainer: p.s950,
      // The accent, pale, the same by day and by night: where you are in the
      // bottom bar.
      primaryFixed: p.s200,
      onPrimaryFixed: MitlistColors.neutral950,
      secondary: MitlistColors.neutral700,
      onSecondary: MitlistColors.textOnPrimary,
      secondaryContainer: MitlistColors.surfaceSecondary,
      onSecondaryContainer: MitlistColors.textPrimary,
      // Tertiary is the success colour: done, settled, online, you're owed.
      tertiary: MitlistColors.success700,
      onTertiary: MitlistColors.textOnSuccess,
      tertiaryContainer: MitlistColors.success50,
      onTertiaryContainer: MitlistColors.success900,
      error: MitlistColors.error700,
      onError: MitlistColors.textOnError,
      errorContainer: MitlistColors.error50,
      onErrorContainer: MitlistColors.error900,
      surface: MitlistColors.surfaceSoft,
      onSurface: MitlistColors.textPrimary,
      // Without this, Flutter falls back to `surface` for surfaceContainerLow,
      // which made every "quiet panel" (done-section header, running-low
      // strip, group banner…) visually identical to plain rows in light mode.
      surfaceContainerLow: MitlistColors.surfaceSecondary,
      surfaceContainerHighest: MitlistColors.surfaceSecondary,
      onSurfaceVariant: MitlistColors.textSecondary,
      // Two border colours: `outline` for controls a person operates
      // (checkboxes, inputs, chips, switches, outline buttons; 3:1 or more on
      // every surface) and `outlineVariant` for containers and dividers.
      outline: MitlistColors.borderControl,
      outlineVariant: MitlistColors.borderSoft,
      shadow: MitlistColors.neutral950,
      scrim: MitlistColors.scrimLight,
      inverseSurface: MitlistColors.neutral950,
      onInverseSurface: MitlistColors.surfaceSoft,
      inversePrimary: p.s100,
      surfaceTint: primary,
    );

    if (highContrast) {
      return _build(
        _strong(colorScheme).copyWith(
          tertiary: MitlistColors.success900,
          error: MitlistColors.error900,
        ),
        _inInk(MitlistTypography.lightTextThemeWith(bold: boldText),
            colorScheme.onSurface),
        tones: MitlistTones(
          primaryText: p.s900,
          warningText: MitlistColors.warning900,
        ),
        raised: MitlistColors.surfacePrimary,
        hint: colorScheme.onSurfaceVariant,
      );
    }
    return _build(
      colorScheme,
      MitlistTypography.lightTextThemeWith(bold: boldText),
      tones: MitlistTones(
        primaryText: p.s700,
        warningText: MitlistColors.warning700,
      ),
      raised: MitlistColors.surfacePrimary,
      hint: MitlistColors.textTertiary,
    );
  }

  /// The dark theme with [accent] as its primary ramp.
  static ThemeData darkWith(MitlistAccent accent,
      {bool boldText = false, bool highContrast = false}) {
    final p = accent.palette;
    final colorScheme = ColorScheme(
      brightness: Brightness.dark,
      primary: p.s400,
      onPrimary: _labelOn(p.s400),
      primaryContainer: p.s900,
      onPrimaryContainer: p.s100,
      primaryFixed: p.s200,
      onPrimaryFixed: MitlistColors.neutral950,
      secondary: MitlistColors.neutral300,
      onSecondary: MitlistColors.neutral950,
      secondaryContainer: MitlistColors.neutral800,
      onSecondaryContainer: MitlistColors.surfaceSoft,
      tertiary: MitlistColors.success500,
      onTertiary: MitlistColors.neutral950,
      tertiaryContainer: MitlistColors.success950,
      onTertiaryContainer: MitlistColors.success100,
      error: MitlistColors.error400,
      onError: MitlistColors.neutral950,
      errorContainer: MitlistColors.error900,
      onErrorContainer: MitlistColors.error50,
      surface: MitlistColors.neutral950,
      onSurface: MitlistColors.surfaceSoft,
      // See the light scheme: keeps quiet panels distinct from the base
      // surface instead of falling back to it.
      surfaceContainerLow: MitlistColors.neutral900,
      surfaceContainerHighest: MitlistColors.neutral900,
      onSurfaceVariant: MitlistColors.neutral300,
      outline: MitlistColors.borderControlDark,
      outlineVariant: MitlistColors.borderSoftDark,
      shadow: MitlistColors.neutral950,
      scrim: MitlistColors.scrimDark,
      inverseSurface: MitlistColors.surfaceSoft,
      onInverseSurface: MitlistColors.neutral950,
      inversePrimary: p.s700,
      surfaceTint: p.s400,
    );

    if (highContrast) {
      return _build(
        _strong(colorScheme),
        _inInk(MitlistTypography.darkTextThemeWith(bold: boldText),
            colorScheme.onSurface),
        tones: MitlistTones(
          primaryText: p.s100,
          warningText: MitlistColors.warning400,
        ),
        raised: MitlistColors.neutral900,
        hint: colorScheme.onSurfaceVariant,
      );
    }
    return _build(
      colorScheme,
      MitlistTypography.darkTextThemeWith(bold: boldText),
      tones: MitlistTones(
        primaryText: p.s400,
        warningText: MitlistColors.warning400,
      ),
      raised: MitlistColors.neutral900,
      hint: MitlistColors.neutral400,
    );
  }

  /// Quiet text as dark as the rest, and lines that are plain to see.
  static ColorScheme _strong(ColorScheme cs) => cs.copyWith(
        onSurfaceVariant: cs.onSurface,
        outline: cs.onSurface,
        outlineVariant: cs.onSurfaceVariant,
      );

  static TextTheme _inInk(TextTheme text, Color ink) =>
      text.apply(bodyColor: ink, displayColor: ink);

  /// The first shade in [shades] that carries a 4.5:1 label in ink or white.
  static Color _readableFill(List<Color> shades) {
    for (final shade in shades) {
      if (_contrast(_labelOn(shade), shade) >= 4.5) return shade;
    }
    return shades.last;
  }

  /// Ink or white, whichever reads better on [fill].
  static Color _labelOn(Color fill) {
    const ink = MitlistColors.neutral950;
    const white = MitlistColors.textOnPrimary;
    return _contrast(ink, fill) >= _contrast(white, fill) ? ink : white;
  }

  static double _contrast(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    return la > lb ? (la + 0.05) / (lb + 0.05) : (lb + 0.05) / (la + 0.05);
  }

  /// The component themes, read from the scheme so light and dark cannot
  /// drift apart. [raised] fills cards, sheets, dialogs and fields.
  static ThemeData _build(
    ColorScheme cs,
    TextTheme textTheme, {
    required MitlistTones tones,
    required Color raised,
    required Color hint,
  }) {
    final control = BorderSide(color: cs.outline);
    final hairline = BorderSide(color: cs.outlineVariant);
    // The heavy border is reserved for primary buttons and one highlight card
    // per screen.
    final heavy = BorderSide(color: cs.onSurface, width: 2);
    const square = RoundedRectangleBorder(borderRadius: BorderRadius.zero);

    OutlineInputBorder field(Color color, double width) => OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: BorderSide(color: color, width: width),
        );

    return ThemeData(
      useMaterial3: true,
      pageTransitionsTheme: mitlistPageTransitions,
      brightness: cs.brightness,
      colorScheme: cs,
      textTheme: textTheme,
      extensions: [tones],
      scaffoldBackgroundColor: cs.surface,
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: cs.surface,
        foregroundColor: cs.onSurface,
        titleTextStyle: textTheme.titleLarge,
        shape: Border(bottom: hairline),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: raised,
        selectedItemColor: tones.primaryText,
        unselectedItemColor: textTheme.labelSmall?.color,
        type: BottomNavigationBarType.fixed,
        elevation: 0,
        selectedLabelStyle: textTheme.labelSmall,
        unselectedLabelStyle: textTheme.labelSmall,
      ),
      cardTheme: CardThemeData(
        color: raised,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
          side: hairline,
        ),
        margin: EdgeInsets.zero,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: cs.primary,
          foregroundColor: cs.onPrimary,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          minimumSize: const Size(0, 44),
          shape: square,
          side: heavy,
          textStyle: textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: tones.primaryText,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          minimumSize: const Size(0, 44),
          shape: square,
          side: control,
          backgroundColor: raised,
          textStyle: textTheme.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: tones.primaryText,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          minimumSize: const Size(0, 44),
          shape: square,
          textStyle: textTheme.labelLarge,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: raised,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        border: field(cs.outline, 1),
        enabledBorder: field(cs.outline, 1),
        focusedBorder: field(cs.primary, 2),
        errorBorder: field(cs.error, 1),
        focusedErrorBorder: field(cs.error, 2),
        labelStyle: textTheme.labelMedium,
        hintStyle: textTheme.bodyMedium?.copyWith(color: hint),
        errorStyle: textTheme.bodySmall?.copyWith(
          color: cs.error,
          fontWeight: FontWeight.w600,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: raised,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
          side: hairline,
        ),
        titleTextStyle: textTheme.titleLarge,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: raised,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
          side: hairline,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: cs.outlineVariant,
        thickness: 1,
        space: 0,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: cs.inverseSurface,
        contentTextStyle:
            textTheme.bodyMedium?.copyWith(color: cs.onInverseSurface),
        shape: square,
        behavior: SnackBarBehavior.floating,
      ),
      // Chips and toggles are the rounded things; containers stay square.
      chipTheme: ChipThemeData(
        backgroundColor: raised,
        selectedColor: cs.onSurface,
        secondarySelectedColor: cs.onSurface,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
        labelStyle: textTheme.labelMedium?.copyWith(color: cs.onSurface),
        secondaryLabelStyle: textTheme.labelMedium?.copyWith(color: cs.surface),
        shape: StadiumBorder(side: control),
        side: control,
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return cs.primary;
          return raised;
        }),
        checkColor: WidgetStatePropertyAll(cs.onPrimary),
        side: BorderSide(color: cs.outline, width: 2),
        shape: square,
      ),
      switchTheme: SwitchThemeData(
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return cs.primary;
          return cs.outline;
        }),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: cs.primary,
        foregroundColor: cs.onPrimary,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
          side: heavy,
        ),
        extendedPadding:
            const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      ),
    );
  }
}

/// Colours the Material [ColorScheme] has no role for.
@immutable
class MitlistTones extends ThemeExtension<MitlistTones> {
  const MitlistTones({required this.primaryText, required this.warningText});

  /// The accent as text or an icon on a surface: 4.5:1 or more. The fill
  /// shade, `primary`, is too light for small text in light mode.
  final Color primaryText;

  /// Amber as text or an icon on a surface ("okay", "down on last week"):
  /// 4.5:1 or more. Success has the scheme's own, `tertiary`.
  final Color warningText;

  /// The tones of the nearest theme. A bare [ThemeData] (a test harness, a
  /// preview) has none; the scheme's primary and the mode's amber stand in.
  static MitlistTones of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<MitlistTones>() ??
        MitlistTones(
          primaryText: theme.colorScheme.primary,
          warningText: theme.brightness == Brightness.dark
              ? MitlistColors.warning400
              : MitlistColors.warning700,
        );
  }

  @override
  MitlistTones copyWith({Color? primaryText, Color? warningText}) =>
      MitlistTones(
        primaryText: primaryText ?? this.primaryText,
        warningText: warningText ?? this.warningText,
      );

  @override
  MitlistTones lerp(MitlistTones? other, double t) {
    if (other == null) return this;
    return MitlistTones(
      primaryText: Color.lerp(primaryText, other.primaryText, t)!,
      warningText: Color.lerp(warningText, other.warningText, t)!,
    );
  }
}
