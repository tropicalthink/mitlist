import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import '../theme/spacing.dart';

/// Something to press that is not a button to look at (a row, a chip, a
/// picture, a swatch), with everything that comes with being one: a single
/// screen reader node with one name, a role and its state; a stop on the way
/// with Tab; Enter and Space; and for a long press the menu key or
/// Shift+F10. Use it instead of a [GestureDetector] with an `onTap`, which
/// only a finger or a mouse can work.
///
/// [label] replaces what [child] says, so nothing is read out twice; leave it
/// out when the child's own words name it. The focus ring is the app's
/// (`FocusRing`).
class AppTap extends StatelessWidget {
  const AppTap({
    super.key,
    required this.onTap,
    required this.child,
    this.label,
    this.hint,
    this.tooltip,
    this.button = true,
    this.selected,
    this.checked,
    this.toggled,
    this.expanded,
    this.onLongPress,
    this.longPressHint,
    this.onRemove,
    this.removeLabel,
    this.onTapDown,
    this.onTapUp,
    this.onTapCancel,
    this.onHover,
    this.focusNode,
    this.ink = false,
    this.inkRadius,
    this.behavior = HitTestBehavior.opaque,
  });

  /// Null leaves it in place and says it is off.
  final VoidCallback? onTap;
  final Widget child;
  final String? label;
  final String? hint;

  /// Shown on hover and long press; never said, since [label] or the child
  /// already names the control.
  final String? tooltip;
  final bool button;
  final bool? selected;
  final bool? checked;

  /// The row is a switch, on or off.
  final bool? toggled;
  final bool? expanded;
  final VoidCallback? onLongPress;

  /// What a long press does ("edit"), for screen readers.
  final String? longPressHint;

  /// What a swipe does, for whoever cannot swipe: the Delete key and a
  /// screen reader's action, called [removeLabel] ("Delete" when null).
  final VoidCallback? onRemove;
  final String? removeLabel;
  final GestureTapDownCallback? onTapDown;
  final GestureTapUpCallback? onTapUp;
  final GestureTapCancelCallback? onTapCancel;
  final ValueChanged<bool>? onHover;
  final FocusNode? focusNode;

  /// A press ripples as an [InkWell] does; needs a [Material] above.
  final bool ink;
  final BorderRadius? inkRadius;
  final HitTestBehavior behavior;

  static const _holdKeys = <ShortcutActivator, Intent>{
    SingleActivator(LogicalKeyboardKey.contextMenu): HoldIntent(),
    SingleActivator(LogicalKeyboardKey.f10, shift: true): HoldIntent(),
  };
  static const _removeKeys = <ShortcutActivator, Intent>{
    SingleActivator(LogicalKeyboardKey.delete): RemoveIntent(),
    // The key a Mac calls Delete.
    SingleActivator(LogicalKeyboardKey.backspace): RemoveIntent(),
  };

  static Map<ShortcutActivator, Intent>? _keys({
    required bool holds,
    required bool removes,
  }) =>
      holds || removes
          ? {if (holds) ..._holdKeys, if (removes) ..._removeKeys}
          : null;

