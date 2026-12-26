import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/utils/hub_helpers.dart';

void main() {
  setUpAll(() => initializeDateFormatting());

  test('relative days speak the app language', () async {
    final de = await AppLocalizations.delegate.load(const Locale('de'));
    final now = DateTime.now();
    expect(relativeDay(now, de), 'heute');
    expect(relativeDay(now.subtract(const Duration(days: 1)), de), 'gestern');
    expect(
        relativeDay(now.subtract(const Duration(days: 3)), de), 'vor 3 Tagen');
  });

  test('English keeps its lower-case mid-sentence words', () async {
    final en = await AppLocalizations.delegate.load(const Locale('en'));
    final now = DateTime.now();
    expect(relativeDay(now, en), 'today');
    expect(
        relativeDay(now.subtract(const Duration(days: 2)), en), '2 days ago');
  });

  test('the day after a clock change says yesterday', () async {
    final en = await AppLocalizations.delegate.load(const Locale('en'));
    // Run under TZ=Europe/Amsterdam: 29 March 2026 is 23 hours long.
    expect(
        relativeDay(DateTime(2026, 3, 29, 12), en,
            now: DateTime(2026, 3, 30, 10)),
        'yesterday');
  });
}
