import '../pages/app_part.dart';
import 'cleaning_entries.dart' deferred as cleaning;
import 'cleaning_part.dart';

/// A browser fetches it.
CleaningPart makeCleaningPart() => _Fetched();

class _Fetched implements CleaningPart {
  final _part = AppPart('cleaning', cleaning.loadLibrary);

  @override
  bool get here => _part.loaded;

  @override
  Future<void> bring() => _part.load();

  @override
  void turnOver(List<dynamic> entries, DateTime now) {
    if (here) cleaning.turnCleaningOver(entries, now);
  }

  @override
  bool apply(List<dynamic> entries, String type, Map<String, dynamic> payload,
          DateTime now) =>
      here && cleaning.applyCleaningOp(entries, type, payload, now);

  @override
  Map<String, dynamic>? kept(List<dynamic> entries) =>
      here ? cleaning.keptOfCleaning(entries) : null;
}
