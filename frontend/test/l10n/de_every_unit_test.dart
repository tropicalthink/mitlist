import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';

// "Jede Monat" was wrong German: the article follows the unit's gender.
void main() {
  test('German "every" agrees with the unit', () {
    final de = lookupAppLocalizations(const Locale('de'));
    expect(de.choreCreationEverySingular('Tag'), 'Jeden Tag');
    expect(de.choreCreationEverySingular('Monat'), 'Jeden Monat');
    expect(de.choreCreationEverySingular('Jahr'), 'Jedes Jahr');
    expect(de.choreCreationEverySingular('Woche'), 'Jede Woche');
  });
}
