import '../models/chore_models.dart';

/// Who did how many chores, in words: "Aylin 6 · You 2". Most first, then by
/// name; people with none are left out. Words, because a coloured strip read
/// as a progress bar that was "full" whenever one person did everything.
String choreShareLine(
  List<ChoreLoadEntry> entries, {
  required String Function(String userId) nameFor,
  required String? myUserId,
  required String youLabel,
}) {
  String label(ChoreLoadEntry e) =>
      e.userId == myUserId ? youLabel : nameFor(e.userId).split(' ').first;
  final shares = entries.where((e) => e.completedCount > 0).toList()
    ..sort((a, b) {
      final byCount = b.completedCount.compareTo(a.completedCount);
      return byCount != 0 ? byCount : label(a).compareTo(label(b));
    });
  return [for (final e in shares) '${label(e)} ${e.completedCount}']
      .join(' · ');
}
