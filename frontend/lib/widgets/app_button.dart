import 'package:flutter/material.dart';
import '../theme/animations.dart';
import '../theme/spacing.dart';
import '../theme/theme.dart';
import 'app_icon.dart';
import 'focus_ring.dart';
import 'spinner.dart';

enum AppButtonVariant { solid, outline, ghost, soft }

enum AppButtonColor { primary, success, warning, error, neutral }

enum AppButtonSize { xs, sm, md, lg, xl }

class AppButton extends StatefulWidget {
  final AppButtonVariant variant;
  final AppButtonColor color;
  final AppButtonSize size;
  final String? text;
  final Widget? icon;
  final Widget? suffixIcon;
  final VoidCallback? onPressed;
  final bool isLoading;
  final bool isSuccess;
  final String? tooltip;
  final String? semanticLabel;

  /// After these the words are cut.
  final int maxLines;

  const AppButton({
    super.key,
    this.variant = AppButtonVariant.solid,
    this.color = AppButtonColor.primary,
    this.size = AppButtonSize.md,
    this.text,
    this.icon,
    this.suffixIcon,
    this.onPressed,
    this.isLoading = false,
    this.isSuccess = false,
    this.tooltip,
    this.semanticLabel,
    this.maxLines = 2,
  });

  @override
  State<AppButton> createState() => _AppButtonState();
}

class _AppButtonState extends State<AppButton> {
  bool _pressed = false;
  bool _focused = false;

  bool get _isDisabled => widget.onPressed == null;

  bool get _isInteractive =>
      widget.onPressed != null && !widget.isLoading && !widget.isSuccess;

  Color _backgroundColor(ColorScheme colorScheme) {
    switch (widget.variant) {
      case AppButtonVariant.solid:
        if (widget.isSuccess) return colorScheme.tertiary;
        switch (widget.color) {
          case AppButtonColor.primary:
            return colorScheme.primary;
          case AppButtonColor.success:
            return colorScheme.tertiary;
          case AppButtonColor.warning:
            return colorScheme.error;
          case AppButtonColor.error:
            return colorScheme.error;
          case AppButtonColor.neutral:
            return colorScheme.surfaceContainerHighest;
        }
      case AppButtonVariant.outline:
        return colorScheme.surface;
      case AppButtonVariant.ghost:
        return Colors.transparent;
      case AppButtonVariant.soft:
        switch (widget.color) {
          case AppButtonColor.primary:
            return colorScheme.primaryContainer;
          case AppButtonColor.success:
            return colorScheme.tertiaryContainer;
          case AppButtonColor.warning:
            return colorScheme.errorContainer;
          case AppButtonColor.error:
            return colorScheme.errorContainer;
          case AppButtonColor.neutral:
            return colorScheme.surfaceContainerHigh;
        }
    }
  }

  Color _foregroundColor(ColorScheme colorScheme, MitlistTones tones) {
    switch (widget.variant) {
      case AppButtonVariant.solid:
        if (widget.isSuccess) return colorScheme.onTertiary;
        switch (widget.color) {
          case AppButtonColor.primary:
            return colorScheme.onPrimary;
          case AppButtonColor.success:
            return colorScheme.onTertiary;
          case AppButtonColor.warning:
          case AppButtonColor.error:
            return colorScheme.onError;
          case AppButtonColor.neutral:
            return colorScheme.onSurface;
        }
      case AppButtonVariant.outline:
      case AppButtonVariant.ghost:
        switch (widget.color) {
          case AppButtonColor.primary:
            return tones.primaryText;
          case AppButtonColor.success:
            return colorScheme.tertiary;
          case AppButtonColor.warning:
            return colorScheme.error;
          case AppButtonColor.error:
            return colorScheme.error;
          case AppButtonColor.neutral:
            return colorScheme.onSurfaceVariant;
        }
      case AppButtonVariant.soft:
        switch (widget.color) {
          case AppButtonColor.primary:
            return colorScheme.onPrimaryContainer;
          case AppButtonColor.success:
            return colorScheme.onTertiaryContainer;
          case AppButtonColor.warning:
            return colorScheme.onErrorContainer;
          case AppButtonColor.error:
            return colorScheme.onErrorContainer;
          case AppButtonColor.neutral:
            return colorScheme.onSurfaceVariant;
        }
    }
  }

  EdgeInsets get _padding {
    switch (widget.size) {
      case AppButtonSize.xs:
        return const EdgeInsets.symmetric(
          horizontal: MitlistSpacing.space2,
          vertical: MitlistSpacing.space1,
        );
      case AppButtonSize.sm:
        return const EdgeInsets.symmetric(
          horizontal: MitlistSpacing.space3,
          vertical: MitlistSpacing.space2,
        );
      case AppButtonSize.md:
        return const EdgeInsets.symmetric(
          horizontal: MitlistSpacing.space4,
          vertical: MitlistSpacing.space2,
        );
      case AppButtonSize.lg:
        return const EdgeInsets.symmetric(
          horizontal: MitlistSpacing.space6,
          vertical: MitlistSpacing.space3,
        );
      case AppButtonSize.xl:
        return const EdgeInsets.symmetric(
          horizontal: MitlistSpacing.space8,
          vertical: MitlistSpacing.space4,
        );
    }
  }

