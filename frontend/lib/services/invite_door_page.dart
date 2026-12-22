/// The HTML invite page (web/invite_page.js) as the app sees it. Null outside
/// a browser and on every address but an invite's.
abstract interface class InvitePage {
  String get code;

  /// It is on screen, over the app.
  bool get open;

  /// Calls [act] with what the person pressed and the name they typed, at
  /// once if they were quicker than the app.
  void listen(void Function(InviteAction action, String name) act);

  /// Gives the page back to the person, with [message] under the name field.
  void failed(String message);

  /// Takes the page away; the app is behind it.
  void leave();
}

enum InviteAction { join, signin, google, apple }
