import 'package:intl/intl.dart';

import '../models/recipe_models.dart';
import 'amount_text.dart';

/// A match between a substring of a step's text and a recipe ingredient.
class IngredientMatch {
  /// The matched ingredient.
  final RecipeIngredient ingredient;

  /// Start byte offset in the original step text.
  final int start;

  /// End byte offset (exclusive) in the original step text.
  final int end;

  const IngredientMatch({
    required this.ingredient,
    required this.start,
    required this.end,
  });
}

/// Returns the scale factor: [selectedServings] / [baseServings].
///
/// Guards against [baseServings] < 1 by returning 1.0 (no scaling).
double cookScale(int baseServings, int selectedServings) {
  if (baseServings < 1) return 1.0;
  return selectedServings / baseServings;
}

/// Formats a scaled quantity for display.
///
/// Rules:
///  - Multiply [quantity] by [scale].
///  - Round to 2 decimal places, strip trailing zeros, with [locale]'s
///    decimal separator ("0,33" in German; English when null).
///  - Exact fractional parts of .5 → ½, .25 → ¼, .75 → ¾.
String formatScaledQuantity(double quantity, double scale, {String? locale}) {
  final scaled = quantity * scale;

  final intPart = scaled.truncate();
  final frac = scaled - intPart;

  // Check for exact vulgar fractions.
  const epsilon = 1e-9;
  String? fracSymbol;
  if ((frac - 0.5).abs() < epsilon) {
    fracSymbol = '½';
  } else if ((frac - 0.25).abs() < epsilon) {
    fracSymbol = '¼';
  } else if ((frac - 0.75).abs() < epsilon) {
    fracSymbol = '¾';
  }

  if (fracSymbol != null) {
    if (intPart == 0) return fracSymbol;
    return '$intPart$fracSymbol';
  }

  return NumberFormat('0.##', locale ?? 'en').format(scaled);
}

/// Parses time durations from step text.
///
/// Handles, as whole words ("2 minced" and "4 mint" are no timers):
///  - `10 min` / `10 minutes` / `10 Minuten` / `10 minutos` / `10 minuut`
///  - `1 hour` / `1 hr` / `1 Stunde` / `1 Std.` / `1 heure` / `1 h` /
///    `1 hora` / `1 uur` / `2 uren`
///  - `90 seconds` / `90 sec` / `90 Sekunden` / `90 Sek.` / `90 secondes` /
///    `90 segundos` / `90 seconden` / `90 s`
///  - `45 mn` (French)
///  - the unit right after the number: `20min`, `45mn`, `2h`, `1h30`
///    (a bare `s` needs its space: "the 1990s" is no timer)
///  - `1,5 Stunden`, `1.5 hours`, `1/2 hour`, `1 1/2 hours`, `½ Stunde`,
///    `1½ hours`
///  - `1 hr 30 min`, `1 Std. 30 Min.`, `1 hora y 30 minutos`, `1 h 30`
///    → Duration(minutes: 90)
///  - `1–2 hours` → 1 hour (lower bound of range), and so a slash range
///    no cook writes as a fraction: `20/25 min` → 20 minutes
///
/// An hour and the minutes right after it (joined by nothing, "and", "und",
/// "et", "y" or "en") are one Duration. Returns all Durations found in
/// [text].
List<Duration> parseStepDurations(String text) {
  // Normalise en-dash/em-dash ranges: "1–2 hours" → we want lower bound
  // Replace "N–M" or "N-M" range prefix with just N
  final normalised =
      text.replaceAll('–', '-').replaceAll('—', '-').replaceAll('−', '-');

  // Tokenise: find number (possibly ranged) followed by unit word.
  // Regex captures: optional leading range lower bound (we keep the first number).
  final tokenRe = RegExp(
    // Not the "2" of "1/2" or of "12".
    r'(?<![\p{N}/])'
    // The amount (group 1): "1 1/2", "1/2", "1½", "½", "1,5".
    '(\\d+\\s+\\d+/\\d+|\\d+/\\d+|\\d*\\s*[$vulgarFractions]|\\d+(?:[.,]\\d+)?)'
    r'(?:\s*-\s*\d+(?:[.,]\d+)?)?' // optional upper bound of range (ignored)
    // The unit, written with or without a space ("20min", "1h30"); a bare
    // "s" only after a space, or "the 1990s" would be a timer.
    r'\s*'
    r'(hours?|hrs?|stunden?|std|heures?|horas?|uur|uren|h'
    r'|minutes?|mins?|minuten|minutos?|minuut|mn'
    r'|seconds?|secs?|sekunden?|sek|secondes?|seconden|segundos?|segs?'
    r'|(?<=\s)s)'
    // The whole word: not "minced", "mint", "sections". Digits may follow
    // an "h" ("1h30").
    r'(?![\p{L}_])(?!(?<!h)\p{N})',
    caseSensitive: false,
    unicode: true,
  );

  final tokens = tokenRe.allMatches(normalised).toList();

  final result = <Duration>[];
  int i = 0;
  while (i < tokens.length) {
    final match = tokens[i];
    final value = _timerAmount(match.group(1)!);
    final unit = match.group(2)!.toLowerCase();

    Duration dur;
    if (_isHours(unit)) {
      dur = Duration(minutes: (value * 60).round());

      // Look ahead: is the very next token a minute unit and joined to this
      // one by nothing but a word for "and"?
      if (i + 1 < tokens.length) {
        final next = tokens[i + 1];
        final gap = normalised.substring(match.end, next.start);
        final nextUnit = next.group(2)!.toLowerCase();
        final isMinute = !_isHours(nextUnit);
        if (_joinsHourAndMinutes(gap, unit) && isMinute) {
          final nextValue = _timerAmount(next.group(1)!);
          if (_isMinutes(nextUnit)) {
            dur = Duration(minutes: (value * 60).round() + nextValue.round());
          } else {
            dur = Duration(
                minutes: (value * 60).round(), seconds: nextValue.round());
          }
          i += 2;
          result.add(dur);
          continue;
        }
      }
      // "1 h 30": French writes the minutes after an "h" without a unit.
      final minutes = unit == 'h'
          ? _bareMinutes.matchAsPrefix(normalised, match.end)
          : null;
      if (minutes != null) {
        dur += Duration(minutes: int.parse(minutes.group(1)!));
      }
      result.add(dur);
    } else if (_isMinutes(unit)) {
      dur = Duration(minutes: value.round());
      result.add(dur);
    } else {
      // seconds
      dur = Duration(seconds: value.round());
      result.add(dur);
    }
    i++;
  }

  return result;
}

