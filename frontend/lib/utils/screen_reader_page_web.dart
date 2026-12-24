import 'package:web/web.dart' as web;

const _key = 'mitlist_screen_reader';

/// Whether this tab was reloaded for a screen reader ([reloadForScreenReader]).
bool get pageStartsForScreenReader {
  try {
    return web.window.sessionStorage.getItem(_key) == '1';
  } catch (_) {
    return false;
  }
}

/// Loads the page again with the semantics on from the start. False, and no
/// reload, where the browser keeps nothing: it would come back the same.
bool reloadForScreenReader() {
  try {
    web.window.sessionStorage.setItem(_key, '1');
  } catch (_) {
    return false;
  }
  web.window.location.reload();
  return true;
}
