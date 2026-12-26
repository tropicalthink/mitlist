import 'package:flutter/widgets.dart' show StringCharacters;

import '../models/group_models.dart' show GroupMemberProfile;

/// A member's first name, for a line that speaks of them.
String firstNameOf(GroupMemberProfile? member) {
  final name = member?.displayName.trim() ?? '';
  if (name.isEmpty) return '';
  return name.split(RegExp(r'\s+')).first;
}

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
  return '${parts.first} ${firstLetter(parts.last)}.';
}

/// What a person's badge says, wherever they appear: the first letter of
/// their first name and of their last ("Sam Ortiz" is SO, "Alex" is A).
/// "?" for nobody. Where the household is known, take [badgeLetters], which
/// also keeps two people apart.
String memberInitials(String? name) {
  final words = (name ?? '').trim().split(RegExp(r'\s+'));
  if (words.length < 2) return firstLetter(words.first);
  return firstLetter(words.first) + firstLetter(words.last);
}

/// What everybody's badge says in one household: their [memberInitials], and
/// where two would wear the same, the first letter of their first name with
/// one that tells them apart ("Al" and "An", "Sa" and "Si"), as their colour
/// alone would have to do it.
///
/// [fullNames] maps user id to display name; the result has the same keys.
Map<String, String> badgeLetters(Map<String, String> fullNames) {
  final alike = <String, List<String>>{};
  for (final MapEntry(key: id, value: name) in fullNames.entries) {
    (alike[memberInitials(name)] ??= []).add(id);
  }
  return {
    for (final MapEntry(key: letters, value: ids) in alike.entries)
      if (_tellingApart([for (final id in ids) fullNames[id]!])
          case final second? when ids.length > 1)
        for (final (i, id) in ids.indexed)
          id: firstLetter(fullNames[id]!) + second[i]
      else
        for (final id in ids) id: letters,
  };
}

/// The letters at the first place in the first names where all [names]
/// differ, or null where none is found early in them.
List<String>? _tellingApart(List<String> names) {
  for (final place in const [1, 2, 3, 4]) {
    final letters = [
      for (final name in names)
        _first(name).characters.elementAtOrNull(place)?.toLowerCase() ?? '',
    ];
    if (letters.toSet().length == names.length) return letters;
  }
  return null;
}

/// The first letter of [text] as a badge shows it, a whole emoji or accented
/// letter included: half of one ("🦊"[0]) is not text and cannot be drawn.
/// "?" for no text.
String firstLetter(String text) {
  final trimmed = text.trim();
  return trimmed.isEmpty ? '?' : trimmed.characters.first.toUpperCase();
}
