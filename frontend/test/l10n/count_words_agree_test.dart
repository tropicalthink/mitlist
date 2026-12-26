import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';

// A count of one reads as one: "1 recipe", "Für 1 Portion", "1 partagée",
// and the verb agrees with it ("1 of 3 open chores is yours").

AppLocalizations _l(String locale) => lookupAppLocalizations(Locale(locale));

void main() {
  final cases = <String, Map<String, String Function(AppLocalizations)>>{
    'en': {
      '1 chore done': (l) => l.weekStoryChoresDone(1),
      '1 thing bought': (l) => l.weekStoryItemsBought(1),
      '1 share · €5 per share': (l) =>
          l.expenseCreationSplitSharesPerShare(1, '€5'),
      '3 shares · €5 per share': (l) =>
          l.expenseCreationSplitSharesPerShare(3, '€5'),
    },
    'de': {
      'Für 1 Portion': (l) => l.recipeServesLabel(1),
      'Für 4 Portionen': (l) => l.recipeServesLabel(4),
      '1 Aufgabe erledigt': (l) => l.weekStoryChoresDone(1),
      '1 Anteil · 5 € pro Anteil': (l) =>
          l.expenseCreationSplitSharesPerShare(1, '5 €'),
    },
    'fr': {
      '1 à régler': (l) => l.expenseBalancesOpen(1),
      '1 tâche faite': (l) => l.weekStoryChoresDone(1),
      '1 part · 5 € par part': (l) =>
          l.expenseCreationSplitSharesPerShare(1, '5 €'),
      'Places gratuites utilisées : 1 sur 5': (l) => l.billingMemberUsage(1, 5),
      'Places gratuites utilisées : 3 sur 5': (l) => l.billingMemberUsage(3, 5),
    },
    'nl': {
      'Voor 1 persoon': (l) => l.recipeServesLabel(1),
      '1 klusje gedaan': (l) => l.weekStoryChoresDone(1),
      '1 aandeel · € 5 per aandeel': (l) =>
          l.expenseCreationSplitSharesPerShare(1, '€ 5'),
    },
    'es': {
      '1 pendiente': (l) => l.expenseBalancesOpen(1),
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
