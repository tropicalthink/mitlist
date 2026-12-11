import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';

// A count of one reads as one: "1 recipe", "Für 1 Portion", "1 partagée",
// and the verb agrees with it ("1 of 3 open chores is yours").

AppLocalizations _l(String locale) => lookupAppLocalizations(Locale(locale));

void main() {
  final cases = <String, Map<String, String Function(AppLocalizations)>>{
    'en': {
      '1 recipe': (l) => l.recipeCountLabelAll(1),
      '2 recipes': (l) => l.recipeCountLabelAll(2),
      '1 of 3 open chores is yours': (l) => l.choreCarryingShare(1, 3),
      '2 of 3 open chores are yours': (l) => l.choreCarryingShare(2, 3),
      '1 of 1 open chore is yours': (l) => l.choreCarryingShare(1, 1),
      'Shopping list created with 1 item': (l) =>
          l.mealPlanShoppingListCreated(1),
      '1 thing got handled this week, more than last week. Keep the streak going.':
          (l) => l.weeklySummaryNudgeRollBody(1),
      '1 of 1 housemate pitched in.': (l) => l.weeklySummaryActiveMembers(1, 1),
      '1 share · €5 per share': (l) =>
          l.expenseCreationSplitSharesPerShare(1, '€5'),
      '3 shares · €5 per share': (l) =>
          l.expenseCreationSplitSharesPerShare(3, '€5'),
    },
    'de': {
      '1 Rezept': (l) => l.recipeCountLabelAll(1),
      'Für 1 Portion': (l) => l.recipeServesLabel(1),
      'Für 4 Portionen': (l) => l.recipeServesLabel(4),
      '1 von 3 offenen Aufgaben ist deine': (l) => l.choreCarryingShare(1, 3),
      '1 von 3 Mitbewohnern hat mitgemacht.': (l) =>
          l.weeklySummaryActiveMembers(1, 3),
      'Einkaufsliste mit 1 Eintrag erstellt': (l) =>
          l.mealPlanShoppingListCreated(1),
      '1 Anteil · 5 € pro Anteil': (l) =>
          l.expenseCreationSplitSharesPerShare(1, '5 €'),
    },
    'fr': {
      '1 recette': (l) => l.recipeCountLabelAll(1),
      '1 partagée · 1 privée': (l) => l.recipeSharedPrivate(1, 1),
      '2 partagées · 3 privées': (l) => l.recipeSharedPrivate(2, 3),
      '1 faite, 30 derniers jours': (l) => l.choreDoneLast30Days(1),
      '1 ouverte': (l) => l.expenseBalancesOpen(1),
      '1 tâche ouverte sur 3 est à toi': (l) => l.choreCarryingShare(1, 3),
      '1 colocataire sur 3 a participé.': (l) =>
          l.weeklySummaryActiveMembers(1, 3),
      'Liste de courses créée avec 1 élément': (l) =>
          l.mealPlanShoppingListCreated(1),
      '1 part · 5 € par part': (l) =>
          l.expenseCreationSplitSharesPerShare(1, '5 €'),
      '1 place gratuite sur 5 utilisée': (l) => l.billingMemberUsage(1, 5),
      '3 places gratuites sur 5 utilisées': (l) => l.billingMemberUsage(3, 5),
    },
    'nl': {
      '1 recept': (l) => l.recipeCountLabelAll(1),
      'Voor 1 persoon': (l) => l.recipeServesLabel(1),
      '1 van de 3 open klusjes is van jou': (l) => l.choreCarryingShare(1, 3),
      '1 van de 3 huisgenoten deed mee.': (l) =>
          l.weeklySummaryActiveMembers(1, 3),
      '1 aandeel · € 5 per aandeel': (l) =>
          l.expenseCreationSplitSharesPerShare(1, '€ 5'),
    },
    'es': {
      '1 receta': (l) => l.recipeCountLabelAll(1),
      '1 compartida · 1 privada': (l) => l.recipeSharedPrivate(1, 1),
      '1 hecha, últimos 30 días': (l) => l.choreDoneLast30Days(1),
      '1 pendiente': (l) => l.expenseBalancesOpen(1),
      '1 de 3 tareas abiertas es tuya': (l) => l.choreCarryingShare(1, 3),
      'Lista de compras creada con 1 artículo': (l) =>
          l.mealPlanShoppingListCreated(1),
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
