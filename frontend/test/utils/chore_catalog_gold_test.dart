import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/chore_catalog.dart';

/// How often the app's guess from a chore's name is right, on names people
/// type in the five app languages (test/fixtures/chore_guess_gold.jsonl).
/// Rows with no room and no rhythm are not chores the table should claim.
/// The floors only go up.
void main() {
  test('chore names: room, rhythm and icon guessed on the gold set', () {
    final score = _score('test/fixtures/chore_guess_gold.jsonl');
    expect(score.room, greaterThanOrEqualTo(0.95));
    expect(score.cadence, greaterThanOrEqualTo(0.95));
    expect(score.icon, greaterThanOrEqualTo(0.95));
    expect(score.claimed, 0, reason: 'a non-chore must get no guess');
  });

  // Written after the table, never tuned on: how it does on names it has
  // not seen.
  test('chore names: the holdout set', () {
    final score = _score('test/fixtures/chore_guess_holdout.jsonl');
    expect(score.room, greaterThanOrEqualTo(0.85));
    expect(score.cadence, greaterThanOrEqualTo(0.88));
    expect(score.icon, greaterThanOrEqualTo(0.90));
    expect(score.claimed, 0, reason: 'a non-chore must get no guess');
  });
}

({double room, double cadence, double icon, int claimed}) _score(String path) {
  final rows = File(path)
      .readAsLinesSync()
      .where((l) => l.trim().isNotEmpty)
      .map((l) => jsonDecode(l) as Map<String, dynamic>)
      .toList();

  var roomRows = 0, roomRight = 0;
  var cadenceRows = 0, cadenceRight = 0;
  var chores = 0, withIcon = 0;
  var negatives = 0, claimed = 0;
  final misses = <String>[];

  for (final row in rows) {
    final name = row['name'] as String;
    final room = row['room'] as String?;
    final freq = row['freq'] as String?;
    final guess = ChoreCatalog.guess(name);
    if (room == null && freq == null) {
      negatives++;
      if (guess != null) {
        claimed++;
        misses.add('claimed "$name"');
      }
      continue;
    }
    chores++;
    if (guess != null) withIcon++;
    if (room != null) {
      roomRows++;
      if (guess?.room.name == room) {
        roomRight++;
      } else {
        misses.add('room "$name": ${guess?.room.name} != $room');
      }
    }
    if (freq != null) {
      cadenceRows++;
      if (guess?.cadence?.toString() == freq) {
        cadenceRight++;
      } else {
        misses.add('rhythm "$name": ${guess?.cadence} != $freq');
      }
    }
  }

  final room = roomRight / roomRows;
  final cadence = cadenceRight / cadenceRows;
  final icon = withIcon / chores;
  // ignore: avoid_print
  print('$path: room $roomRight/$roomRows '
      '(${(room * 100).toStringAsFixed(1)}%), rhythm $cadenceRight/$cadenceRows '
      '(${(cadence * 100).toStringAsFixed(1)}%), icon $withIcon/$chores '
      '(${(icon * 100).toStringAsFixed(1)}%), claimed $claimed/$negatives '
      'non-chores\n  ${misses.join('\n  ')}');

  return (room: room, cadence: cadence, icon: icon, claimed: claimed);
}
