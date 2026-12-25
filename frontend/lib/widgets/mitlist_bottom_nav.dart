import 'package:flutter/material.dart';

import '../theme/animations.dart';
import '../theme/colors.dart';
import '../theme/spacing.dart';
import '../theme/theme.dart';
import '../theme/typography.dart';
import '../utils/haptics.dart';
import 'app_icon.dart';
import 'focus_ring.dart';
import 'odometer.dart';
import 'reading_width.dart';

/// One destination in [MitlistBottomNav].
class MitlistNavItem {
  const MitlistNavItem({
    required this.iconName,
    required this.label,
    this.badgeCount = 0,
  });

  /// Semantic icon name resolved by [AppIcon].
  final String iconName;

  final String label;

  /// Pending-work count. Zero hides the badge.
  final int badgeCount;
}

/// The app's bottom navigation.
///
/// The selection is a rounded pale slab of the accent that *slides* to the tab you
/// picked, so the thing that tells you where you are is continuous rather
/// than teleporting between tints. Like a chip, the slab is rounded; the bar
/// itself is a plain surface under a hairline.
///
/// Respects [MediaQueryData.disableAnimations]: the slab jumps and badges
/// snap.
class MitlistBottomNav extends StatefulWidget {
  const MitlistBottomNav({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onTap,
    this.animate = true,
  });

  final List<MitlistNavItem> items;
  final int currentIndex;

  /// False while the shell is still restoring the tab the user left on. The
  /// slab has to be sitting there when the app appears, not slide into place
  /// while the user watches: a product loads into a task, it doesn't perform.
  final bool animate;

  /// Fires for every tab, including the one already selected — the caller
  /// decides whether that means "switch branch" or "pop to root".
  final ValueChanged<int> onTap;

  /// Height of the bar's content, above the bottom safe area.
  static const double contentHeight = 56;

  /// Inset between a cell's edge and the selection slab.
  static const double _slabInset = MitlistSpacing.space1;

  /// Room on each side of a label inside its cell.
  static const double _labelPadding = MitlistSpacing.space1;

  @override
  State<MitlistBottomNav> createState() => _MitlistBottomNavState();
}

class _MitlistBottomNavState extends State<MitlistBottomNav> {
  int? _focusedIndex;

