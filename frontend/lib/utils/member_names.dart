/// The name to show for a person inside one household: the first name, as
/// housemates call each other, with the last name's initial added when two
/// members share a first name ("Alex B." and "Alex K.").
///
/// [fullNames] maps user id to display name; the result has the same keys.
Map<String, String> shortMemberNames(Map<String, String> fullNames) {
  final firsts = {for (final e in fullNames.entries) e.key: _first(e.value)};
  final counts = <String, int>{};
  for (final f in firsts.values) {
    counts[f.toLowerCase()] = (counts[f.toLowerCase()] ?? 0) + 1;
  }
  return {
    for (final e in fullNames.entries)
      e.key: (counts[firsts[e.key]!.toLowerCase()] ?? 0) > 1
          ? _withInitial(e.value)
          : firsts[e.key]!,
  };
}

String _first(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return name;
  return trimmed.split(RegExp(r'\s+')).first;
}

String _withInitial(String name) {
  final parts = name.trim().split(RegExp(r'\s+'));
  if (parts.length < 2) return name.trim();
  return '${parts.first} ${String.fromCharCode(parts.last.runes.first)}.';
}
