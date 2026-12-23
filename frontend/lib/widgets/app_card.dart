import 'package:flutter/material.dart';
import '../theme/animations.dart';
import '../theme/spacing.dart';
import '../theme/theme.dart';
import 'app_tap.dart';

enum AppCardVariant { elevated, outlined, filled, soft }

enum AppCardTint { neutral, primary, success, warning, error }

enum AppCardPadding { none, sm, md, lg, xl }

class AppCard extends StatefulWidget {
  const AppCard({
    super.key,
    this.variant = AppCardVariant.elevated,
    this.tint = AppCardTint.neutral,
    this.padding = AppCardPadding.md,
    this.interactive = false,
    this.animated = false,
    this.onTap,
    this.onLongPress,
    this.backgroundColor,
    this.child,
    this.semanticLabel,
    this.selected,
    this.highlight = false,
    this.holdsControls = false,
    this.longPressHint,
  });

  final AppCardVariant variant;
  final AppCardTint tint;
  final AppCardPadding padding;
  final bool interactive;
  final bool animated;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Overrides the variant/tint background (e.g. a seeded [ListTileAccent]
  /// pastel) while keeping the border, shadow and press physics.
  final Color? backgroundColor;
  final Widget? child;

  /// Says what the card is instead of its own words, which are otherwise read
  /// out as its name.
  final String? semanticLabel;

  /// The card holds buttons of its own: its words go in a [TapWords], which
  /// is what a screen reader presses.
  final bool holdsControls;

  /// What a long press does, for screen readers.
  final String? longPressHint;

  /// An interactive card that is one of a set of choices: whether it is the
  /// chosen one, which screen readers say in the reader's language.
  final bool? selected;

  /// The one card a screen leads with: a heavy 2px ink border instead of the
  /// soft hairline. At most one per screen.
  final bool highlight;

  @override
  State<AppCard> createState() => _AppCardState();
}

class _AppCardState extends State<AppCard> with SingleTickerProviderStateMixin {
  bool _hovered = false;
  bool _pressed = false;
  bool _didAnimate = false;

  AnimationController? _controller;
  Animation<double>? _opacityAnimation;
  Animation<double>? _translateAnimation;

  @override
  void initState() {
    super.initState();
    if (widget.animated) {
      _controller = AnimationController(
        vsync: this,
        duration: MitlistAnimations.medium,
      );
      _opacityAnimation = Tween<double>(begin: 0, end: 1).animate(
        CurvedAnimation(parent: _controller!, curve: MitlistTheme.easeMicro),
      );
      _translateAnimation = Tween<double>(
        begin: MitlistAnimations.cardEnterOffset,
        end: 0,
      ).animate(
        CurvedAnimation(parent: _controller!, curve: MitlistTheme.easeMicro),
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.animated && !_didAnimate && _controller != null) {
      _didAnimate = true;
      final disableAnimations = MediaQuery.of(context).disableAnimations;
      if (disableAnimations) {
        _controller!.value = 1.0;
      } else {
        _controller!.forward();
      }
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Color _backgroundColor(ColorScheme colorScheme) {
    switch (widget.tint) {
      case AppCardTint.neutral:
        switch (widget.variant) {
          case AppCardVariant.elevated:
          case AppCardVariant.outlined:
            return colorScheme.surface;
          case AppCardVariant.filled:
            return colorScheme.surfaceContainerHighest;
          case AppCardVariant.soft:
            return colorScheme.surfaceContainerLow;
        }
      case AppCardTint.primary:
        return colorScheme.primaryContainer;
      case AppCardTint.success:
        return colorScheme.tertiaryContainer;
      case AppCardTint.warning:
        return colorScheme.errorContainer;
      case AppCardTint.error:
        return colorScheme.errorContainer;
    }
  }

  EdgeInsetsGeometry get _padding {
    switch (widget.padding) {
      case AppCardPadding.none:
        return const EdgeInsets.all(MitlistSpacing.space0);
      case AppCardPadding.sm:
        return const EdgeInsets.all(MitlistSpacing.sm);
      case AppCardPadding.md:
        return const EdgeInsets.all(MitlistSpacing.md);
      case AppCardPadding.lg:
        return const EdgeInsets.all(MitlistSpacing.lg);
      case AppCardPadding.xl:
        return const EdgeInsets.all(MitlistSpacing.xl);
    }
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.of(context).disableAnimations;
    final colorScheme = Theme.of(context).colorScheme;

    final fill = widget.backgroundColor ?? _backgroundColor(colorScheme);
    // Hover and press lay a faint ink wash over the fill; nothing moves.
    final wash = _pressed ? 0.08 : (_hovered ? 0.04 : 0.0);

    Widget card = AnimatedContainer(
      duration: disableAnimations ? Duration.zero : MitlistAnimations.micro,
      curve: MitlistTheme.easeMicro,
      decoration: BoxDecoration(
        color: wash == 0
            ? fill
            : Color.alphaBlend(
                colorScheme.onSurface.withValues(alpha: wash), fill),
        border: widget.highlight
            ? Border.all(color: colorScheme.onSurface, width: 2)
            : Border.all(color: colorScheme.outlineVariant),
        borderRadius: BorderRadius.all(
          Radius.circular(MitlistTheme.radiusNone),
        ),
      ),
      child: Padding(
        padding: _padding,
        child: widget.child,
      ),
    );

    if (widget.interactive) {
      void hover(bool on) => setState(() => _hovered = on);
      void down(TapDownDetails _) => setState(() => _pressed = true);
      void up() => setState(() => _pressed = false);
      card = widget.holdsControls
          ? AppTapAround(
              onTap: widget.onTap,
              onLongPress: widget.onLongPress,
              longPressHint: widget.longPressHint,
              onHover: hover,
              onTapDown: down,
              onTapUp: (_) => up(),
              onTapCancel: up,
              child: card,
            )
          : AppTap(
              selected: widget.selected,
              label: widget.semanticLabel,
              onTap: widget.onTap,
              onLongPress: widget.onLongPress,
              longPressHint: widget.longPressHint,
              onHover: hover,
              onTapDown: down,
              onTapUp: (_) => up(),
              onTapCancel: up,
              child: card,
            );
    }

    if (widget.animated && _controller != null) {
      card = AnimatedBuilder(
        animation: _controller!,
        builder: (context, child) {
          return Opacity(
            opacity: _opacityAnimation!.value,
            child: Transform.translate(
              offset: Offset(0, _translateAnimation!.value),
              child: child,
            ),
          );
        },
        child: card,
      );
    }

    return card;
  }
}
