import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../l10n/app_localizations.dart';
import '../theme/animations.dart';
import '../theme/spacing.dart';
import '../theme/theme.dart';
import '../theme/typography.dart';
import '../utils/keeps_typing.dart';
import 'app_tap.dart';

enum AppInputVariant { default$, soft, ghost }

enum AppInputSize { sm, md, lg }

class AppInput extends StatefulWidget {
  final AppInputVariant variant;
  final AppInputSize size;
  final String? label;
  final String? hint;

  /// The field's name for a screen reader where no [label] stands over it
  /// and [hint] is an example. Without either, [hint] names it, also once
  /// something is typed over it.
  final String? semanticLabel;
  final String? helperText;
  final String? errorText;
  final bool success;
  final Widget? prefixIcon;
  final Widget? suffixIcon;
  final bool obscureText;

  /// False for a code or an address, which a keyboard must not "correct".
  final bool autocorrect;
  final bool clearable;
  final bool enabled;
  final int? maxLength;
  final List<TextInputFormatter>? inputFormatters;
  final bool showCharCount;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onEditingComplete;
  final Iterable<String>? autofillHints;
  final int? minLines;
  final int? maxLines;

  /// Return keeps the focus here, for typing one thing after another.
  final bool keepsFocus;

  const AppInput({
    super.key,
    this.variant = AppInputVariant.default$,
    this.size = AppInputSize.md,
    this.label,
    this.hint,
    this.semanticLabel,
    this.helperText,
    this.errorText,
    this.success = false,
    this.prefixIcon,
    this.suffixIcon,
    this.obscureText = false,
    this.autocorrect = true,
    this.clearable = false,
    this.enabled = true,
    this.maxLength,
    this.inputFormatters,
    this.showCharCount = false,
    this.controller,
    this.focusNode,
    this.keyboardType,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
    this.onEditingComplete,
    this.autofillHints,
    this.minLines,
    this.maxLines,
    this.keepsFocus = false,
  });

  @override
  State<AppInput> createState() => _AppInputState();
}

