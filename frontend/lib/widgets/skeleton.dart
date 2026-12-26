import 'package:flutter/material.dart';
import '../theme/animations.dart';
import '../theme/spacing.dart';
import '../theme/theme.dart';

enum AppSkeletonRadius { none, sm }

class AppSkeleton extends StatefulWidget {
  final double width;
  final double height;
  final AppSkeletonRadius borderRadius;

  const AppSkeleton({
    super.key,
    required this.width,
    required this.height,
    this.borderRadius = AppSkeletonRadius.none,
  });

  @override
  State<AppSkeleton> createState() => _AppSkeletonState();
}

class _AppSkeletonState extends State<AppSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: MitlistAnimations.skeleton,
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double get _radius {
    switch (widget.borderRadius) {
      case AppSkeletonRadius.none:
        return MitlistTheme.radiusNone;
      case AppSkeletonRadius.sm:
        return MitlistTheme.radiusSm;
    }
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.of(context).disableAnimations;
    final colorScheme = Theme.of(context).colorScheme;
    final base = colorScheme.surfaceContainerHighest;
    final highlight = colorScheme.surfaceContainerHigh;

    Widget box(Color color) {
      return Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.all(Radius.circular(_radius)),
        ),
      );
    }

    // Nothing at first, then in over the last part of [skeletonReveal]: a
    // load the device answers at once never blinks a placeholder.
    double shown() {
      final since = _controller.lastElapsedDuration ?? Duration.zero;
      final t = since.inMicroseconds /
          MitlistAnimations.skeletonReveal.inMicroseconds;
      return disableAnimations
          ? (t < 1 ? 0 : 1)
          : ((t - 0.6) / 0.4).clamp(0.0, 1.0);
    }

    // Use a lightweight pulse instead of a shader-based shimmer to avoid
    // "draggy" motion and reduce paint cost when many skeletons are on-screen.
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          // 0..1..0 triangle wave feels more "breathing" than constant sweep.
          final t = disableAnimations ? 0.0 : _controller.value;
          final pulse = 1.0 - (t - 0.5).abs() * 2.0;
          final color = Color.lerp(base, highlight, pulse * 0.85)!;
          return box(color.withValues(alpha: color.a * shown()));
        },
      ),
    );
  }
}

/// A row that is still on its way: two lines, behind something [leading]
/// wide (nothing at 0).
class RowSkeleton extends StatelessWidget {
  const RowSkeleton({super.key, this.leading = MitlistSpacing.space5});

  final double leading;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.sm),
        child: Row(
          children: [
            if (leading > 0) ...[
              ClipOval(child: AppSkeleton(width: leading, height: leading)),
              const SizedBox(width: MitlistSpacing.space3),
            ],
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppSkeleton(width: 180, height: 16),
                  SizedBox(height: MitlistSpacing.sm),
                  AppSkeleton(width: 100, height: 12),
                ],
              ),
            ),
          ],
        ),
      );
}

/// A page of rows that are still on their way: the one design for a list
/// that loads. It scrolls, so pulling to refresh works on it.
class RowsSkeleton extends StatelessWidget {
  const RowsSkeleton({
    super.key,
    this.count = 6,
    this.leading = MitlistSpacing.space5,
    this.padding = const EdgeInsets.all(MitlistSpacing.md),
  });

  final int count;
  final double leading;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: padding,
        children: [
          for (var i = 0; i < count; i++) RowSkeleton(leading: leading),
        ],
      );
}
