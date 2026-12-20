/// Who made each tick, as far as this device knows (plan 072, law 1: a
/// ticked line keeps its maker's ink).
///
/// Filled from the server's `checked_by` on every fetch of a list's items
/// and on each live `list:item_updated`, and from this device's own ticks.
/// Kept in memory only: a list opened offline after a restart draws ticks
/// whose maker it has not heard yet in the plain ink until the list's next
/// refresh. An older server sends no `checked_by`: its ticks stay plain.
class InkMakers {
  InkMakers._();

  static final InkMakers instance = InkMakers._();

  final Map<String, String> _byItem = {};

  /// The most makers kept (a few big lists).
  static const int _limit = 5000;

  String? of(String itemId) => _byItem[itemId];

  /// [userId] ticked [itemId]; null forgets it (an untick).
  void note(String itemId, String? userId) {
    if (userId == null || userId.isEmpty) {
      _byItem.remove(itemId);
      return;
    }
    if (_byItem.length >= _limit && !_byItem.containsKey(itemId)) {
      _byItem.remove(_byItem.keys.first);
    }
    _byItem[itemId] = userId;
  }

  /// The item [from] is now [to] (its create synced).
  void moved(String from, String to) {
    final maker = _byItem.remove(from);
    if (maker != null) _byItem[to] = maker;
  }

  void clear() => _byItem.clear();
}
