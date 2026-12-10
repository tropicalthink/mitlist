import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/activity_models.dart';
import 'package:mitlist/utils/format_currency.dart';
import 'package:mitlist/utils/hub_helpers.dart';

ActivityLogModel _edit(Map<String, dynamic> change,
        {String? title = 'Groceries'}) =>
    ActivityLogModel.fromJson({
      'id': 'ee1',
      'group_id': 'g1',
      'type': 'expense_edited',
      if (title != null) 'title': title,
      'user_id': 'u2',
      'user_name': 'Jonas',
      'entity_type': 'expense',
      'entity_id': 'e1',
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'change': change,
    });

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final de = lookupAppLocalizations(const Locale('de'));

  test('an amount change says from what to what (D-22)', () {
    final a = _edit({
      'changed': ['amount'],
      'amount_before': 3000,
      'amount_after': 4200,
      'currency': 'EUR',
    });
    expect(formatActivityLine(a, en),
        'Changed Groceries from €30.00 to €42.00 · today');
    // German money has a no-break space before the sign.
    expect(
      formatActivityLine(a, de),
      'Groceries von ${formatCurrency(3000, 'EUR', locale: 'de')} auf '
      '${formatCurrency(4200, 'EUR', locale: 'de')} geändert · heute',
    );
  });

  test('any other edit says it was edited', () {
    final a = _edit({
      'changed': ['description'],
      'amount_before': 3000,
      'amount_after': 3000,
      'currency': 'EUR',
    });
    expect(formatActivityLine(a, en), 'Edited Groceries · today');
  });

  test('a currency change shows both currencies', () {
    final a = _edit({
      'changed': ['amount'],
      'amount_before': 3000,
      'amount_after': 3000,
      'currency': 'USD',
      'currency_before': 'EUR',
    });
    expect(formatActivityLine(a, en),
        'Changed Groceries from €30.00 to \$30.00 · today');
  });
}