  void _handleTap(int index) {
    // A tab is a choice among options: the selection tick, as the platform
    // tab bars give, not an impact.
    Haptics.selection();
    widget.onTap(index);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final disableAnimations =
        MediaQuery.of(context).disableAnimations || !widget.animate;

    // Pale, not the solid accent: the label on it is small and should be the
    // easiest in the bar to read (13:1; on the solid orange it was 6.4:1),
    // and the solid fill is for a screen's one main button.
    final slabColor = colorScheme.primaryFixed;
    final onSlabColor = colorScheme.onPrimaryFixed;

    final barColor =
        isDark ? MitlistColors.neutral900 : MitlistColors.surfacePrimary;

    // One weight for every label. The slab and the ink/muted colour carry the
    // selected state; changing weight mid-slide would reflow the text while
    // it moves, and a nav bar that twitches is worse than one that doesn't
    // shout.
    final labelStyle = theme.textTheme.labelSmall!.copyWith(
      fontWeight: FontWeight.w600,
    );
    final restColor =
        isDark ? MitlistColors.neutral400 : MitlistColors.textTertiary;

    // Let the bar grow with the user's text scale instead of clipping labels,
    // but stop it from eating the screen at the extreme end of the range.
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6);
    final labelExtent =
        scaler.scale(labelStyle.fontSize ?? 11) * (labelStyle.height ?? 1.45);
    final textDirection = Directionality.of(context);

    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: barColor,
          border: Border(top: BorderSide(color: colorScheme.outlineVariant)),
        ),
        // Scaffold does not wrap bottomNavigationBar in a Material, and the
        // cells' InkWells need one for focus and gesture plumbing. Transparent
        // so the DecoratedBox above stays the visible surface.
        child: Material(
          type: MaterialType.transparency,
          child: SafeArea(
            top: false,
            // Under the page, which keeps to the same width on a desktop.
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: ReadingWidth.max),
                child: LayoutBuilder(builder: (context, outer) {
                  final count = widget.items.length;
                  // When even one label would end in "…" at this size, every tab
                  // drops its label and shows a larger icon, as iOS tab bars do
                  // at accessibility sizes. A long press shows the name and a
                  // screen reader still reads it. A row of half-words is worse
                  // than a row of clear icons.
                  final showLabels = _labelsFit(
                    labelStyle,
                    scaler,
                    textDirection,
                    outer.maxWidth / count - MitlistBottomNav._labelPadding * 2,
                  );
                  final barHeight = MitlistBottomNav.contentHeight +
                      (showLabels
                          ? (labelExtent - 16).clamp(0.0, double.infinity)
                          : 0.0);
                  return SizedBox(
                    height: barHeight,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final cellWidth = constraints.maxWidth / count;
                        final isRtl =
                            Directionality.of(context) == TextDirection.rtl;
                        // Keyboard focus is drawn in the control colour of the mode.
                        final focusColor = colorScheme.outline;

                        const inset = MitlistBottomNav._slabInset;
                        final slabWidth = cellWidth - inset * 2;
                        final slabHeight = barHeight - inset * 2;

                        Widget row(Color contentColor, {required bool live}) {
                          return Row(
                            children: [
                              for (var i = 0; i < count; i++)
                                Expanded(
                                  child: _NavCell(
                                    item: widget.items[i],
                                    contentColor: contentColor,
                                    focused: _focusedIndex == i,
                                    selected: i == widget.currentIndex,
                                    disableAnimations: disableAnimations,
                                    labelStyle: labelStyle,
                                    labelScaler: scaler,
                                    showLabel: showLabels,
                                    outlineColor: focusColor,
                                    onTap: live ? () => _handleTap(i) : null,
                                    onFocusChanged: live
                                        ? (has) => setState(
                                              () => _focusedIndex =
                                                  has ? i : null,
                                            )
                                        : null,
                                  ),
                                ),
                            ],
                          );
                        }

                        // Made once: while the slab slides only the slab and
                        // the edge of the ink move, and the cells stay as
                        // they are.
                        final restRow = row(restColor, live: true);
                        final inkRow = row(onSlabColor, live: false);

                        return TweenAnimationBuilder<double>(
                          tween: Tween<double>(
                              end: widget.currentIndex.toDouble()),
                          duration: disableAnimations
                              ? Duration.zero
                              : MitlistAnimations.navSlab,
                          curve: MitlistAnimations.easeEnter,
                          builder: (context, position, _) {
                            final slabSlot =
                                isRtl ? (count - 1) - position : position;
                            final slabRect = Rect.fromLTWH(
                              slabSlot * cellWidth + inset,
                              inset,
                              slabWidth,
                              slabHeight,
                            );

                            return Stack(
                              children: [
                                Positioned.fromRect(
                                  rect: slabRect,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: slabColor,
                                      borderRadius: BorderRadius.circular(
                                          MitlistTheme.radiusFull),
                                    ),
                                  ),
                                ),
                                restRow,
                                // The same row again in ink, clipped to the slab.
                                // Lerping a label's colour as the slab arrives leaves
                                // it a mid-tone on orange for the length of the slide,
                                // which is exactly when it can't be read. Clipping
                                // instead means the colour boundary IS the slab edge:
                                // a label the slab is halfway across is ink where the
                                // orange is and muted where it isn't, legible in both
                                // halves, for every frame of the travel.
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child: ExcludeSemantics(
                                      child: ClipRect(
                                        clipper: _RectClipper(slabRect),
                                        child: inkRow,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        );
                      },
                    ),
                  );
                }),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Whether every label fits its cell on one line at [scaler].
  bool _labelsFit(
    TextStyle style,
    TextScaler scaler,
    TextDirection direction,
    double maxWidth,
  ) {
    for (final item in widget.items) {
      final painter = TextPainter(
        text: TextSpan(text: item.label, style: style),
        textScaler: scaler,
        textDirection: direction,
        maxLines: 1,
      )..layout();
      final fits = painter.width <= maxWidth;
      painter.dispose();
      if (!fits) return false;
    }
    return true;
  }
}

class _NavCell extends StatelessWidget {
  const _NavCell({
    required this.item,
    required this.contentColor,
    required this.focused,
    required this.selected,
    required this.disableAnimations,
    required this.labelStyle,
    required this.labelScaler,
    required this.showLabel,
    required this.outlineColor,
    required this.onTap,
    required this.onFocusChanged,
  });

  final MitlistNavItem item;
  final Color contentColor;
  final bool focused;
  final bool selected;
  final bool disableAnimations;
  final TextStyle labelStyle;

  /// The bar's capped text scale: the label is drawn at the size the bar
  /// measured, not the raw system scale.
  final TextScaler labelScaler;

  /// False when the labels do not fit: icon only, larger.
  final bool showLabel;
  final Color outlineColor;

  /// Null for the clipped ink copy, which is decoration only.
  final VoidCallback? onTap;
  final ValueChanged<bool>? onFocusChanged;

  @override
  Widget build(BuildContext context) {
    final style = labelStyle.copyWith(color: contentColor);

    final content = Container(
      alignment: Alignment.center,
      // Keyboard focus needs to read against both the bar and the slab, so it
      // is drawn on the cell rather than inside it.
      foregroundDecoration: focused
          ? BoxDecoration(border: Border.all(color: outlineColor, width: 2))
          : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _NavIcon(
            iconName: item.iconName,
            color: contentColor,
            badgeCount: item.badgeCount,
            disableAnimations: disableAnimations,
            size: showLabel ? 22 : 28,
          ),
          if (showLabel) ...[
            const SizedBox(height: MitlistSpacing.space0_5),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: MitlistBottomNav._labelPadding,
              ),
              child: Text(
                item.label,
                style: style,
                textScaler: labelScaler,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ],
      ),
    );

    // The clipped ink copy is decoration: no gestures, no focus node, no
    // second semantics node for the same tab.
    if (onTap == null) return content;

    // Merged, not excluded: the tab has to announce as ONE node carrying the
    // label from here and the tap action and focusability from the InkWell.
    // Excluding the subtree instead would silence the action and leave a
    // button a screen reader cannot activate.
    return OwnFocusRing(
        child: MergeSemantics(
      child: Semantics(
        button: true,
        enabled: true,
        selected: selected,
        label: item.badgeCount > 0
            ? '${item.label}, ${item.badgeCount}'
            : item.label,
        // InkWell rather than a bare GestureDetector: it carries the focus
        // node and Enter/Space activation that Material's BottomNavigationBar
        // gave for free, which a raw detector would quietly drop. Its ink
        // effects are all off — this system presses, it does not ripple.
        child: InkWell(
          onTap: onTap,

          onFocusChange: onFocusChanged,
          splashFactory: NoSplash.splashFactory,
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          // The icon and label are already spoken by the label above.
          child: ExcludeSemantics(
            child: showLabel
                ? content
                : Tooltip(
                    message: item.label,
                    excludeFromSemantics: true,
                    child: content,
                  ),
          ),
        ),
      ),
    ));
  }
}

