import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Arrow keys, Home and End in every popup menu. Flutter leaves them out in a
/// browser, where only Tab went from one item to the next.
class MenuArrowKeys extends StatelessWidget {
  const MenuArrowKeys({super.key, required this.child});

  final Widget child;

  static bool _inMenu(FocusNode node) {
    var found = false;
    node.context?.visitAncestorElements((element) {
      found = element.widget is PopupMenuEntry;
      return !found;
    });
    return found;
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final down = key == LogicalKeyboardKey.arrowDown;
    final first = key == LogicalKeyboardKey.home;
    if (!down &&
        !first &&
        key != LogicalKeyboardKey.arrowUp &&
        key != LogicalKeyboardKey.end) {
      return KeyEventResult.ignored;
    }
    final focus = FocusManager.instance.primaryFocus;
    final scope = focus is FocusScopeNode ? focus : focus?.enclosingScope;
    if (focus == null || scope == null) return KeyEventResult.ignored;
    final items = [
      for (final node in scope.traversalDescendants)
        if (_inMenu(node)) node,
    ];
    if (items.isEmpty || (focus != scope && !items.contains(focus))) {
      return KeyEventResult.ignored;
    }
    items.sort((a, b) => a.rect.top.compareTo(b.rect.top));
    final at = items.indexOf(focus);
    final to = switch (key) {
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => items.length - 1,
      _ when at < 0 => down ? 0 : items.length - 1,
      _ => (at + (down ? 1 : -1)) % items.length,
    };
    items[to].requestFocus();
    if (items[to].context case final context?) {
      Scrollable.ensureVisible(
        context,
        alignmentPolicy: down
            ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
            : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        includeSemantics: false,
        onKeyEvent: _onKey,
        child: child,
      );
}