  static Map<CustomSemanticsAction, VoidCallback> _removeAction(
          BuildContext context, VoidCallback? remove, String? label) =>
      remove == null
          ? const {}
          : {
              CustomSemanticsAction(
                label: label ??
                    AppLocalizations.of(context)?.commonDelete ??
                    'Delete',
              ): remove,
            };

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final content = label == null ? child : ExcludeSemantics(child: child);
    Widget result = FocusableActionDetector(
      enabled: enabled,
      focusNode: focusNode,
      mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onShowHoverHighlight: onHover,
      shortcuts: _keys(holds: onLongPress != null, removes: onRemove != null),
      actions: {
        RemoveIntent: CallbackAction<RemoveIntent>(
          onInvoke: (_) => onRemove?.call(),
        ),
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) => onTap?.call(),
        ),
        // Enter in a browser.
        ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
          onInvoke: (_) => onTap?.call(),
        ),
        HoldIntent: CallbackAction<HoldIntent>(
          onInvoke: (_) => onLongPress?.call(),
        ),
      },
      child: ink
          ? InkWell(
              canRequestFocus: false,
              excludeFromSemantics: true,
              borderRadius: inkRadius,
              onTapDown: enabled ? onTapDown : null,
              onTapUp: enabled ? onTapUp : null,
              onTapCancel: enabled ? onTapCancel : null,
              onTap: onTap,
              onLongPress: onLongPress,
              child: content,
            )
          : GestureDetector(
              behavior: behavior,
              // The tap is on the node below, beside its name and role.
              excludeFromSemantics: true,
              onTapDown: enabled ? onTapDown : null,
              onTapUp: enabled ? onTapUp : null,
              onTapCancel: enabled ? onTapCancel : null,
              onTap: onTap,
              onLongPress: onLongPress,
              child: content,
            ),
    );
    if (tooltip case final tooltip? when tooltip.isNotEmpty) {
      result = Tooltip(
        message: tooltip,
        excludeFromSemantics: true,
        child: result,
      );
    }
    final node = Semantics(
      container: true,
      button: button && checked == null && toggled == null,
      enabled: enabled,
      selected: selected,
      checked: checked,
      toggled: toggled,
      expanded: expanded,
      label: label,
      hint: hint,
      onTap: onTap,
      onLongPress: onLongPress,
      onLongPressHint: onLongPress == null ? null : longPressHint,
      customSemanticsActions: onRemove == null
          ? null
          : _removeAction(context, onRemove, removeLabel),
      child: result,
    );
    // Named by its own words: all of them on the one node.
    return label == null ? MergeSemantics(child: node) : node;
  }
}

/// A row or card that is pressed as a whole and holds controls of its own (a
/// checkbox, a photo, a menu). For a screen reader the row's words are the
/// button ([TapWords], which must be somewhere in [child]) and the controls
/// stand beside it, not inside: a browser reads nothing inside a button, so a
/// tick box in a pressable row could not be reached there.
class AppTapAround extends StatefulWidget {
  const AppTapAround({
    super.key,
    required this.onTap,
    required this.child,
    this.onLongPress,
    this.longPressHint,
    this.onRemove,
    this.removeLabel,
    this.ink = false,
    this.onTapDown,
    this.onTapUp,
    this.onTapCancel,
    this.onHover,
  });

  /// Null: not pressable now (a line being edited); its words are only words.
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// What a long press does ("edit"), for screen readers.
  final String? longPressHint;

  /// As in [AppTap].
  final VoidCallback? onRemove;
  final String? removeLabel;

  /// A press ripples as an [InkWell] does; needs a [Material] above.
  final bool ink;
  final GestureTapDownCallback? onTapDown;
  final GestureTapUpCallback? onTapUp;
  final GestureTapCancelCallback? onTapCancel;
  final ValueChanged<bool>? onHover;
  final Widget child;

  @override
  State<AppTapAround> createState() => _AppTapAroundState();
}

class _AppTapAroundState extends State<AppTapAround> {
  final _focus = FocusNode(debugLabel: 'AppTapAround');
  bool _focused = false;

  /// Pressed with a key: when the press turned the row into something to
  /// type in and that is done, the focus comes back here, not to the top.
  bool _comesBack = false;