  /// The heavy 2px ink border marks a solid (primary) button; an outline
  /// button gets the 1px control border; soft and ghost buttons have none.
  BoxBorder? _border(ColorScheme colorScheme) {
    switch (widget.variant) {
      case AppButtonVariant.solid:
        return Border.all(color: colorScheme.onSurface, width: 2);
      case AppButtonVariant.outline:
        return Border.all(color: colorScheme.outline);
      case AppButtonVariant.soft:
      case AppButtonVariant.ghost:
        return null;
    }
  }

  /// The spinner stands over the label rather than beside it, so a button
  /// does not grow, and shove its neighbours, while it works.
  bool get _spinsOverLabel =>
      widget.isLoading && widget.icon == null && widget.text != null;

  /// A picture and its words are one ink: an [AppIcon] with no colour of its
  /// own would be drawn in the page's, black beside an orange word.
  Widget _inLabelColour(Widget icon, Color foreground) =>
      icon is AppIcon && icon.color == null
          ? AppIcon(name: icon.name, size: icon.size, color: foreground)
          : icon;

  /// In the label's colour: one ink on the button's ground.
  Widget _spinner(Color foreground) =>
      AppSpinner(size: AppSpinnerSize.sm, color: foreground);

  Widget _buildLeading(Color foreground, Duration duration) {
    Widget current;
    if (widget.isLoading && !_spinsOverLabel) {
      // In the icon's own box.
      current = SizedBox.square(
        key: const ValueKey('loading'),
        dimension: MitlistSpacing.space5,
        child: Center(child: _spinner(foreground)),
      );
    } else if (widget.isSuccess) {
      current = AppIcon(
        key: const ValueKey('success'),
        name: 'check',
        size: MitlistSpacing.space5,
        color: foreground,
      );
    } else if (widget.icon != null) {
      current = IconTheme(
        key: const ValueKey('icon'),
        data: IconThemeData(color: foreground, size: MitlistSpacing.space5),
        child: _inLabelColour(widget.icon!, foreground),
      );
    } else {
      current = const SizedBox.shrink(key: ValueKey('empty'));
    }

    return AnimatedSwitcher(
      duration: duration,
      transitionBuilder: (child, animation) {
        if (child.key == const ValueKey('loading')) {
          return FadeTransition(opacity: animation, child: child);
        }
        if (child.key == const ValueKey('success')) {
          // Gentle settle with a slight overshoot — feels satisfying, not bouncy.
          final curved = CurvedAnimation(
            parent: animation,
            curve: const Cubic(0.34, 1.15, 0.64, 1.0),
          );
          return ScaleTransition(scale: curved, child: child);
        }
        return ScaleTransition(scale: animation, child: child);
      },
      child: current,
    );
  }

