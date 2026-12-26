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

/// What each person's badge says: the first letter of their name, and a
/// second one where housemates share the first and a colour alone would have
/// to tell them apart ("An" and "Al", else "AC" and "AM").
///
/// [fullNames] maps user id to display name; the result has the same keys.
Map<String, String> badgeLetters(Map<String, String> fullNames) {
  final alike = <String, List<String>>{};
  for (final id in fullNames.keys) {
    (alike[firstLetter(fullNames[id]!)] ??= []).add(id);
  }
  return {
    for (final MapEntry(key: first, value: ids) in alike.entries)
      if (ids.length == 1)
        ids.single: first
      else
        for (final (i, second)
            in _secondLetters([for (final id in ids) fullNames[id]!]).indexed)
          ids[i]: '$first$second',
  };
}

/// The first place in the first names where all [names] differ, else the
/// last names' first letters, else what follows the first letter.
List<String> _secondLetters(List<String> names) {
  List<String> at(int place) => [
        for (final name in names)
          _first(name).characters.elementAtOrNull(place)?.toLowerCase() ?? '',
      ];
  final last = [
    for (final name in names)
      switch (name.trim().split(RegExp(r'\s+'))) {
        [_, ..., final last] => firstLetter(last),
        _ => '',
      },
  ];
  for (final letters in [at(1), at(2), at(3), last]) {
    if (letters.toSet().length == names.length) return letters;
  }
  return at(1);
}

/// The first letter of [text] as a badge shows it, a whole emoji or accented
/// letter included: half of one ("🦊"[0]) is not text and cannot be drawn.
/// "?" for no text.
String firstLetter(String text) {
  final trimmed = text.trim();
  return trimmed.isEmpty ? '?' : trimmed.characters.first.toUpperCase();
}
