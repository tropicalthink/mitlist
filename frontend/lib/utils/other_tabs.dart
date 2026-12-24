export 'other_tabs_stub.dart'
    if (dart.library.js_interop) 'other_tabs_web.dart';

/// Whether a saved setting that changed in another tab says this browser's
/// session ended, began or went to someone else. Every tab shares the saved
/// session and the local database, so a tab left open would go on showing
/// (and writing as) the person who just left.
///
/// [userKey] holds who is signed in and [ownerKey] whose data is on this
/// device; a new copy of the same person's profile is no change.
bool sessionChangedElsewhere({
  required String? key,
  required String? before,
  required String? after,
  required String userKey,
  required String ownerKey,
}) {
  if (key == userKey) return (before == null) != (after == null);
  if (key == ownerKey) return before != null && before != after;
  return false;
}
