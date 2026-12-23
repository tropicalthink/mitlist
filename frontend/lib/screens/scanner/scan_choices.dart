import 'dart:math' as math;

import '../../services/scan/resolution/string_sim.dart';
import '../../services/scan/scan_models.dart';
import '../../services/words/word_list.dart';

/// One thing a scanned line puts on the list.
class ScanThing {
  const ScanThing(
    this.name, {
    this.quantity = 1,
    this.unit = '',
    this.canonicalItemId,
  });

  final String name;
  final double quantity;
  final String unit;
  final String? canonicalItemId;

  /// Just the word, no amount.
  bool get bare => quantity == 1 && unit.isEmpty;

  /// "2 kg", "×2", or nothing.
  String get amount {
    final n = quantity == quantity.roundToDouble()
        ? '${quantity.round()}'
        : '$quantity';
    if (unit.isEmpty) return quantity == 1 ? '' : '×$n';
    return '$n $unit';
  }

  /// As a person would type it into the add line.
  String get written => bare ? name : '${amount.replaceFirst('×', '')} $name';
}

/// One way to read a line: a thing, or several where one line holds them.
class ScanChoice {
  const ScanChoice(this.things, {this.withNext = false});

  final List<ScanThing> things;

  /// The line after belongs to it.
  final bool withNext;

  String get label => [for (final thing in things) thing.name].join(' + ');

  /// As it stands in the add line, and as a person would type it.
  String get written => [for (final thing in things) thing.written].join(', ');

  /// As a chip shows it: "Milk + Bread" is two things, "Milk, Bread" is one
  /// that has a comma in it.
  String get shown => [for (final thing in things) thing.written].join(' + ');
}

/// The ways to read [read], the likeliest first: as the scanner did, two
/// things where the paper has a dash or a comma between them, its next two
/// readings, one name together with [next], and what else it saw.
List<ScanChoice> scanChoices(
  GroceryPrediction read, {
  GroceryPrediction? next,
}) {
  final seen = <String>{};
  final out = <ScanChoice>[];
  void offer(ScanChoice choice) {
    if (choice.label.trim().isNotEmpty &&
        seen.add(normaliseText(choice.label))) {
      out.add(choice);
    }
  }

  void name(String name, [String? canonicalItemId]) => offer(ScanChoice([
        ScanThing(name,
            quantity: read.quantity,
            unit: read.unit,
            canonicalItemId: canonicalItemId),
      ]));

  name(read.listName, read.listCanonicalItemId);
  // The older scanner's guess stands behind what it read.
  if (read.canonicalItemId != null) {
    name(read.displayName, read.canonicalItemId);
  }
  final parts = [
    // "Butter (stick, unsalted)" is one thing.
    if (!read.cleanName.contains('('))
      for (final part in read.cleanName.split(_between))
        if (part.trim().length > 2) part.trim(),
  ];
  if (parts.length > 1) {
    offer(ScanChoice([
      ScanThing(parts.first, quantity: read.quantity, unit: read.unit),
      for (final part in parts.skip(1)) ScanThing(part),
    ]));
  }
  // What it nearly read, the names there are before the others: "Sahne" before
  // "schne".
  final others = [
    for (final known in [true, false])
      for (final other in read.alternatives)
        if (WordList.shipped.has(other.displayName) == known) other,
  ];
  for (final other in others.take(2)) {
    name(other.displayName, other.canonicalItemId);
  }
  if (next != null) {
    offer(ScanChoice([
      ScanThing('${read.cleanName} ${next.cleanName}',
          quantity: read.quantity, unit: read.unit),
    ], withNext: true));
  }
  for (final other in others.skip(2)) {
    if (out.length >= kScanChoices) break;
    name(other.displayName, other.canonicalItemId);
  }
  return out;
}

const kScanChoices = 4;

final _between = RegExp(r'\s+[-–/]\s+|\s*[,;]\s+|\s*\+\s*');

/// Whether [b] stands behind [a] in the same row of the photo, close enough to
/// be the rest of it.
bool goesOn(OcrPlace a, OcrPlace b) {
  final ca = math.cos(a.radians), sa = math.sin(a.radians);
  final dx = b.cx - a.cx, dy = b.cy - a.cy;
  final along = dx * ca + dy * sa, across = dy * ca - dx * sa;
  final h = math.max(a.height, b.height);
  final gap = along - (a.width + b.width) / 2;
  return across.abs() < h * 0.6 && gap > -h && gap < h * 3;
}
