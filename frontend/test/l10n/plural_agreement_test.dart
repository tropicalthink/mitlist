import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';

// Counts in every language agree with the number they show. Every message
// with a plural, rendered at 0, 1, 2 and 5, names only that number (French
// reads 0 with its singular form, so a "1" written into that form showed
// "1 membre" for none); and the counts on the main screens read as reviewed.

const _languages = ['en', 'de', 'fr', 'es', 'nl'];
const _counts = [0, 1, 2, 5];

typedef _Render = String Function(AppLocalizations l, int n);

/// Every message with a plural in some language; other arguments get a
/// placeholder word, or the same count.
final Map<String, _Render> _plurals = {
  'commonMember': (l, n) => l.commonMember(n),
  'commonItemCount': (l, n) => l.commonItemCount(n),
  'choreLoadSummary': (l, n) => l.choreLoadSummary(n, n),
  'choreHouseOverdue': (l, n) => l.choreHouseOverdue(n),
  'choreEveryHours': (l, n) => l.choreEveryHours(n),
  'choreEveryDays': (l, n) => l.choreEveryDays(n),
  'choreEveryWeeks': (l, n) => l.choreEveryWeeks(n),
  'choreEveryMonths': (l, n) => l.choreEveryMonths(n),
  'choreEveryYears': (l, n) => l.choreEveryYears(n),
  'choreCarryingShare': (l, n) => l.choreCarryingShare(n, n),
  'recipeCountLabel': (l, n) => l.recipeCountLabel(n, n),
  'recipeServesLabel': (l, n) => l.recipeServesLabel(n),
  'recipeAddMissingAdded': (l, n) => l.recipeAddMissingAdded(n),
  'cookbooksRecipeCount': (l, n) => l.cookbooksRecipeCount(n),
  'cookbookRecipesAdded': (l, n) => l.cookbookRecipesAdded(n),
  'recipePhotoRead': (l, n) => l.recipePhotoRead(n, n),
  'receiptRememberPurchasesDesc': (l, n) => l.receiptRememberPurchasesDesc(n),
  'receiptTickListItems': (l, n) => l.receiptTickListItems(n),
  'recipeCreationImportedCounts': (l, n) =>
      l.recipeCreationImportedCounts(n, n),
  'recipeImportQueued': (l, n) => l.recipeImportQueued(n),
  'recipeImportQueueImported': (l, n) => l.recipeImportQueueImported(n),
  'recipeImportQueueSavedAsLinks': (l, n) => l.recipeImportQueueSavedAsLinks(n),
  'recipeImportQueueVideos': (l, n) => l.recipeImportQueueVideos(n),
  'expenseSuggestedPayments': (l, n) => l.expenseSuggestedPayments(n),
  'expenseOpenBalances': (l, n) => l.expenseOpenBalances(n),
  'expenseBalancesOpen': (l, n) => l.expenseBalancesOpen(n),
  'listDetailItemsAdded': (l, n) => l.listDetailItemsAdded(n),
  'listDetailClearBody': (l, n) => l.listDetailClearBody(n),
  'calendarDayEvents': (l, n) => l.calendarDayEvents(n),
  'calendarServingsPpl': (l, n) => l.calendarServingsPpl(n),
  'mealPlanServings': (l, n) => l.mealPlanServings(n),
  'mealPlanShoppingListCreated': (l, n) => l.mealPlanShoppingListCreated(n),
  'shareTargetPhotosAdded': (l, n) => l.shareTargetPhotosAdded(n),
  'offlineBannerSyncingCount': (l, n) => l.offlineBannerSyncingCount(n),
  'offlineBannerFailedCount': (l, n) => l.offlineBannerFailedCount(n),
  'offlineBannerConflictCount': (l, n) => l.offlineBannerConflictCount(n),
  'listOpenCount': (l, n) => l.listOpenCount(n),
  'authJoinMemberCount': (l, n) => l.authJoinMemberCount(n),
  'sheetRecipeAddToListAdded': (l, n) => l.sheetRecipeAddToListAdded(n),
  'notificationWeeklyDigestBody': (l, n) => l.notificationWeeklyDigestBody(n),
  'notificationListReminderBody': (l, n) =>
      l.notificationListReminderBody('X', n),
  'joinMembersAlreadyInside': (l, n) => l.joinMembersAlreadyInside(n),
  'expenseCreationSplitSharesPerShare': (l, n) =>
      l.expenseCreationSplitSharesPerShare(n, 'X'),
  'recipeDetailStepCount': (l, n) => l.recipeDetailStepCount(n),
  'accountOcrTrainingSamples': (l, n) => l.accountOcrTrainingSamples(n),
  'premiumChoresTurnEvery': (l, n) => l.premiumChoresTurnEvery(n),
  'featureBoardVotes': (l, n) => l.featureBoardVotes(n),
  'featureBoardComments': (l, n) => l.featureBoardComments(n),
  'featureBoardTimeMinutesAgo': (l, n) => l.featureBoardTimeMinutesAgo(n),
  'featureBoardTimeHoursAgo': (l, n) => l.featureBoardTimeHoursAgo(n),
  'featureBoardTimeDaysAgo': (l, n) => l.featureBoardTimeDaysAgo(n),
  'weeklySummaryActivities': (l, n) => l.weeklySummaryActivities(n),
  'weeklySummaryActiveMembers': (l, n) => l.weeklySummaryActiveMembers(n, n),
  'weeklySummaryNudgeRollBody': (l, n) => l.weeklySummaryNudgeRollBody(n),
  'recipeQuickCookbooksDesc': (l, n) => l.recipeQuickCookbooksDesc(n),
  'recipeQuickMealPlanDesc': (l, n) => l.recipeQuickMealPlanDesc(n),
  'cookbookAddRecipesSubmit': (l, n) => l.cookbookAddRecipesSubmit(n),
  'tourChoresDueIn': (l, n) => l.tourChoresDueIn(n),
  'hubStatsOverdueCount': (l, n) => l.hubStatsOverdueCount(n),
  'hubStatsItemsLeft': (l, n) => l.hubStatsItemsLeft(n),
  'hubStatsItemsLeftLabel': (l, n) => l.hubStatsItemsLeftLabel(n),
  'needsYouOverdueDays': (l, n) => l.needsYouOverdueDays(n),
  'welcomeInviteTo': (l, n) => l.welcomeInviteTo('X', n),
  'widgetsPageSampleDue': (l, n) => l.widgetsPageSampleDue(n),
  'listUndoRestoredItems': (l, n) => l.listUndoRestoredItems(n),
  'shoppingTripItemsDone': (l, n) => l.shoppingTripItemsDone(n),
  'scanReviewAddItems': (l, n) => l.scanReviewAddItems(n),
  'scanReviewAddItemsToList': (l, n) => l.scanReviewAddItemsToList(n),
  'pinwallPhotosAdded': (l, n) => l.pinwallPhotosAdded(n),
  'scanReviewAddItemsTo': (l, n) => l.scanReviewAddItemsTo(n, 'X'),
  'recipeDetailIngredientCount': (l, n) => l.recipeDetailIngredientCount(n),
  'runningLowCount': (l, n) => l.runningLowCount(n),
};

