/// Whether [text] can be an email address: something, an @, something, and
/// no spaces. The server checks the rest; this catches what is plainly none
/// before a request goes out.
bool looksLikeEmail(String text) => _email.hasMatch(text);

final _email = RegExp(r'^[^\s@]+@[^\s@]+$');
