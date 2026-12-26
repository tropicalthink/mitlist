import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A message that puts `{count}` next to a word must let that word agree
/// with it ("1 atrasada", "2 atrasadas"), so it is an ICU plural in every
/// language, unless the words around the number never change with it.
///
/// Lists, per language, the messages with a `{count}` and no
/// `{count, plural, …}`. [_invariant] holds the ones that read right for
/// every count they are given, each with why.
void main() {
  test('every count that needs a plural form has one', () {
    final en = _arb('en');
    final offenders = <String>[];
    for (final lang in const ['en', 'de', 'es', 'fr', 'nl']) {
      final arb = _arb(lang);
      for (final MapEntry(:key, :value) in arb.entries) {
        if (key.startsWith('@') || value is! String) continue;
        final placeholders = (en['@$key'] as Map?)?['placeholders'] as Map?;
        if (placeholders?.containsKey('count') != true) continue;
        if (!value.contains('{count}')) continue;
        if (RegExp(r'\{count\s*,\s*plural\s*,').hasMatch(value)) continue;
        final allowed = _invariant[key];
        if (allowed != null && (allowed.isEmpty || allowed.contains(lang))) {
          continue;
        }
        offenders.add('$lang:$key  $value');
      }
    }
    expect(offenders, isEmpty,
        reason: 'Make the message an ICU plural ({count, plural, =1{…} '
            'other{…}}), or add it to _invariant with why it never changes.');
  });
}

Map<String, dynamic> _arb(String lang) =>
    jsonDecode(File('lib/l10n/app_$lang.arb').readAsStringSync())
        as Map<String, dynamic>;

/// Messages whose words do not change with the count, by key: an empty set
/// for every language, else the languages where that holds.
const _invariant = <String, Set<String>>{
  // Two or more: a single expense is told by its own name.
  'notificationExpensesNewTitle': {},
  // Big households (plans/064): the number stands alone ("Show all 30",
  // "Former members (40)"), and the size note is only shown past 300.
  'memberListShowAll': {},
  'sheetGroupSettingsFormerMembersCount': {},
  'sheetGroupSettingsVeryBigNote': {},
  // An abbreviation: "3 h", "3 Std.", "3 u".
  'choreLedgerHoursAgo': {},
  // The number stands alone in brackets or as an ordinal.
  'choreMeLabel': {},
  'choreEveryoneLabel': {},
  'recipeRatingLabel': {},
  // "Line 3 of 20".
  'scanCheckProgress': {},
  'offlineBannerQueueAttempt': {},
  // Servings: "Make it 4".
  'mealPlanMakeServings': {},
  // "and 1 more", "1 more than last week": nothing to agree.
  'offlineBannerQueueMore': {},
  'choreMorePeople': {},
  'weeklySummaryPersonalUp': {},
  'weeklySummaryPersonalDown': {},
  // The caller picks the singular or the plural key.
  'choreHeroDescSingular': {},
  'choreHeroDescPlural': {},
  'choreSupplySingular': {},
  'choreSupplyPlural': {},
  // Only ever given more than one: the caller has its own one-item message
  // or never shows it for one.
  'choreWhoAmongSelected': {},
  'offlineBannerSyncingCount': {},
  'offlineBannerFailedCount': {},
  'offlineBannerConflictCount': {},
  'notificationListUpdatedManyBody': {},
  'notificationListUpdatedManyNamesBody': {},
  // Two people or more added at least one item each.
  'notificationListUpdatedSeveralBody': {},
  'notificationListUpdatedSeveralNamesBody': {},
  'notificationMealPlanDigestBody': {},
  'notificationMealPlanDigestNamesBody': {},
  'notificationExpensesDigestBody': {},
  'notificationExpensesDigestNamesBody': {},
  'relativeDaysAgo': {},
  // A favourite is a recipe planned three times or more.
  'mealSuggestionFavourite': {},
  // A fixed sample household of more than one, and fixed sample counts.
  'premiumChoresBody': {},
  'premiumChoresTurnEvery': {},
  'widgetsPageSampleLeft': {},
  'widgetsPageSampleDue': {},
  // The word after the number does not inflect in these languages ("3 à
  // régler" in French).
  'choreDoneLast30Days': {'en', 'de', 'nl'},
  'expenseBalancesOpen': {'en', 'de', 'nl', 'fr'},
  'hubStatsOverdueCount': {'en', 'de', 'fr', 'nl'},
  // "1 Posten", "2 Posten".
  'splitByItemLine': {'de'},
  // "1 already on it", "1 schon drauf", "1 déjà dans la liste".
  'listPlanAlreadyOn': {'en', 'de', 'fr'},
  // "1 added to Groceries", "1 zu Einkauf hinzugefügt", "1 toegevoegd aan".
  'listPlanAdded': {'en', 'de', 'nl'},
  'listPlanAddedAlready': {'en', 'de', 'nl'},
  // The noun agrees with the limit: "1 of 5 free places used"; French
  // names the places first: "Places gratuites utilisées : 1 sur 5".
  'billingMemberUsage': {'en', 'de', 'es', 'nl', 'fr'},
};
