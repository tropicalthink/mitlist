/// The code that lets someone go on as themselves on another device: eight
/// characters without the ones people mix up (I, L, O, 0, 1), written in two
/// halves. An invite's codes are four letters or far longer, so one field and
/// one link (`/join/CODE`) take either kind.
library;

final _handoverCode =
    RegExp(r'^([A-HJKMNP-Z2-9]{4})[- ]?([A-HJKMNP-Z2-9]{4})$');

/// [text] as such a code ("K7PM-3XQD"), or null when it is something else.
String? handoverCodeOf(String text) {
  final match = _handoverCode.firstMatch(text.trim().toUpperCase());
  return match == null ? null : '${match.group(1)}-${match.group(2)}';
}

/// Whether [path] is the link of one (`/join/K7PM-3XQD`).
bool isHandoverPath(String path) {
  const join = '/join/';
  if (!path.startsWith(join)) return false;
  final code = path.substring(join.length).split(RegExp('[/?#]')).first;
  return handoverCodeOf(Uri.decodeComponent(code)) != null;
}
