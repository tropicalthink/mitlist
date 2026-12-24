import 'loaded_prefs.dart';

/// The server's id of lists made on this device, by the temporary id they
/// were made under, kept over a restart: a page's address can still hold the
/// old one (a reload, the browser's back, a bookmark), and it names nothing
/// once the list has synced.
abstract final class SyncedListIds {
  static const prefKey = 'synced_list_ids';
  static const _kept = 30;

  /// Nothing before `main` has read the saved settings, which no list syncs
  /// ahead of.
  static void remember(String from, String to) {
    final prefs = loadedPrefs;
    if (prefs == null) return;
    final all = [
      ...?prefs.getStringList(prefKey)?.where((e) => !e.startsWith('$from=')),
      '$from=$to',
    ];
    prefs.setStringList(
        prefKey, all.length > _kept ? all.sublist(all.length - _kept) : all);
  }

  static String? find(String from) {
    for (final entry
        in loadedPrefs?.getStringList(prefKey) ?? const <String>[]) {
      if (entry.startsWith('$from=')) return entry.substring(from.length + 1);
    }
    return null;
  }
}
