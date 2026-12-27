import 'cleaning_entries.dart';
import 'cleaning_part.dart';

/// Phones and tests have it from the start.
CleaningPart makeCleaningPart() => const _Here();

class _Here implements CleaningPart {
  const _Here();

  @override
  bool get here => true;

  @override
  Future<void> bring() => Future.value();

  @override
  void turnOver(List<dynamic> entries, DateTime now) =>
      turnCleaningOver(entries, now);

  @override
  bool apply(List<dynamic> entries, String type, Map<String, dynamic> payload,
          DateTime now) =>
      applyCleaningOp(entries, type, payload, now);

  @override
  Map<String, dynamic>? kept(List<dynamic> entries) => keptOfCleaning(entries);
}