  @override
  void didUpdateWidget(AppTapAround old) {
    super.didUpdateWidget(old);
    if (!_comesBack || old.onTap != null || widget.onTap == null) return;
    _comesBack = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final focus = FocusManager.instance.primaryFocus;
      if (mounted && (focus == null || focus is FocusScopeNode)) {
        _focus.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _tap() => widget.onTap?.call();
  void _hold() => widget.onLongPress?.call();
  void _remove() => widget.onRemove?.call();

  // Only for the row itself: a key pressed on a control inside is its own.
  Object? _press(Intent _) {
    if (_focus.hasPrimaryFocus) {
      _comesBack = true;
      _tap();
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final content = _TapScope(
      enabled: enabled,
      focused: _focused,
      holds: widget.onLongPress != null,
      holdHint: widget.longPressHint,
      removes: widget.onRemove != null,
      removeLabel: widget.removeLabel,
      state: this,
      child: widget.child,
    );
    return FocusableActionDetector(
      enabled: enabled,
      focusNode: _focus,
      // Said by the words, not by a node round the whole row.
      includeFocusSemantics: false,
      mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onShowHoverHighlight: widget.onHover,
      onFocusChange: (_) {
        if (_focused != _focus.hasPrimaryFocus) {
          setState(() => _focused = _focus.hasPrimaryFocus);
        }
      },
      shortcuts: AppTap._keys(
        holds: widget.onLongPress != null,
        removes: widget.onRemove != null,
      ),
      actions: {
        RemoveIntent: CallbackAction<RemoveIntent>(onInvoke: (_) {
          if (_focus.hasPrimaryFocus) widget.onRemove?.call();
          return null;
        }),
        ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: _press),
        ButtonActivateIntent:
            CallbackAction<ButtonActivateIntent>(onInvoke: _press),
        HoldIntent: CallbackAction<HoldIntent>(onInvoke: (_) {
          if (_focus.hasPrimaryFocus) _hold();
          return null;
        }),
      },
      child: widget.ink
          ? InkWell(
              canRequestFocus: false,
              excludeFromSemantics: true,
              onTap: widget.onTap,
              onLongPress: widget.onLongPress,
              child: content,
            )
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTapDown: enabled ? widget.onTapDown : null,
              onTapUp: enabled ? widget.onTapUp : null,
              onTapCancel: enabled ? widget.onTapCancel : null,
              onTap: widget.onTap,
              onLongPress: widget.onLongPress,
              child: content,
            ),
    );
  }
}

class _TapScope extends InheritedWidget {
  const _TapScope({
    required this.enabled,
    required this.focused,
    required this.holds,
    required this.holdHint,
    required this.removes,
    required this.removeLabel,
    required this.state,
    required super.child,
  });

  final bool enabled;
  final bool focused;
  final bool holds;
  final String? holdHint;
  final bool removes;
  final String? removeLabel;
  final _AppTapAroundState state;

  @override
  bool updateShouldNotify(_TapScope old) =>
      old.enabled != enabled ||
      old.focused != focused ||
      old.holds != holds ||
      old.holdHint != holdHint ||
      old.removes != removes ||
      old.removeLabel != removeLabel ||
      old.state != state;
}

/// The words of an [AppTapAround]: what a screen reader presses to press the
/// row. [label] replaces them when they do not say everything (an icon that
/// means something, a colour).
class TapWords extends StatelessWidget {
  const TapWords({
    super.key,
    required this.child,
    this.label,
    this.hint,
    this.selected,
    this.checked,
    this.actions,
  });

  final Widget child;

  final String? label;
  final String? hint;
  final bool? selected;

  /// The row is a tick box, not a button.
  final bool? checked;

  /// What a swipe or a drag of the row does ("Delete", "Move up").
  final Map<CustomSemanticsAction, VoidCallback>? actions;

  @override
  Widget build(BuildContext context) {
    final row = context.dependOnInheritedWidgetOfExactType<_TapScope>();
    final on = row != null && row.enabled;
    final said = Semantics(
      container: true,
      button: on && checked == null ? true : null,
      selected: selected,
      checked: checked,
      focusable: on ? true : null,
      focused: on ? row.focused : null,
      onFocus: on ? row.state._focus.requestFocus : null,
      label: label,
      hint: hint,
      onTap: on ? row.state._tap : null,
      onLongPress: on && row.holds ? row.state._hold : null,
      onLongPressHint: on && row.holds ? row.holdHint : null,
      customSemanticsActions: {
        ...?actions,
        if (row != null && row.removes)
          ...AppTap._removeAction(context, row.state._remove, row.removeLabel),
      },
      child: label == null ? child : ExcludeSemantics(child: child),
    );
    return _Reach(child: said);
  }
}

/// One screen reader node over [child], at least as tall as a finger needs,
/// reaching into the row's own padding: the layout stays as it is.
class _Reach extends SingleChildRenderObjectWidget {
  const _Reach({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderReach();
}

class _RenderReach extends RenderProxyBox {
  @override
  Rect get semanticBounds {
    final short = MitlistSpacing.space11 - size.height;
    final own = Offset.zero & size;
    return short <= 0
        ? own
        : Rect.fromLTRB(
            own.left, own.top - short / 2, own.right, own.bottom + short / 2);
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..isSemanticBoundary = true
      ..isMergingSemanticsOfDescendants = true;
  }
}

/// The Delete key on a row that a swipe removes.
class RemoveIntent extends Intent {
  const RemoveIntent();
}

/// The keyboard's long press: the menu key or Shift+F10.
class HoldIntent extends Intent {
  const HoldIntent();
}
