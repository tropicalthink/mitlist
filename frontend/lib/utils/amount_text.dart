/// The amount [text] writes, or null when it is not one: "2", "1,5" and
/// "1.5", "1/2", "1 1/2", "½" and "1½". A fraction is one as a cook writes
/// it, under 1 in halves, thirds, quarters or eighths: "12/5" is a date and
/// "3/2" a ratio.
double? readAmount(String text) {
  final t = text.trim();
  final mixed = _mixed.firstMatch(t);
  if (mixed != null) {
    final part = _fraction(mixed[2]!, mixed[3]!);
    return part == null ? null : int.parse(mixed[1]!) + part;
  }
  final fraction = _plainFraction.firstMatch(t);
  if (fraction != null) return _fraction(fraction[1]!, fraction[2]!);
  final vulgar = _vulgar.firstMatch(t);
  if (vulgar != null) {
    final whole = vulgar[1]!.isEmpty ? 0 : int.parse(vulgar[1]!);
    return whole + _vulgarValues[vulgar[2]!]!;
  }
  if (_decimal.hasMatch(t)) return double.parse(t.replaceAll(',', '.'));
  return null;
}

double? _fraction(String numerator, String denominator) {
  final n = int.parse(numerator);
  final d = int.parse(denominator);
  return n < d && const {2, 3, 4, 8}.contains(d) ? n / d : null;
}

final _mixed = RegExp(r'^(\d+)\s+(\d+)/(\d+)$');
final _plainFraction = RegExp(r'^(\d+)/(\d+)$');
final _vulgar = RegExp('^(\\d*)\\s*([$vulgarFractions])\$');
final _decimal = RegExp(r'^(?:\d+(?:[.,]\d+)?|[.,]\d+)$');

/// The fraction characters [readAmount] reads.
const vulgarFractions = '¼½¾⅓⅔⅛⅜⅝⅞';

const _vulgarValues = {
  '¼': 1 / 4,
  '½': 1 / 2,
  '¾': 3 / 4,
  '⅓': 1 / 3,
  '⅔': 2 / 3,
  '⅛': 1 / 8,
  '⅜': 3 / 8,
  '⅝': 5 / 8,
  '⅞': 7 / 8,
};
