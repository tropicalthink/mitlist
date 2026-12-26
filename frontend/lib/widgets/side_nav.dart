import 'package:flutter/material.dart';

import '../moments/moment_director.dart';
import '../theme/spacing.dart';
import '../theme/theme.dart';
import 'app_icon.dart';
import 'app_tap.dart';
import 'brand/brand_mark.dart';
import 'count_badge.dart';
import 'mitlist_bottom_nav.dart';

/// The tabs on a wide window, down its left side with their names beside
/// them: the bar at the foot of the page is for a thumb, and on a desktop it
/// is the farthest place from what one is doing.
class SideNav extends StatelessWidget {
  const SideNav({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onTap,
  });

  /// The width it takes.
  static const double width = 208;

  /// From this window width on the tabs stand at the side: what is left for
  /// the page is still as wide as a tablet.
  static bool fits(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= 1000;

  final List<MitlistNavItem> items;
  final int currentIndex;

  /// Every tab, the open one too, as [MitlistBottomNav.onTap].
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surface,
          border:
              BorderDirectional(end: BorderSide(color: scheme.outlineVariant)),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: SafeArea(
            right: false,
            child: SizedBox(
              width: width,
              child: ListView(
                padding: const EdgeInsets.symmetric(
                    horizontal: MitlistSpacing.space3),
                children: [
                  // As high as the page's own bar, so both lines meet.
                  const SizedBox(
                    height: kToolbarHeight,
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Padding(
                        padding: EdgeInsetsDirectional.only(
                            start: MitlistSpacing.space3),
                        child: BrandLockup(height: MitlistSpacing.xl),
                      ),
                    ),
                  ),
                  const SizedBox(height: MitlistSpacing.md),
                  for (final (i, item) in items.indexed)
                    _SideTab(
                      item: item,
                      selected: i == currentIndex,
                      onTap: () {
                        MomentDirector.of(context).touch();
                        onTap(i);
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The tabs beside a [SideNav], who ask the window how wide it is: what the
/// side takes is not theirs. The same widget where there is none, so the
/// tabs are kept when the window changes its width.
class BesideSideNav extends StatelessWidget {
  const BesideSideNav({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: SideNav.fits(context)
          ? media.copyWith(
              size: Size(media.size.width - SideNav.width, media.size.height))
          : media,
      child: child,
    );
  }
}

class _SideTab extends StatelessWidget {
  const _SideTab({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final MitlistNavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = selected ? scheme.onPrimaryFixed : scheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: MitlistSpacing.xs),
      child: AppTap(
        ink: true,
        selected: selected,
        label: item.badgeCount > 0
            ? '${item.label}, ${item.badgeCount}'
            : item.label,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: MitlistSpacing.space11),
          padding: const EdgeInsets.symmetric(
              horizontal: MitlistSpacing.space3, vertical: MitlistSpacing.sm),
          decoration: BoxDecoration(
            color: selected ? scheme.primaryFixed : null,
            borderRadius: BorderRadius.circular(MitlistTheme.radiusFull),
          ),
          child: Row(
            children: [
              AppIcon(name: item.iconName, size: 22, color: color),
              const SizedBox(width: MitlistSpacing.space3),
              Expanded(
                child: Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(color: color),
                ),
              ),
              if (item.badgeCount > 0) CountBadge(count: item.badgeCount),
            ],
          ),
        ),
      ),
    );
  }
}
