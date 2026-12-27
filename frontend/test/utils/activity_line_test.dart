import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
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
    expect(
        formatActivityLine(a, en), 'Changed Groceries from €30.00 to €42.00');
    // German money has a no-break space before the sign.
    expect(
      formatActivityLine(a, de),
      'Groceries von ${formatCurrency(3000, 'EUR', locale: 'de')} auf '
      '${formatCurrency(4200, 'EUR', locale: 'de')} geändert',
    );
  });

  test('any other edit says it was edited', () {
    final a = _edit({
      'changed': ['description'],
      'amount_before': 3000,
      'amount_after': 3000,
      'currency': 'EUR',
    });
    expect(formatActivityLine(a, en), 'Edited Groceries');
  });

  test('a currency change shows both currencies', () {
    final a = _edit({
      'changed': ['amount'],
      'amount_before': 3000,
      'amount_after': 3000,
      'currency': 'USD',
      'currency_before': 'EUR',
    });
    expect(
        formatActivityLine(a, en), 'Changed Groceries from €30.00 to \$30.00');
  });

  group('the feed says what happened (plans/069)', () {
    setUpAll(() => initializeDateFormatting('en'));

    ActivityLogModel ev(String type, Map<String, dynamic> extra) =>
        ActivityLogModel.fromJson({
          'id': 'x1',
          'group_id': 'g1',
          'type': type,
          'user_id': 'u2',
          'user_name': 'Sam Okafor',
          'entity_type': 'list',
          'entity_id': 'l1',
          'created_at': DateTime.now().toUtc().toIso8601String(),
          ...extra,
        });

    test('a run of adds or ticks is one line', () {
      final adds = ev('list_item_added',
          {'title': 'Milk', 'context': 'Groceries', 'count': 8});
      expect(formatActivityLine(adds, en), 'Added 8 things to Groceries');
      expect(formatActivityLine(adds, de), '8 Sachen zu Groceries hinzugefügt');
      final ticks = ev('list_item_checked',
          {'title': 'Milk', 'context': 'Groceries', 'count': 6});
      expect(formatActivityLine(ticks, en), 'Ticked off 6 things on Groceries');
      final tick =
          ev('list_item_checked', {'title': 'Milk', 'context': 'Groceries'});
      expect(formatActivityLine(tick, en), 'Ticked off Milk on Groceries');
      // One add still names the thing.
      expect(
          formatActivityLine(
              ev('list_item_added', {'title': 'Milk', 'context': 'Groceries'}),
              en),
          'Added Milk to Groceries');
    });

    test('a deleted expense stays, with what it was', () {
      final a = ev('expense_deleted', {
        'title': 'Groceries',
        'entity_type': 'expense',
        'amount': 4200,
        'currency': 'EUR',
      });
      expect(formatActivityLine(a, en), 'Deleted Groceries (€42.00)');
    });

    test('payments name the other side, "you" for the reader', () {
      final sent = ev('settlement_sent', {
        'entity_type': 'settlement',
        'context': 'to',
        'amount': 2000,
        'currency': 'EUR',
        'target_user_id': 'u1',
        'target_user_name': 'Alex Chen',
      });
      expect(formatActivityLine(sent, en), 'Paid Alex Chen €20.00');
      expect(
          formatActivityLine(sent, en, currentUserId: 'u1'), 'Paid you €20.00');
      final confirmed = ev('settlement_confirmed', {
        'entity_type': 'settlement',
        'context': 'from',
        'amount': 2000,
        'currency': 'EUR',
        'target_user_id': 'u3',
        'target_user_name': 'Kim Lee',
      });
      expect(
          formatActivityLine(confirmed, en), 'Confirmed €20.00 from Kim Lee');
      final declined = ev('settlement_declined', {
        'entity_type': 'settlement',
        'context': 'to',
        'amount': 2000,
        'currency': 'EUR',
        'target_user_id': 'u3',
        'target_user_name': 'Kim Lee',
      });
      expect(
          formatActivityLine(declined, en), 'Declined paying Kim Lee €20.00');
    });

    test('chore turns skipped, moved and handed on', () {
      expect(
          formatActivityLine(
              ev('chore_skipped', {'title': 'Bins', 'entity_type': 'chore'}),
              en),
          'Skipped Bins');
      final moved = ev('chore_rescheduled', {
        'title': 'Bins',
        'entity_type': 'chore',
        'due_at': DateTime(2026, 12, 19, 12).toUtc().toIso8601String(),
      });
      expect(formatActivityLine(moved, en), 'Moved Bins to Sat, Dec 19');
      final handed = ev('chore_handed_on', {
        'title': 'Bins',
        'entity_type': 'chore',
        'target_user_id': 'u1',
        'target_user_name': 'Alex Chen',
      });
      expect(formatActivityLine(handed, en), 'Handed Bins to Alex Chen');
      expect(formatActivityLine(handed, en, currentUserId: 'u1'),
          'Handed Bins to you');
    });

    test('the cleaning plan made, changed, stopped, and a week swapped', () {
      String line(String type, [Map<String, dynamic> more = const {}]) =>
          formatActivityLine(
              ev(type, {'entity_type': 'cleaning_plan', 'title': '', ...more}),
              en,
              currentUserId: 'u1');
      expect(line('cleaning_plan_started'), 'Made a cleaning plan');
      expect(line('cleaning_plan_changed'), 'Changed the cleaning plan');
      expect(line('cleaning_plan_stopped'), 'Stopped the cleaning plan');
      final swap = {
        'due_at': DateTime.utc(2026, 12, 21).toIso8601String(),
        'target_user_id': 'u2',
        'target_user_name': 'Alex Chen',
      };
      expect(line('cleaning_plan_swapped', swap),
          'Swapped the week of Dec 21 with Alex Chen');
      expect(line('cleaning_plan_swapped', {...swap, 'target_user_id': 'u1'}),
          'Swapped the week of Dec 21 with you');
    });

    test('a pinned note shows its start', () {
      expect(
          formatActivityLine(
              ev('pinwall_post_created', {
                'title': 'Bins go out tomorrow',
                'entity_type': 'pinwall_post'
              }),
              en),
          'Pinned a note: Bins go out tomorrow');
      expect(
          formatActivityLine(
              ev('pinwall_post_created', {'entity_type': 'pinwall_post'}), en),
          'Pinned a note');
    });

    test('the saved copy reads back the same line', () {
      final a = ev('settlement_sent', {
        'entity_type': 'settlement',
        'context': 'to',
        'amount': 2000,
        'currency': 'EUR',
        'target_user_id': 'u1',
        'target_user_name': 'Alex Chen',
        'count': 1,
      });
      final back = ActivityLogModel.fromJson(a.toJson());
      expect(formatActivityLine(back, en), formatActivityLine(a, en));
      final edit = _edit({
        'changed': ['amount'],
        'amount_before': 3000,
        'amount_after': 4200,
        'currency': 'EUR',
      });
      expect(formatActivityLine(ActivityLogModel.fromJson(edit.toJson()), en),
          'Changed Groceries from €30.00 to €42.00');
    });
  });
}