  Widget _buildLeadingWithGap(Color foreground, Duration duration) {
    final bool hasVisible = (widget.isLoading && !_spinsOverLabel) ||
        widget.isSuccess ||
        widget.icon != null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildLeading(foreground, duration),
        if (hasVisible && (widget.text != null || widget.suffixIcon != null))
          const SizedBox(width: MitlistSpacing.space2),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // A disabled filled button turns neutral instead of fading its colour:
    // a half-transparent orange reads as a muddy, maybe-pressable peach.
    final quietDisabled = _isDisabled &&
        !widget.isLoading &&
        !widget.isSuccess &&
        (widget.variant == AppButtonVariant.solid ||
            widget.variant == AppButtonVariant.soft);
    final foreground = quietDisabled
        ? colorScheme.onSurfaceVariant
        : _foregroundColor(colorScheme, MitlistTones.of(context));
    // A solid grey block: an empty outline read like a text field, and a
    // tint close to the page made the button look missing.
    final fill = quietDisabled
        ? Color.alphaBlend(
            colorScheme.onSurface.withValues(alpha: 0.08),
            colorScheme.surface,
          )
        : _backgroundColor(colorScheme);
    // A pressed button lays a faint wash of its label colour over its fill.
    final background = _pressed
        ? Color.alphaBlend(foreground.withValues(alpha: 0.12), fill)
        : fill;
    final padding = _padding;
    // Same border width as when it is on (in the fill's colour), so a button
    // that turns on does not grow by two pixels and shove its row.
    final border = quietDisabled
        ? (widget.variant == AppButtonVariant.solid
            ? Border.all(color: fill, width: 2)
            : null)
        : _border(colorScheme);

    final disableAnimations = MediaQuery.of(context).disableAnimations;
    final animationDuration =
        disableAnimations ? Duration.zero : MitlistAnimations.micro;
    // Slower color transition when success fires so the green reads clearly.
    final containerDuration = disableAnimations
        ? Duration.zero
        : widget.isSuccess
            ? MitlistAnimations.medium
            : MitlistAnimations.micro;

    final textStyle =
        Theme.of(context).textTheme.labelLarge!.copyWith(color: foreground);

    // Use a longer switcher duration for the success check entrance.
    final switcherDuration = disableAnimations
        ? Duration.zero
        : widget.isSuccess
            ? MitlistAnimations.medium
            : animationDuration;

    final List<Widget> rowChildren = [
      _buildLeadingWithGap(foreground, switcherDuration),
    ];

    if (widget.text != null) {
      // Flexible so a long label (translations, large system fonts) wraps
      // inside the border instead of spilling past it. Two lines keep the
      // whole label readable; an ellipsis only appears beyond that.
      rowChildren.add(
        Flexible(
          child: Text(
            widget.text!,
            // Named by [AppButton.semanticLabel] when that says more ("Remove
            // Alex" where the row beside it says who).
            semanticsLabel: widget.semanticLabel == null ? null : '',
            style: textStyle,
            textAlign: TextAlign.center,
            maxLines: widget.maxLines,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );
      if (widget.suffixIcon != null) {
        rowChildren.add(const SizedBox(width: MitlistSpacing.space2));
      }
    }

    if (widget.suffixIcon != null) {
      rowChildren.add(
        IconTheme(
          data: IconThemeData(color: foreground, size: MitlistSpacing.space5),
          child: _inLabelColour(widget.suffixIcon!, foreground),
        ),
      );
    }

    Widget button = AnimatedContainer(
      duration: containerDuration,
      curve: MitlistAnimations.easeMove,
      decoration: BoxDecoration(
        color: background,
        border: border,
        borderRadius: BorderRadius.circular(MitlistTheme.radiusNone),
      ),
      // A keyboard focus ring drawn over the button, so focusing it never
      // changes its size.
      foregroundDecoration: _focused
          ? ShapeDecoration(
              // A line of the page's colour inside it, or an orange ring is
              // lost on an orange button.
              shape: Border.all(color: colorScheme.surface, width: 2) +
                  Border.all(
                    color: MitlistTones.of(context).primaryText,
                    width: 3,
                  ),
            )
          : null,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: MitlistSpacing.space11,
          minHeight: MitlistSpacing.space11,
        ),
        child: Padding(
          padding: padding,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Opacity(
                opacity: _spinsOverLabel ? 0 : 1,
                alwaysIncludeSemantics: true,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: rowChildren,
                ),
              ),
              if (_spinsOverLabel) _spinner(foreground),
            ],
          ),
        ),
      ),
    );

    if (_isDisabled && !quietDisabled) {
      button = Opacity(
        opacity: 0.5,
        child: button,
      );
    }

    final bool isIconOnly = widget.text == null;
    final effectiveTooltip =
        widget.tooltip ?? (isIconOnly ? widget.semanticLabel : null);

    // A button to screen readers (with its enabled state) and to keyboards:
    // it takes focus, and Enter or Space press it.
    Widget result = Semantics(
      container: true,
      button: true,
      enabled: _isInteractive,
      label: isIconOnly ? effectiveTooltip : widget.semanticLabel,
      child: FocusableActionDetector(
        // Still where the keyboard is while it works: the focus stays, or it
        // would jump to some other control and not come back.
        enabled: _isInteractive || widget.isLoading || widget.isSuccess,
        mouseCursor: _isInteractive
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onShowFocusHighlight: (value) {
          if (value != _focused) setState(() => _focused = value);
        },
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => _isInteractive ? widget.onPressed?.call() : null,
          ),
          // A browser sends Enter as this one, and Space as the one above.
          ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
            onInvoke: (_) => _isInteractive ? widget.onPressed?.call() : null,
          ),
        },
        child: Listener(
          onPointerDown:
              _isInteractive ? (_) => setState(() => _pressed = true) : null,
          onPointerUp:
              _isInteractive ? (_) => setState(() => _pressed = false) : null,
          onPointerCancel:
              _isInteractive ? (_) => setState(() => _pressed = false) : null,
          child: GestureDetector(
            onTap: _isInteractive ? widget.onPressed : null,
            behavior: HitTestBehavior.translucent,
            // A label of its own says more than the words shown ("Keep").
            child: ExcludeSemantics(
              excluding: !isIconOnly && widget.semanticLabel != null,
              child: button,
            ),
          ),
        ),
      ),
    );

    if (effectiveTooltip != null && effectiveTooltip.isNotEmpty) {
      result = Tooltip(
        message: effectiveTooltip,
        // An icon button's name is this same text, and a worded one is named
        // by its words: said again it is only noise.
        excludeFromSemantics: isIconOnly ||
            widget.semanticLabel != null ||
            effectiveTooltip == widget.text,
        child: result,
      );
    }

    return OwnFocusRing(child: result);
  }
}
