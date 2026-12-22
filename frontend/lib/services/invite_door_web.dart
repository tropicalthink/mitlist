import 'dart:js_interop';

import 'invite_door_page.dart';

@JS('mitlistInvite')
external _Page? get _page;

extension type _Page._(JSObject _) implements JSObject {
  external String get code;
  external bool get open;
  external void listen(JSFunction callback);
  external void failed(String message);
  external void leave();
}

InvitePage? openInvitePage() {
  final page = _page;
  return page == null ? null : _InvitePage(page);
}

class _InvitePage implements InvitePage {
  _InvitePage(this._page);

  final _Page _page;

  @override
  String get code => _page.code;

  @override
  bool get open => _page.open;

  @override
  void listen(void Function(InviteAction action, String name) act) =>
      _page.listen(((JSString action, JSString name) =>
          act(InviteAction.values.byName(action.toDart), name.toDart)).toJS);

  @override
  void failed(String message) => _page.failed(message);

  @override
  void leave() => _page.leave();
}
