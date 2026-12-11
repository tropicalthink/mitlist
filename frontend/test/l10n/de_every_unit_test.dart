import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';

// "Jede Monat" was wrong German: the article follows the unit's gender.
void main() {
  test('German "every" agrees with the unit', () {
    final de = lookupAppLocalizations(const Locale('de'));
    expect(de.choreEveryDays(1), 'Jeden Tag');
    expect(de.choreEveryMonths(1), 'Jeden Monat');
    expect(de.choreEveryYears(1), 'Jedes Jahr');
    expect(de.choreEveryWeeks(1), 'Jede Woche');
  });
}