class _AppInputState extends State<AppInput>
    with SingleTickerProviderStateMixin {
  late TextEditingController _controller;
  late FocusNode _focusNode;
  late bool _ownsController;
  late bool _ownsFocusNode;
  late final AnimationController _shakeController;
  Animation<Offset>? _shakeAnimation;

  bool _focused = false;
  bool _obscure = false;
  bool _wasError = false;

  static const double _iconSize = 20.0;
  static const double _borderWidth = 1.0;
  static const double _focusedBorderWidth = 2.0;

  bool get _hasError =>
      widget.errorText != null && widget.errorText!.isNotEmpty;

  bool get _showCharCount =>
      widget.maxLength != null && widget.showCharCount && widget.maxLength! > 0;

  bool get _showClear =>
      widget.clearable && _controller.text.isNotEmpty && widget.enabled;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? TextEditingController();
    _ownsController = widget.controller == null;
    _focusNode = widget.focusNode ?? FocusNode();
    _ownsFocusNode = widget.focusNode == null;
    _obscure = widget.obscureText;

    _shakeController = AnimationController(
      duration: MitlistAnimations.medium,
      vsync: this,
    );

    _shakeAnimation = TweenSequence<Offset>([
      TweenSequenceItem(
        tween: Tween(begin: Offset.zero, end: const Offset(-4, 0)),
        weight: 1,
      ),
      TweenSequenceItem(
        tween: Tween(begin: const Offset(-4, 0), end: const Offset(4, 0)),
        weight: 1,
      ),
      TweenSequenceItem(
        tween: Tween(begin: const Offset(4, 0), end: const Offset(-3, 0)),
        weight: 1,
      ),
      TweenSequenceItem(
        tween: Tween(begin: const Offset(-3, 0), end: const Offset(3, 0)),
        weight: 1,
      ),
      TweenSequenceItem(
        tween: Tween(begin: const Offset(3, 0), end: Offset.zero),
        weight: 1,
      ),
    ]).animate(
      CurvedAnimation(parent: _shakeController, curve: Curves.easeInOut),
    );

    _focusNode.addListener(_handleFocusChange);
    _controller.addListener(_handleTextChange);

    _wasError = _hasError;
    if (_hasError) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _triggerShake();
      });
    }
  }

  @override
  void didUpdateWidget(covariant AppInput oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.controller != oldWidget.controller) {
      _controller.removeListener(_handleTextChange);
      if (_ownsController) {
        _controller.dispose();
      }
      _controller = widget.controller ?? TextEditingController();
      _ownsController = widget.controller == null;
      _controller.addListener(_handleTextChange);
    }

    if (widget.focusNode != oldWidget.focusNode) {
      _focusNode.removeListener(_handleFocusChange);
      if (_ownsFocusNode) {
        _focusNode.dispose();
      }
      _focusNode = widget.focusNode ?? FocusNode();
      _ownsFocusNode = widget.focusNode == null;
      _focusNode.addListener(_handleFocusChange);
      _focused = _focusNode.hasFocus;
    }

    final hasErrorNow = _hasError;
    if (hasErrorNow && !_wasError) {
      _triggerShake();
    }
    _wasError = hasErrorNow;
  }

  void _triggerShake() {
    if (!mounted) return;
    final disableAnimations = MediaQuery.of(context).disableAnimations;
    if (!disableAnimations) {
      _shakeController.forward(from: 0);
    }
  }

  void _handleFocusChange() {
    if (_focusNode.hasFocus != _focused) {
      setState(() {
        _focused = _focusNode.hasFocus;
      });
    }
  }

  void _handleTextChange() {
    if (widget.clearable || widget.showCharCount) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_handleFocusChange);
    _controller.removeListener(_handleTextChange);
    _shakeController.dispose();

    if (_ownsFocusNode) {
      _focusNode.dispose();
    }
    if (_ownsController) {
      _controller.dispose();
    }

    super.dispose();
  }

  double get _height {
    final height = switch (widget.size) {
      AppInputSize.sm => MitlistSpacing.space9,
      AppInputSize.md => MitlistSpacing.space11,
      AppInputSize.lg => MitlistSpacing.space12 + MitlistSpacing.space1,
    };
    // Larger text needs a taller box, or its letters are cut off.
    final style = Theme.of(context).textTheme.bodyMedium;
    final line = (style?.fontSize ?? 14) * (style?.height ?? 1.4);
    final grown = MediaQuery.textScalerOf(context).scale(line) - line;
    return grown > 0 ? height + grown : height;
  }

  EdgeInsets get _contentPadding {
    final horizontal = switch (widget.size) {
      AppInputSize.sm => MitlistSpacing.space3,
      AppInputSize.md => MitlistSpacing.space4,
      AppInputSize.lg => MitlistSpacing.space5,
    };
    final vertical = switch (widget.size) {
      AppInputSize.sm => MitlistSpacing.sm,
      AppInputSize.md => MitlistSpacing.space3,
      AppInputSize.lg => MitlistSpacing.space4,
    };
    return EdgeInsets.symmetric(horizontal: horizontal, vertical: vertical);
  }

  void _toggleObscure() {
    setState(() {
      _obscure = !_obscure;
    });
  }

  void _clear() {
    _controller.clear();
    // TextField.onChanged only fires for user edits, not programmatic ones,
    // so owners listening via onChanged would keep the stale value.
    widget.onChanged?.call('');
  }

  Widget? _buildSuffixIcon() {
    final List<Widget> suffixes = [];
    final colorScheme = Theme.of(context).colorScheme;
    final icons = colorScheme.onSurface;

    if (_showClear) {
      suffixes.add(
        _SuffixAction(
          onTap: _clear,
          tooltip: AppLocalizations.of(context)?.commonClear,
          child: Icon(
            Icons.close,
            size: _iconSize,
            color: icons,
          ),
        ),
      );
    }

    if (widget.obscureText) {
      final l10n = AppLocalizations.of(context);
      suffixes.add(
        _SuffixAction(
          onTap: _toggleObscure,
          tooltip: l10n == null
              ? null
              : (_obscure ? l10n.authShowPassword : l10n.authHidePassword),
          child: Icon(
            _obscure
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
            size: _iconSize,
            color: icons,
          ),
        ),
      );
    }

    if (widget.suffixIcon != null) {
      suffixes.add(
        _SuffixAction(
          child: IconTheme(
            data: IconThemeData(
              size: _iconSize,
              color: icons,
            ),
            child: widget.suffixIcon!,
          ),
        ),
      );
    }

    if (suffixes.isEmpty) return null;
    if (suffixes.length == 1) return suffixes.first;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: suffixes,
    );
  }

  Widget _buildCharCount() {
    final length = _controller.text.length;
    final max = widget.maxLength!;
    final ratio = length / max;
    final colorScheme = Theme.of(context).colorScheme;

    Color color = colorScheme.onSurfaceVariant;
    if (ratio > 1.0) {
      color = colorScheme.error;
    } else if (ratio > 0.8) {
      color = colorScheme.onSurface;
    }

    return Text(
      '$length/$max',
      style: MitlistTypography.figure(color: color),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    final labelStyle = textTheme.labelMedium?.copyWith(
      color: _hasError ? colorScheme.error : null,
    );

    Color backgroundColor;
    if (!widget.enabled) {
      backgroundColor = colorScheme.surfaceContainerHighest;
    } else if (_hasError) {
      backgroundColor = colorScheme.errorContainer;
    } else if (widget.success) {
      backgroundColor = colorScheme.tertiaryContainer;
    } else {
      backgroundColor = switch (widget.variant) {
        AppInputVariant.default$ => colorScheme.surface,
        AppInputVariant.soft => colorScheme.surfaceContainerLow,
        AppInputVariant.ghost => Colors.transparent,
      };
    }

    Color borderColor;
    if (!widget.enabled) {
      borderColor = colorScheme.outline;
    } else if (_hasError) {
      borderColor = colorScheme.error;
    } else if (widget.success) {
      borderColor = colorScheme.tertiary;
    } else if (_focused) {
      borderColor = colorScheme.primary;
    } else {
      borderColor = colorScheme.outline;
    }

    Color textColor =
        widget.enabled ? colorScheme.onSurface : colorScheme.onSurfaceVariant;

    Color hintColor = colorScheme.onSurfaceVariant;

    return AnimatedBuilder(
      animation: _shakeController,
      builder: (context, child) {
        return Transform.translate(
          offset: _shakeAnimation?.value ?? Offset.zero,
          child: child,
        );
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.label != null) ...[
            ExcludeSemantics(
              child: Text(
                widget.label!,
                style: labelStyle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(height: MitlistSpacing.sm),
          ],
          ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: _height,
              maxHeight: widget.minLines != null || widget.maxLines != null
                  ? double.infinity
                  : _height,
            ),
            child: FieldName(
              name: widget.semanticLabel ?? widget.label,
              hint: widget.hint,
              controller: _controller,
              child: TextField(
                controller: _controller,
                focusNode: _focusNode,
                obscureText: _obscure,
                autocorrect: widget.autocorrect,
                enableSuggestions: widget.autocorrect,
                enabled: widget.enabled,
                keyboardType: widget.keyboardType,
                textInputAction: widget.keepsFocus
                    ? keepsTyping(
                        widget.textInputAction ?? TextInputAction.done)
                    : widget.textInputAction,
                maxLength: widget.maxLength,
                inputFormatters: widget.inputFormatters,
                minLines: widget.minLines,
                maxLines: (widget.minLines != null || widget.maxLines != null)
                    ? widget.maxLines
                    : 1,
                onChanged: widget.onChanged,
                onSubmitted: widget.onSubmitted,
                onEditingComplete: widget.onEditingComplete ??
                    (widget.keepsFocus ? () {} : null),
                autofillHints: widget.autofillHints,
                style: textTheme.bodyMedium?.copyWith(
                  color: textColor,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: backgroundColor,
                  border: OutlineInputBorder(
                    borderRadius:
                        BorderRadius.circular(MitlistTheme.radiusNone),
                    borderSide: BorderSide(
                      color: borderColor,
                      width: _borderWidth,
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius:
                        BorderRadius.circular(MitlistTheme.radiusNone),
                    borderSide: BorderSide(
                      color: borderColor,
                      width: _borderWidth,
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius:
                        BorderRadius.circular(MitlistTheme.radiusNone),
                    borderSide: BorderSide(
                      color: _hasError
                          ? colorScheme.error
                          : widget.success
                              ? colorScheme.tertiary
                              : colorScheme.primary,
                      width: _focusedBorderWidth,
                    ),
                  ),
                  disabledBorder: OutlineInputBorder(
                    borderRadius:
                        BorderRadius.circular(MitlistTheme.radiusNone),
                    borderSide: BorderSide(
                      color: colorScheme.outlineVariant,
                      width: _borderWidth,
                    ),
                  ),
                  errorBorder: OutlineInputBorder(
                    borderRadius:
                        BorderRadius.circular(MitlistTheme.radiusNone),
                    borderSide: BorderSide(
                      color: colorScheme.error,
                      width: _borderWidth,
                    ),
                  ),
                  focusedErrorBorder: OutlineInputBorder(
                    borderRadius:
                        BorderRadius.circular(MitlistTheme.radiusNone),
                    borderSide: BorderSide(
                      color: colorScheme.error,
                      width: _focusedBorderWidth,
                    ),
                  ),
                  contentPadding: _contentPadding,
                  prefixIcon: widget.prefixIcon != null
                      ? Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: MitlistSpacing.sm,
                          ),
                          child: SizedBox(
                            width: _iconSize,
                            height: _iconSize,
                            child: Center(
                              child: IconTheme(
                                data: IconThemeData(
                                  size: _iconSize,
                                  color: colorScheme.onSurface,
                                ),
                                child: widget.prefixIcon!,
                              ),
                            ),
                          ),
                        )
                      : null,
                  prefixIconConstraints: const BoxConstraints(
                    minWidth: 36,
                    minHeight: 36,
                  ),
                  suffixIcon: _buildSuffixIcon(),
                  suffixIconConstraints: const BoxConstraints(
                    minWidth: 44,
                    minHeight: 44,
                  ),
                  hintText: widget.hint,
                  hintStyle: textTheme.bodyMedium?.copyWith(
                    color: hintColor,
                  ),
                  counterText: '',
                ),
              ),
            ),
          ),
          if (widget.helperText != null ||
              widget.errorText != null ||
              _showCharCount) ...[
            const SizedBox(height: MitlistSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: widget.errorText != null || widget.helperText != null
                      // What is wrong is said when it shows.
                      ? Semantics(
                          container: true,
                          liveRegion: _hasError,
                          child: Text(
                            widget.errorText ?? widget.helperText ?? '',
                            style: textTheme.bodySmall?.copyWith(
                              color: _hasError
                                  ? colorScheme.error
                                  : colorScheme.onSurfaceVariant,
                              fontWeight: _hasError ? FontWeight.w700 : null,
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                if (_showCharCount) _buildCharCount(),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _SuffixAction extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final String? tooltip;

  const _SuffixAction({required this.child, this.onTap, this.tooltip});

  @override
  Widget build(BuildContext context) {
    final box = SizedBox(
      width: 44,
      height: 44,
      child: Center(child: child),
    );
    if (onTap == null) return box;
    return AppTap(onTap: onTap, label: tooltip, tooltip: tooltip, child: box);
  }
}

/// Names a [TextField] for a screen reader, once: by [name], else by its
/// [hint], which the field says itself only while it is empty.
class FieldName extends StatelessWidget {
  const FieldName({
    super.key,
    this.name,
    this.hint,
    required this.controller,
    required this.child,
  });

  final String? name;
  final String? hint;
  final TextEditingController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller,
        builder: (context, child) => Semantics(
          // Empty words, never none: with none this is no node of its own, and
          // the first letter would swap the field's node for another. In a
          // browser with a screen reader on that is a new, empty text field.
          label: name ?? (controller.text.isEmpty ? '' : hint),
          child: child,
        ),
        child: child,
      );
}