/// The amount [text] (a timer's group 1) gives: what [readAmount] reads,
/// else a slash it does not read as a fraction, "20/25" or "2 10/15", which
/// is a range read as its lower bound, as "20-25" is.
double _timerAmount(String text) =>
    readAmount(text) ?? double.parse(_slashRangeStart.firstMatch(text)![1]!);

final _slashRangeStart = RegExp(r'(\d+)/\d+$');

/// Hours in every language [parseStepDurations] reads; minutes are
/// [_isMinutes] and the rest are seconds.
bool _isHours(String unit) =>
    unit.startsWith('h') || unit.startsWith('st') || unit.startsWith('u');

bool _isMinutes(String unit) => unit.startsWith('min') || unit == 'mn';

/// Whether [gap], the text between an hour token in [hourUnit] and the next
/// token, joins them into one time: nothing, "and" in an app language, and
/// the full stop of an abbreviation ("1 Std. 30 Min.").
bool _joinsHourAndMinutes(String gap, String hourUnit) {
  final words = _abbreviatedHours.contains(hourUnit) && gap.startsWith('.')
      ? gap.substring(1)
      : gap;
  return _andWords.hasMatch(words);
}

const _abbreviatedHours = {'h', 'hr', 'hrs', 'std'};
final _andWords =
    RegExp(r'^\s*(?:(?:and|und|et|y|en)\s+)?$', caseSensitive: false);

/// Two digits of minutes right after an "h", as in "1 h 30" and "1h30".
final _bareMinutes = RegExp(r'\s*(\d{2})(?![\p{L}\p{N}])', unicode: true);

/// Returns matches of ingredient names within [stepText].
///
/// Rules:
///  - Case-insensitive.
///  - Whole-word match only (word boundaries).
///  - Ingredients with names shorter than 3 characters are skipped.
///  - `name` and `name + 's'` are matched (cheap plural).
///  - Longest name wins when multiple ingredients overlap.
///  - Each text region is matched at most once.
List<IngredientMatch> matchIngredients(
    String stepText, List<RecipeIngredient> ingredients) {
  // Filter out short names.
  final eligible = ingredients.where((ing) => ing.name.length >= 3).toList();

  // Sort by name length descending (longest first) so longest match wins.
  eligible.sort((a, b) => b.name.length.compareTo(a.name.length));

  // Track which character offsets are already matched.
  final matched = <int>{};
  final results = <IngredientMatch>[];

  for (final ing in eligible) {
    final base = RegExp.escape(ing.name);
    // Match name or name+'s' as whole word.
    final pattern = RegExp(
      r'\b(' + base + r's?)\b',
      caseSensitive: false,
    );

    for (final m in pattern.allMatches(stepText)) {
      final start = m.start;
      final end = m.end;
      // Check no overlap with already matched regions.
      bool overlaps = false;
      for (int k = start; k < end; k++) {
        if (matched.contains(k)) {
          overlaps = true;
          break;
        }
      }
      if (overlaps) continue;
      // Register.
      for (int k = start; k < end; k++) {
        matched.add(k);
      }
      results.add(IngredientMatch(ingredient: ing, start: start, end: end));
    }
  }

  // Sort by start offset so callers can build spans in order.
  results.sort((a, b) => a.start.compareTo(b.start));
  return results;
}