/// The counts on the main screens.
final Map<String, _Render> _main = {
  'choreCarryingShare4': (l, n) => l.choreCarryingShare(n, 7),
  'choreHouseOverdue': (l, n) => l.choreHouseOverdue(n),
  'hubStatsItemsLeft': (l, n) => l.hubStatsItemsLeft(n),
  'listOpenCount': (l, n) => l.listOpenCount(n),
  'commonItemCount': (l, n) => l.commonItemCount(n),
  'commonMember': (l, n) => l.commonMember(n),
  'expenseOpenBalances': (l, n) => l.expenseOpenBalances(n),
  'expenseSuggestedPayments': (l, n) => l.expenseSuggestedPayments(n),
  'needsYouOverdueDays': (l, n) => l.needsYouOverdueDays(n),
  'calendarDayEvents': (l, n) => l.calendarDayEvents(n),
  'offlineBannerSyncingCount': (l, n) => l.offlineBannerSyncingCount(n),
  'offlineBannerFailedCount': (l, n) => l.offlineBannerFailedCount(n),
  'offlineBannerConflictCount': (l, n) => l.offlineBannerConflictCount(n),
  'hubStatsOverdueCount': (l, n) => l.hubStatsOverdueCount(n),
  'recipeServesLabel': (l, n) => l.recipeServesLabel(n),
  'weeklySummaryActiveMembers': (l, n) => l.weeklySummaryActiveMembers(n, n),
};

