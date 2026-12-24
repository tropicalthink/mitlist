import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import 'screen_reader_page_stub.dart'
    if (dart.library.js_interop) 'screen_reader_page_web.dart';

/// Keeps typing heard in a browser with a screen reader.
///
/// Flutter's web engine chooses how it listens to fields once per page, when
/// the first one is used. A screen reader user turns the semantics on while the
/// page runs, and where a field had the focus before (the add line of a first
/// visit has it from the start), the page shows what is typed from then on and
/// the app never gets it, in any field. The page then loads again, once, with
/// the semantics on before any field is there; the tab remembers it.
class ScreenReaderPage {
  ScreenReaderPage({
    bool? startsForScreenReader,
    bool Function() reload = reloadForScreenReader,
  })  : _starts = startsForScreenReader ?? pageStartsForScreenReader,
        _reload = reload;

  final bool _starts;
  final bool Function() _reload;
  bool _fieldUsed = false;
  SemanticsHandle? _semantics;

  /// Before the first frame.
  void start() {
    if (_starts) {
      _semantics = SemanticsBinding.instance.ensureSemantics();
      return;
    }
    if (SemanticsBinding.instance.semanticsEnabled) return;
    FocusManager.instance.addListener(_noteField);
    SemanticsBinding.instance.addSemanticsEnabledListener(_semanticsChanged);
  }

  void stop() {
    _semantics?.dispose();
    _semantics = null;
    FocusManager.instance.removeListener(_noteField);
    SemanticsBinding.instance.removeSemanticsEnabledListener(_semanticsChanged);
  }

  void _noteField() {
    if (_fieldUsed) return;
    _fieldUsed = FocusManager.instance.primaryFocus?.context
            ?.findAncestorStateOfType<EditableTextState>() !=
        null;
  }

  void _semanticsChanged() {
    if (!SemanticsBinding.instance.semanticsEnabled) return;
    stop();
    if (_fieldUsed) _reload();
  }
}
