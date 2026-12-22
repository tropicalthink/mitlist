import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The keys a page answers wherever the focus is on it: Escape puts away
/// what is open in the page itself (a line being edited), Ctrl+Z (Cmd+Z on
/// Apple) takes back, Ctrl+Shift+Z or Ctrl+Y does again. Only for the page on
/// top, only when nothing nearer took the key, and never undo in a text
/// field, whose own typing it is there.
class PageKeys extends StatefulWidget {
  const PageKeys({
    super.key,
    this.onEscape,
    this.onUndo,
    this.onRedo,
    required this.child,
  });

  /// Null when there is nothing to put away.
  final VoidCallback? onEscape;
  final VoidCallback? onUndo;
  final VoidCallback? onRedo;
  final Widget child;

  @override
  State<PageKeys> createState() => _PageKeysState();
}

class _PageKeysState extends State<PageKeys> {
  @override
  void initState() {
    super.initState();
    FocusManager.instance.addLateKeyEventHandler(_onKey);
  }

  @override
  void dispose() {
    FocusManager.instance.removeLateKeyEventHandler(_onKey);
    super.dispose();
  }

  static bool get _typing {
    final context = FocusManager.instance.primaryFocus?.context;
    return context != null &&
        (context.widget is EditableText ||
            context.findAncestorWidgetOfExactType<EditableText>() != null);
  }

  KeyEventResult _onKey(KeyEvent event) {
    final run = event is KeyDownEvent ? _action(event.logicalKey) : null;
    if (run == null || !(ModalRoute.of(context)?.isCurrent ?? true)) {
      return KeyEventResult.ignored;
    }
    run();
    return KeyEventResult.handled;
  }

  VoidCallback? _action(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.escape) return widget.onEscape;
    final keys = HardwareKeyboard.instance;
    final apple = defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.iOS;
    if (!(apple ? keys.isMetaPressed : keys.isControlPressed) || _typing) {
      return null;
    }
    if (key == LogicalKeyboardKey.keyZ) {
      return keys.isShiftPressed ? widget.onRedo : widget.onUndo;
    }
    return key == LogicalKeyboardKey.keyY && !apple ? widget.onRedo : null;
  }

  @override
  Widget build(BuildContext context) => Focus(
        // Asked before the app's own shortcuts: there a text field takes
        // Escape and the Scaffold round it lets it drop. The late handler is
        // for when the focus is on nothing in the page.
        canRequestFocus: false,
        skipTraversal: true,
        includeSemantics: false,
        onKeyEvent: (_, event) => _onKey(event),
        child: widget.child,
      );
}
