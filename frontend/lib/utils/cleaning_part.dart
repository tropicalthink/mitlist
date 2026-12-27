import 'cleaning_part_direct.dart'
    if (dart.library.js_interop) 'cleaning_part_deferred.dart';

/// What a cleaning plan (plans/076) does to the chores a device keeps
/// (`cleaning_entries.dart`). In a browser it is a file of its own, fetched
/// once a household turns out to have a plan or makes one: whoever only opens
/// a link does not download it.
abstract interface class CleaningPart {
  /// Whether it is there; until then nothing below changes anything.
  bool get here;

  /// Fetches it, never inside a database transaction.
  Future<void> bring();

  /// `turnCleaningOver`
  void turnOver(List<dynamic> entries, DateTime now);

  /// `applyCleaningOp`
  bool apply(List<dynamic> entries, String type, Map<String, dynamic> payload,
      DateTime now);

  /// `keptOfCleaning`
  Map<String, dynamic>? kept(List<dynamic> entries);
}

CleaningPart cleaningPart = makeCleaningPart();
