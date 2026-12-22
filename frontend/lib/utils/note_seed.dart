/// The number a pinned note's tilt, place and default colour are picked from.
///
/// It is the phone's own `String.hashCode`, written out: a browser hashes
/// strings differently, so the same note was yellow on one housemate's phone
/// and green in the other's browser.
int noteSeed(String id) => _kept[id] ?? _hash(id);

/// Seeds of notes made on this device, under their server id.
final Map<String, int> _kept = {};

/// A note pinned here keeps its look when its temp id [from] becomes the
/// server's [to]: it would otherwise change its tilt as it syncs.
void keepNoteSeed({required String from, required String to}) =>
    _kept[to] = noteSeed(from);

int _hash(String id) {
  const mask = 0xffffffff;
  var hash = 0;
  for (final unit in id.codeUnits) {
    hash = (hash + unit) & mask;
    hash = (hash + ((hash << 10) & mask)) & mask;
    hash ^= hash >> 6;
  }
  hash = (hash + ((hash << 3) & mask)) & mask;
  hash ^= hash >> 11;
  hash = (hash + ((hash << 15) & mask)) & mask;
  hash &= 0x3fffffff;
  return hash == 0 ? 1 : hash;
}
