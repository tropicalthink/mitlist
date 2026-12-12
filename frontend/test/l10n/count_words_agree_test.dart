import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';

// A count of one reads as one: "1 recipe", "Für 1 Portion", "1 partagée",
// and the verb agrees with it ("1 of 3 open chores is yours").

AppLocalizations _l(String locale) => lookupAppLocalizations(Locale(locale));

void main() {
  final cases = <String, Map<String, String Function(AppLocalizations)>>{
    'en': {
      '1 of 3 open chores is yours': (l) => l.choreCarryingShare(1, 3),
      '2 of 3 open chores are yours': (l) => l.choreCarryingShare(2, 3),
      '1 of 1 open chore is yours': (l) => l.choreCarryingShare(1, 1),
      '1 thing got handled this week, more than last week. Keep the streak going.':
          (l) => l.weeklySummaryNudgeRollBody(1),
      '1 of 1 housemate pitched in.': (l) => l.weeklySummaryActiveMembers(1, 1),
      '1 share · €5 per share': (l) =>
          l.expenseCreationSplitSharesPerShare(1, '€5'),
      '3 shares · €5 per share': (l) =>
          l.expenseCreationSplitSharesPerShare(3, '€5'),
    },
    'de': {
      'Für 1 Portion': (l) => l.recipeServesLabel(1),
      'Für 4 Portionen': (l) => l.recipeServesLabel(4),
      '1 von 3 offenen Aufgaben ist deine': (l) => l.choreCarryingShare(1, 3),
      '1 von 3 Mitbewohnern hat mitgemacht.': (l) =>
          l.weeklySummaryActiveMembers(1, 3),
      '1 Anteil · 5 € pro Anteil': (l) =>
          l.expenseCreationSplitSharesPerShare(1, '5 €'),
    },
    'fr': {
      '1 à régler': (l) => l.expenseBalancesOpen(1),
      '1 tâche sur 3 en cours est pour toi': (l) => l.choreCarryingShare(1, 3),
      '1 coloc sur 3 a participé.': (l) => l.weeklySummaryActiveMembers(1, 3),
      '1 part · 5 € par part': (l) =>
          l.expenseCreationSplitSharesPerShare(1, '5 €'),
      'Places gratuites utilisées : 1 sur 5': (l) => l.billingMemberUsage(1, 5),
      'Places gratuites utilisées : 3 sur 5': (l) => l.billingMemberUsage(3, 5),
    },
    'nl': {
      'Voor 1 persoon': (l) => l.recipeServesLabel(1),
      '1 van de 3 open klusjes is van jou': (l) => l.choreCarryingShare(1, 3),
      '1 van de 3 huisgenoten deed mee.': (l) =>
          l.weeklySummaryActiveMembers(1, 3),
      '1 aandeel · € 5 per aandeel': (l) =>
          l.expenseCreationSplitSharesPerShare(1, '€ 5'),
    },
    'es': {
      '1 pendiente': (l) => l.expenseBalancesOpen(1),
      '1 de 3 tareas pendientes es tuya': (l) => l.choreCarryingShare(1, 3),
      '1 atrasada': (l) => l.hubStatsOverdueCount(1),
      '2 atrasadas': (l) => l.hubStatsOverdueCount(2),
      '1 parte · 5 € por parte': (l) =>
          l.expenseCreationSplitSharesPerShare(1, '5 €'),
    },
  };

  for (final MapEntry(key: locale, value: expected) in cases.entries) {
    test('counts agree in $locale', () {
      final l10n = _l(locale);
      for (final MapEntry(key: want, value: read) in expected.entries) {
        expect(read(l10n), want);
      }
    });
  }
}
