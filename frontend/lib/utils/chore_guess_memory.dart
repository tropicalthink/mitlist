import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'chore_catalog.dart';

/// What the chore sheet fills in from a name: how often it comes round and
/// which of the household's zones it belongs in. Empty when the name is not
/// a chore the catalog knows, so nothing is ever guessed blind.
class ChoreSuggestion {
  final ChoreKind? kind;
  final String? frequency;
  final int interval;
  final String? zone;

  const ChoreSuggestion({
    this.kind,
    this.frequency,
    this.interval = 1,
    this.zone,
  });

  static const none = ChoreSuggestion();
}

/// The household's corrections to [ChoreCatalog]'s guesses, kept on the
/// phone per household: once someone files "Clean the oven" as every three
/// months in Kitchen, the next "oven" chore is suggested that way.
class ChoreGuessMemory {
  ChoreGuessMemory() : _entries = {};

  ChoreGuessMemory._(this._entries);

  final Map<String, _Remembered> _entries;

  static String prefsKey(String groupId) => 'chore_guess_memory:$groupId';

  static Future<ChoreGuessMemory> load(
      SharedPreferences prefs, String groupId) async {
    final raw = prefs.getString(prefsKey(groupId));
    if (raw == null) return ChoreGuessMemory();
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return ChoreGuessMemory._({
        for (final e in decoded.entries)
          e.key: _Remembered.fromJson(e.value as Map<String, dynamic>),
      });
    } catch (_) {
      return ChoreGuessMemory();
    }
  }

  Future<void> save(SharedPreferences prefs, String groupId) => prefs.setString(
        prefsKey(groupId),
        jsonEncode({for (final e in _entries.entries) e.key: e.value.toJson()}),
      );

  ChoreSuggestion suggest(String name, Iterable<String> zones) {
    final guess = ChoreCatalog.guess(name);
    if (guess == null) return ChoreSuggestion.none;
    final kind = guess.kind;
    final remembered = kind == null ? null : _entries[kind.id];
    String? zone;
    if (remembered != null && remembered.zoneSet) {
      final z = remembered.zone;
      zone = z != null && zones.contains(z) ? z : null;
    } else if (kind != null || guess.roomNamed) {
      zone = ChoreCatalog.zoneFor(guess.room, zones);
    }
    return ChoreSuggestion(
      kind: kind,
      frequency: remembered?.frequency ?? kind?.cadence.frequency,
      interval: remembered?.interval ?? kind?.cadence.interval ?? 1,
      zone: zone,
    );
  }

  /// Remembers what the person saved for a chore the catalog knows, when it
  /// differs from the catalog's own guess; saving the catalog's answer
  /// forgets an earlier correction.
  void learn(
    String name, {
    required String frequency,
    required int interval,
    required String? zone,
    required Iterable<String> zones,
  }) {
    final kind = ChoreCatalog.guess(name)?.kind;
    if (kind == null) return;
    final catalog = ChoreGuessMemory().suggest(name, zones);
    final sameRhythm = frequency == kind.cadence.frequency &&
        interval == kind.cadence.interval;
    if (sameRhythm && zone == catalog.zone) {
      _entries.remove(kind.id);
      return;
    }
    _entries[kind.id] = _Remembered(
      frequency: frequency,
      interval: interval,
      zone: zone,
      zoneSet: zone != catalog.zone,
    );
  }
}

class _Remembered {
  final String frequency;
  final int interval;
  final String? zone;

  /// False when only the rhythm was corrected: the zone is still guessed
  /// from the room.
  final bool zoneSet;

  const _Remembered({
    required this.frequency,
    required this.interval,
    required this.zone,
    required this.zoneSet,
  });

  factory _Remembered.fromJson(Map<String, dynamic> json) => _Remembered(
        frequency: json['f'] as String,
        interval: (json['i'] as num?)?.toInt() ?? 1,
        zone: json['z'] as String?,
        zoneSet: json['zs'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() =>
      {'f': frequency, 'i': interval, 'z': zone, 'zs': zoneSet};
}