/// Reviewed renderings at 0, 1, 2 and 5.
const Map<String, Map<String, List<String>>> _reviewed = {
  'en': {
    'choreCarryingShare4': [
      'None of the 7 open chores are yours',
      '1 of 7 open chores is yours',
      '2 of 7 open chores are yours',
      '5 of 7 open chores are yours',
    ],
    'choreHouseOverdue': [
      '0 chores overdue in the house',
      '1 chore overdue in the house',
      '2 chores overdue in the house',
      '5 chores overdue in the house',
    ],
    'hubStatsItemsLeft': [
      '0 items left',
      '1 item left',
      '2 items left',
      '5 items left',
    ],
    'listOpenCount': [
      'All done',
      '1 left',
      '2 left',
      '5 left',
    ],
    'commonItemCount': [
      '0 items',
      '1 item',
      '2 items',
      '5 items',
    ],
    'commonMember': [
      '0 members',
      '1 member',
      '2 members',
      '5 members',
    ],
    'expenseOpenBalances': [
      '0 open balances in the household',
      '1 open balance in the household',
      '2 open balances in the household',
      '5 open balances in the household',
    ],
    'expenseSuggestedPayments': [
      '0 suggested payments to settle up',
      '1 suggested payment to settle up',
      '2 suggested payments to settle up',
      '5 suggested payments to settle up',
    ],
    'needsYouOverdueDays': [
      '0 days overdue',
      '1 day overdue',
      '2 days overdue',
      '5 days overdue',
    ],
    'calendarDayEvents': [
      '0 events',
      '1 event',
      '2 events',
      '5 events',
    ],
    'offlineBannerSyncingCount': [
      'Syncing 0 changes…',
      'Syncing 1 change…',
      'Syncing 2 changes…',
      'Syncing 5 changes…',
    ],
    'offlineBannerFailedCount': [
      'Couldn\'t sync 0 changes',
      'Couldn\'t sync 1 change',
      'Couldn\'t sync 2 changes',
      'Couldn\'t sync 5 changes',
    ],
    'offlineBannerConflictCount': [
      '0 changes need your review',
      '1 change needs your review',
      '2 changes need your review',
      '5 changes need your review',
    ],
    'hubStatsOverdueCount': [
      '0 overdue',
      '1 overdue',
      '2 overdue',
      '5 overdue',
    ],
    'recipeServesLabel': [
      'Serves 0',
      'Serves 1',
      'Serves 2',
      'Serves 5',
    ],
    'weeklySummaryActiveMembers': [
      '0 of 0 housemates pitched in.',
      '1 of 1 housemates pitched in.',
      '2 of 2 housemates pitched in.',
      '5 of 5 housemates pitched in.',
    ],
  },
  'de': {
    'choreCarryingShare4': [
      'Keine der 7 offenen Aufgaben ist deine',
      '1 von 7 offenen Aufgaben ist deine',
      '2 von 7 offenen Aufgaben sind deine',
      '5 von 7 offenen Aufgaben sind deine',
    ],
    'choreHouseOverdue': [
      '0 Aufgaben im Haushalt überfällig',
      '1 Aufgabe im Haushalt überfällig',
      '2 Aufgaben im Haushalt überfällig',
      '5 Aufgaben im Haushalt überfällig',
    ],
    'hubStatsItemsLeft': [
      '0 Einträge offen',
      '1 Eintrag offen',
      '2 Einträge offen',
      '5 Einträge offen',
    ],
    'listOpenCount': [
      'Alles erledigt',
      '1 offen',
      '2 offen',
      '5 offen',
    ],
    'commonItemCount': [
      '0 Einträge',
      '1 Eintrag',
      '2 Einträge',
      '5 Einträge',
    ],
    'commonMember': [
      '0 Mitglieder',
      '1 Mitglied',
      '2 Mitglieder',
      '5 Mitglieder',
    ],
    'expenseOpenBalances': [
      '0 offene Salden im Haushalt',
      '1 offener Saldo im Haushalt',
      '2 offene Salden im Haushalt',
      '5 offene Salden im Haushalt',
    ],
    'expenseSuggestedPayments': [
      '0 vorgeschlagene Zahlungen zum Ausgleichen',
      '1 vorgeschlagene Zahlung zum Ausgleichen',
      '2 vorgeschlagene Zahlungen zum Ausgleichen',
      '5 vorgeschlagene Zahlungen zum Ausgleichen',
    ],
    'needsYouOverdueDays': [
      '0 Tage überfällig',
      '1 Tag überfällig',
      '2 Tage überfällig',
      '5 Tage überfällig',
    ],
    'calendarDayEvents': [
      '0 Termine',
      '1 Termin',
      '2 Termine',
      '5 Termine',
    ],
    'offlineBannerSyncingCount': [
      '0 Änderungen werden synchronisiert…',
      '1 Änderung wird synchronisiert…',
      '2 Änderungen werden synchronisiert…',
      '5 Änderungen werden synchronisiert…',
    ],
    'offlineBannerFailedCount': [
      '0 Änderungen konnten nicht synchronisiert werden',
      '1 Änderung konnte nicht synchronisiert werden',
      '2 Änderungen konnten nicht synchronisiert werden',
      '5 Änderungen konnten nicht synchronisiert werden',
    ],
    'offlineBannerConflictCount': [
      'Bitte prüfe 0 Änderungen',
      'Bitte prüfe 1 Änderung',
      'Bitte prüfe 2 Änderungen',
      'Bitte prüfe 5 Änderungen',
    ],
    'hubStatsOverdueCount': [
      '0 überfällig',
      '1 überfällig',
      '2 überfällig',
      '5 überfällig',
    ],
    'recipeServesLabel': [
      'Für 0 Portionen',
      'Für 1 Portion',
      'Für 2 Portionen',
      'Für 5 Portionen',
    ],
    'weeklySummaryActiveMembers': [
      '0 von 0 Mitbewohnern haben mitgemacht.',
      '1 von 1 Mitbewohnern hat mitgemacht.',
      '2 von 2 Mitbewohnern haben mitgemacht.',
      '5 von 5 Mitbewohnern haben mitgemacht.',
    ],
  },
  'fr': {
    'choreCarryingShare4': [
      'Aucune des 7 tâches en cours n\'est pour toi',
      '1 tâche sur 7 en cours est pour toi',
      '2 tâches sur 7 en cours sont pour toi',
      '5 tâches sur 7 en cours sont pour toi',
    ],
    'choreHouseOverdue': [
      '0 tâche en retard à la maison',
      '1 tâche en retard à la maison',
      '2 tâches en retard à la maison',
      '5 tâches en retard à la maison',
    ],
    'hubStatsItemsLeft': [
      '0 élément restant',
      '1 élément restant',
      '2 éléments restants',
      '5 éléments restants',
    ],
    'listOpenCount': [
      'Tout est fait',
      '1 restant',
      '2 restants',
      '5 restants',
    ],
    'commonItemCount': [
      'Aucun élément',
      '1 élément',
      '2 éléments',
      '5 éléments',
    ],
    'commonMember': [
      '0 membre',
      '1 membre',
      '2 membres',
      '5 membres',
    ],
    'expenseOpenBalances': [
      '0 solde à régler dans le foyer',
      '1 solde à régler dans le foyer',
      '2 soldes à régler dans le foyer',
      '5 soldes à régler dans le foyer',
    ],
    'expenseSuggestedPayments': [
      '0 paiement suggéré pour tout régler',
      '1 paiement suggéré pour tout régler',
      '2 paiements suggérés pour tout régler',
      '5 paiements suggérés pour tout régler',
    ],
    'needsYouOverdueDays': [
      '0 jour de retard',
      '1 jour de retard',
      '2 jours de retard',
      '5 jours de retard',
    ],
    'calendarDayEvents': [
      '0 événement',
      '1 événement',
      '2 événements',
      '5 événements',
    ],
    'offlineBannerSyncingCount': [
      'Synchronisation de 0 modification…',
      'Synchronisation de 1 modification…',
      'Synchronisation de 2 modifications…',
      'Synchronisation de 5 modifications…',
    ],
    'offlineBannerFailedCount': [
      'Impossible de synchroniser 0 modification',
      'Impossible de synchroniser 1 modification',
      'Impossible de synchroniser 2 modifications',
      'Impossible de synchroniser 5 modifications',
    ],
    'offlineBannerConflictCount': [
      '0 modification à vérifier',
      '1 modification à vérifier',
      '2 modifications à vérifier',
      '5 modifications à vérifier',
    ],
    'hubStatsOverdueCount': [
      '0 en retard',
      '1 en retard',
      '2 en retard',
      '5 en retard',
    ],
    'recipeServesLabel': [
      'Pour 0 pers.',
      'Pour 1 pers.',
      'Pour 2 pers.',
      'Pour 5 pers.',
    ],
    'weeklySummaryActiveMembers': [
      '0 coloc sur 0 a participé.',
      '1 coloc sur 1 a participé.',
      '2 colocs sur 2 ont participé.',
      '5 colocs sur 5 ont participé.',
    ],
  },
  'es': {
    'choreCarryingShare4': [
      'Ninguna de las 7 tareas pendientes es tuya',
      '1 de 7 tareas pendientes es tuya',
      '2 de 7 tareas pendientes son tuyas',
      '5 de 7 tareas pendientes son tuyas',
    ],
    'choreHouseOverdue': [
      '0 tareas atrasadas en casa',
      '1 tarea atrasada en casa',
      '2 tareas atrasadas en casa',
      '5 tareas atrasadas en casa',
    ],
    'hubStatsItemsLeft': [
      'Quedan 0 artículos',
      'Queda 1 artículo',
      'Quedan 2 artículos',
      'Quedan 5 artículos',
    ],
    'listOpenCount': [
      'Todo hecho',
      'Queda 1',
      'Quedan 2',
      'Quedan 5',
    ],
    'commonItemCount': [
      '0 artículos',
      '1 artículo',
      '2 artículos',
      '5 artículos',
    ],
    'commonMember': [
      '0 miembros',
      '1 miembro',
      '2 miembros',
      '5 miembros',
    ],
    'expenseOpenBalances': [
      '0 saldos pendientes en el hogar',
      '1 saldo pendiente en el hogar',
      '2 saldos pendientes en el hogar',
      '5 saldos pendientes en el hogar',
    ],
    'expenseSuggestedPayments': [
      '0 pagos sugeridos para saldar cuentas',
      '1 pago sugerido para saldar cuentas',
      '2 pagos sugeridos para saldar cuentas',
      '5 pagos sugeridos para saldar cuentas',
    ],
    'needsYouOverdueDays': [
      '0 días de retraso',
      '1 día de retraso',
      '2 días de retraso',
      '5 días de retraso',
    ],
    'calendarDayEvents': [
      '0 eventos',
      '1 evento',
      '2 eventos',
      '5 eventos',
    ],
    'offlineBannerSyncingCount': [
      'Sincronizando 0 cambios…',
      'Sincronizando 1 cambio…',
      'Sincronizando 2 cambios…',
      'Sincronizando 5 cambios…',
    ],
    'offlineBannerFailedCount': [
      'No se pudieron sincronizar 0 cambios',
      'No se pudo sincronizar 1 cambio',
      'No se pudieron sincronizar 2 cambios',
      'No se pudieron sincronizar 5 cambios',
    ],
    'offlineBannerConflictCount': [
      'Tienes 0 cambios por revisar',
      'Tienes 1 cambio por revisar',
      'Tienes 2 cambios por revisar',
      'Tienes 5 cambios por revisar',
    ],
    'hubStatsOverdueCount': [
      '0 atrasadas',
      '1 atrasada',
      '2 atrasadas',
      '5 atrasadas',
    ],
    'recipeServesLabel': [
      'Para 0',
      'Para 1',
      'Para 2',
      'Para 5',
    ],
    'weeklySummaryActiveMembers': [
      '0 de 0 miembros han colaborado.',
      '1 de 1 miembros ha colaborado.',
      '2 de 2 miembros han colaborado.',
      '5 de 5 miembros han colaborado.',
    ],
  },
  'nl': {
    'choreCarryingShare4': [
      'Geen van de 7 open klusjes is van jou',
      '1 van de 7 open klusjes is van jou',
      '2 van de 7 open klusjes zijn van jou',
      '5 van de 7 open klusjes zijn van jou',
    ],
    'choreHouseOverdue': [
      '0 klusjes te laat in huis',
      '1 klusje te laat in huis',
      '2 klusjes te laat in huis',
      '5 klusjes te laat in huis',
    ],
    'hubStatsItemsLeft': [
      'Nog 0 items',
      'Nog 1 item',
      'Nog 2 items',
      'Nog 5 items',
    ],
    'listOpenCount': [
      'Alles klaar',
      '1 te gaan',
      '2 te gaan',
      '5 te gaan',
    ],
    'commonItemCount': [
      '0 items',
      '1 item',
      '2 items',
      '5 items',
    ],
    'commonMember': [
      '0 leden',
      '1 lid',
      '2 leden',
      '5 leden',
    ],
    'expenseOpenBalances': [
      '0 openstaande saldi in het huishouden',
      '1 openstaand saldo in het huishouden',
      '2 openstaande saldi in het huishouden',
      '5 openstaande saldi in het huishouden',
    ],
    'expenseSuggestedPayments': [
      '0 voorgestelde betalingen om alles te verrekenen',
      '1 voorgestelde betaling om alles te verrekenen',
      '2 voorgestelde betalingen om alles te verrekenen',
      '5 voorgestelde betalingen om alles te verrekenen',
    ],
    'needsYouOverdueDays': [
      '0 dagen te laat',
      '1 dag te laat',
      '2 dagen te laat',
      '5 dagen te laat',
    ],
    'calendarDayEvents': [
      '0 afspraken',
      '1 afspraak',
      '2 afspraken',
      '5 afspraken',
    ],
    'offlineBannerSyncingCount': [
      '0 wijzigingen synchroniseren…',
      '1 wijziging synchroniseren…',
      '2 wijzigingen synchroniseren…',
      '5 wijzigingen synchroniseren…',
    ],
    'offlineBannerFailedCount': [
      'Kon 0 wijzigingen niet synchroniseren',
      'Kon 1 wijziging niet synchroniseren',
      'Kon 2 wijzigingen niet synchroniseren',
      'Kon 5 wijzigingen niet synchroniseren',
    ],
    'offlineBannerConflictCount': [
      '0 wijzigingen vragen je aandacht',
      '1 wijziging vraagt je aandacht',
      '2 wijzigingen vragen je aandacht',
      '5 wijzigingen vragen je aandacht',
    ],
    'hubStatsOverdueCount': [
      '0 te laat',
      '1 te laat',
      '2 te laat',
      '5 te laat',
    ],
    'recipeServesLabel': [
      'Voor 0 personen',
      'Voor 1 persoon',
      'Voor 2 personen',
      'Voor 5 personen',
    ],
    'weeklySummaryActiveMembers': [
      '0 van de 0 huisgenoten deden mee.',
      '1 van de 1 huisgenoten deed mee.',
      '2 van de 2 huisgenoten deden mee.',
      '5 van de 5 huisgenoten deden mee.',
    ],
  },
};

void main() {
  for (final lang in _languages) {
    final l = lookupAppLocalizations(Locale(lang));

    test('$lang: a count shows only its own number', () {
      final numbers = RegExp(r'(?<![\d.,])\d+(?![.,]?\d)');
      final wrong = <String>[];
      for (final e in _plurals.entries) {
        for (final n in _counts) {
          final text = e.value(l, n);
          final shown = numbers.allMatches(text).map((m) => m[0]);
          if (shown.any((s) => s != '$n')) wrong.add('${e.key}($n): $text');
        }
      }
      expect(wrong, isEmpty);
    });

    test('$lang: the main screens\' counts read as reviewed', () {
      for (final e in _main.entries) {
        expect(
          [for (final n in _counts) e.value(l, n)],
          _reviewed[lang]![e.key],
          reason: e.key,
        );
      }
    });
  }
}
