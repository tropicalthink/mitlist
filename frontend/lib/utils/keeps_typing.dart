import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart' show SemanticsBinding;
import 'package:flutter/services.dart' show TextInputAction;

/// Set by tests to act as a browser with a screen reader on.
@visibleForTesting
bool? debugReconnectLosesTyping;

/// The return key's action for a field that stays focused after it, so the
/// next thing can be typed straight away (add an item, an ingredient, a
/// supply).
///
/// After "done" Flutter closes the field's text connection and opens it
/// again. In a browser with a screen reader on, the reopened one hears
/// nothing: the next words show in the page but never reach the app. An
/// action that does not end the input keeps the connection. Such a field
/// also passes an empty `onEditingComplete`, which keeps the focus.
TextInputAction keepsTyping([TextInputAction usual = TextInputAction.done]) {
  return _reconnectLosesTyping ? TextInputAction.none : usual;
}

bool get _reconnectLosesTyping =>
    debugReconnectLosesTyping ??
    (kIsWeb && SemanticsBinding.instance.semanticsEnabled);

/// Whether a field that moves to another page while someone types in it (the
/// first launch's add line, as the real list takes over) loses their words:
/// in a browser with a screen reader on it is a new element in the page there,
/// which has neither the focus nor the app's ear. The move then waits until
/// they are done with the field.
bool get movedFieldLosesTyping => _reconnectLosesTyping;