/// Clips to an absolute rectangle in the bar's own coordinate space.
class _RectClipper extends CustomClipper<Rect> {
  const _RectClipper(this.rect);

  final Rect rect;

  @override
  Rect getClip(Size size) => rect;

  @override
  bool shouldReclip(_RectClipper oldClipper) => oldClipper.rect != rect;
}

class _NavIcon extends StatelessWidget {
  const _NavIcon({
    required this.iconName,
    required this.color,
    required this.badgeCount,
    required this.disableAnimations,
    required this.size,
  });

  final String iconName;
  final Color? color;
  final int badgeCount;
  final bool disableAnimations;
  final double size;

  @override
  Widget build(BuildContext context) {
    final icon = AppIcon(name: iconName, size: size, color: color);
    if (badgeCount <= 0) return icon;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        icon,
        Positioned(
          top: -MitlistSpacing.space2,
          right: -MitlistSpacing.space2,
          child: _NavBadge(
            count: badgeCount,
            disableAnimations: disableAnimations,
          ),
        ),
      ],
    );
  }
}

/// A count whose digits roll rather than pop so a count going 2 → 3 reads as the
/// same badge changing instead of a new badge appearing.
class _NavBadge extends StatelessWidget {
  const _NavBadge({
    required this.count,
    required this.disableAnimations,
  });

  final int count;
  final bool disableAnimations;

  @override
  Widget build(BuildContext context) {
    // Fully specified on purpose. MitlistOdometer measures a digit with the
    // style it is handed but renders through Text, which merges the ambient
    // DefaultTextStyle — any field left open (family, letter spacing) makes
    // the measured wheel wider than the glyph and the digits drift apart.
    // Tabular figures settle it for good: every figure has the same advance.
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6);
    final style = TextStyle(
      fontFamily: MitlistTypography.bodyFamily,
      fontFeatures: const [FontFeature.tabularFigures()],
      fontSize: scaler.scale(10),
      height: 1.2,
      letterSpacing: 0,
      fontWeight: FontWeight.w700,
      color: MitlistColors.textOnError,
    );

    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 16),
      child: DecoratedBox(
        decoration: BoxDecoration(
          // error600, not error500: white on error500 is 3.77:1, below AA.
          color: MitlistColors.error600,
          borderRadius: BorderRadius.circular(MitlistTheme.radiusFull),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: MitlistSpacing.space1 / 2,
            vertical: 1,
          ),
          // The size above is already scaled, so the subtree must not scale it
          // a second time — that would render glyphs larger than the wheels
          // the odometer measured and clip them.
          child: MediaQuery.withNoTextScaling(
            child: Center(
              widthFactor: 1,
              child: count > 99
                  ? Text('99+', style: style)
                  : MitlistOdometer(
                      value: count,
                      textStyle: style,
                      duration: disableAnimations
                          ? Duration.zero
                          : MitlistAnimations.medium,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
