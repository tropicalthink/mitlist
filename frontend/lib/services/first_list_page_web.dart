import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'first_list_page.dart';

@JS('mitlistFirstList')
external _Page? get _page;

@JS('mitlistAnswers')
external _Answers? get _answers;

extension type _Page._(JSObject _) implements JSObject {
  external bool get open;
  external String get state;
  external void listen(JSFunction callback);
  external void ready();
  external void leave(JSFunction done);
}

extension type _Answers._(JSObject _) implements JSObject {
  external String get api;
  external String get providers;
}

FirstListPage? openFirstListPage() {
  final page = _page;
  return page == null || !page.open ? null : _FirstListPage(page);
}

Map<String, dynamic>? pageAnswer(String api) {
  final answers = _answers;
  if (answers == null || answers.api != api) return null;
  return jsonDecode(answers.providers) as Map<String, dynamic>;
}

class _FirstListPage implements FirstListPage {
  _FirstListPage(this._page);

  final _Page _page;

  @override
  FirstListState? get state =>
      _page.open ? FirstListState.read(_page.state) : null;

  @override
  void listen(void Function(FirstListState state) changed) => _page.listen(
      ((JSString state) => changed(FirstListState.read(state.toDart))).toJS);

  @override
  void ready() => _page.ready();

  @override
  Future<void> leave() {
    final gone = Completer<void>();
    _page.leave((() => gone.complete()).toJS);
    return gone.future;
  }
}
