import '../../utils/household_cooks.dart';

/// What the house remembers about a recipe just cooked (plan 072, law 3):
/// the first time anyone made it here, or a round number of times. Said
/// about the recipe, never about the cook.
sealed class CookMemory {
  const CookMemory();
}

/// Nobody in the household had cooked it before.
final class FirstCook extends CookMemory {
  const FirstCook();

  @override
  bool operator ==(Object other) => other is FirstCook;

  @override
  int get hashCode => 1;
}

/// The household has now cooked it [times] times, a round number.
final class CookedTimes extends CookMemory {
  const CookedTimes(this.times);
  final int times;

  @override
  bool operator ==(Object other) =>
      other is CookedTimes && other.times == times;

  @override
  int get hashCode => times;
}

/// The counts worth a word: the 5th, the 10th, then every 10th. Every
/// other cook says nothing (Restraint: words are rare).
bool isCookMilestone(int times) =>
    times == 5 || (times >= 10 && times % 10 == 0);

/// What to say after one more cook of a recipe, or null.
///
/// [countedBefore] is the household's count of every cook of it before this
/// one, all time (the server's count for this household with this device's
/// unsent cooks); null when it is not known, and then nothing is said: a
/// count of the last year alone could call the 12th cook the first.
/// [seenBefore] is how many cooks of it this device has seen (the last
/// year's): a count that lags behind it is stale, and the larger one
/// stands.
CookMemory? cookMemoryAfter({
  required int? countedBefore,
  required int seenBefore,
}) {
  if (countedBefore == null || countedBefore < 0) return null;
  final before = countedBefore > seenBefore ? countedBefore : seenBefore;
  final times = before + 1;
  if (times == 1) return const FirstCook();
  if (isCookMilestone(times)) return CookedTimes(times);
  return null;
}

/// [cookMemoryAfter] for [recipeId] from what the device knows: [cooks]
/// (the household's, before this cook) and the recipe's own household and
/// server count. [cookId] is the cook being recorded: when [cooks] already
/// holds it (a replay), it is not counted twice.
CookMemory? cookMemoryFor(
  HouseholdCooks cooks, {
  required String recipeId,
  required String? recipeGroupId,
  required int? serverCount,
  required String cookId,
}) {
  final groupId = cooks.groupId;
  // Only the household's own count covers all time.
  if (groupId == null || recipeGroupId != groupId || serverCount == null) {
    return null;
  }
  final seen = [
    for (final c in cooks.cooks)
      if (c.recipeId == recipeId && c.id != cookId) c
  ];
  final replay = cooks.cooks.any((c) => c.id == cookId);
  final tally = cooks.tallyOf(recipeId,
      recipeGroupId: recipeGroupId, serverCount: serverCount);
  return cookMemoryAfter(
    countedBefore: tally.count - (replay ? 1 : 0),
    seenBefore: seen.length,
  );
}

/// The ordinal of [n] as it is written in [languageCode]: 5th, 5., 5e,
/// 5.ª. Only for n of 2 and up.
String writtenOrdinal(int n, String languageCode) {
  switch (languageCode) {
    case 'de':
      return '$n.';
    case 'fr':
    case 'nl':
      return '${n}e';
    case 'es':
      return '$n.ª';
    default:
      final teens = n % 100;
      if (teens >= 11 && teens <= 13) return '${n}th';
      return switch (n % 10) {
        1 => '${n}st',
        2 => '${n}nd',
        3 => '${n}rd',
        _ => '${n}th',
      };
  }
}
