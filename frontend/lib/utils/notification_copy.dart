import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../models/weekly_summary_models.dart';
import 'format_currency.dart';
import 'week_story_text.dart';

class NotificationText {
  const NotificationText({required this.title, required this.body});

  final String title;
  final String body;
}

NotificationText resolveNotificationText({
  required AppLocalizations l10n,
  required String fallbackTitle,
  required String fallbackBody,
  required dynamic data,
}) {
  final payload = _asMap(data);
  final copy = _asMap(payload?['copy']);
  if (copy == null || copy['version'] != 1) {
    return NotificationText(title: fallbackTitle, body: fallbackBody);
  }
  final template = copy['template'];
  // The server leaves params out when a copy has none (a photo-only note).
  final params = copy['params'] == null
      ? const <String, String>{}
      : _stringMap(copy['params']);
  if (template is! String || params == null) {
    return NotificationText(title: fallbackTitle, body: fallbackBody);
  }

  String? value(String key) {
    final result = params[key]?.trim();
    return result == null || result.isEmpty ? null : result;
  }

  final actor = value('actor_name');
  final group = value('group_name');
  final amount = _money(
    value('amount'),
    minor: value('amount_minor'),
    currency: value('currency'),
    locale: l10n.localeName,
  );
  switch (template) {
    case 'chore_due_soon':
      final chore = value('chore_name');
      if (chore != null) {
        return NotificationText(
          title: l10n.notificationChoreDueSoonTitle,
          body: l10n.notificationChoreDueSoonBody(chore),
        );
      }
      break;
    case 'chore_due_today':
      final chore = value('chore_name');
      if (chore != null) {
        return NotificationText(
          title: l10n.notificationChoreDueTodayTitle,
          body: l10n.notificationChoreDueTodayBody(chore),
        );
      }
      break;
    case 'chores_today':
      final chores = value('chore_names');
      if (chores != null) {
        return NotificationText(
          title: l10n.notificationChoresTodayTitle,
          body: l10n.notificationChoresTodayBody(chores),
        );
      }
      break;
    case 'chore_overdue':
      final chore = value('chore_name');
      if (chore != null) {
        return NotificationText(
          title: l10n.notificationChoreOverdueTitle,
          body: l10n.notificationChoreOverdueBody(chore),
        );
      }
      break;
    case 'list_items_added':
      final list = value('list_name');
      final item = value('last_item_name');
      final itemNames = value('item_names');
      final count = int.tryParse(value('item_count') ?? '');
      // A big household's hourly digest can carry several people's additions.
      final others = int.tryParse(value('other_actors') ?? '') ?? 0;
      if (actor != null &&
          list != null &&
          item != null &&
          group != null &&
          count != null &&
          count > 0) {
        final String body;
        if (others > 0) {
          body = itemNames != null
              ? l10n.notificationListUpdatedSeveralNamesBody(
                  actor, others, count, list, group, itemNames)
              : l10n.notificationListUpdatedSeveralBody(
                  actor, others, count, list, group);
        } else if (count == 1) {
          body = l10n.notificationListUpdatedOneBody(actor, item, list, group);
        } else if (itemNames != null) {
          body = l10n.notificationListUpdatedManyNamesBody(
              actor, count, list, group, itemNames);
        } else {
          body =
              l10n.notificationListUpdatedManyBody(actor, count, list, group);
        }
        return NotificationText(
          title: l10n.notificationListUpdatedTitle(list),
          body: body,
        );
      }
      break;
    case 'expense_created':
      final expense = value('expense_name');
      if (actor != null && expense != null && group != null) {
        return NotificationText(
          title: l10n.notificationExpenseCreatedTitle,
          body: l10n.notificationExpenseCreatedBody(actor, expense, group),
        );
      }
      break;
    case 'recurring_expense_created':
      final expense = value('expense_name');
      if (expense != null) {
        return NotificationText(
          title: l10n.notificationRecurringExpenseTitle,
          body: l10n.notificationRecurringExpenseBody(expense),
        );
      }
      break;
    case 'recurring_expense_paused':
      final expense = value('expense_name');
      if (expense != null) {
        return NotificationText(
          title: l10n.notificationRecurringExpensePausedTitle,
          body: value('reason') == 'currency'
              ? l10n.notificationRecurringExpensePausedCurrency(expense)
              : l10n.notificationRecurringExpensePausedMemberLeft(expense),
        );
      }
      break;
    case 'settlement_requested_paid_you':
      if (actor != null && amount != null && group != null) {
        return NotificationText(
          title: l10n.notificationSettlementRequestTitle,
          body: l10n.notificationSettlementPaidYouBody(actor, amount, group),
        );
      }
      break;
    case 'settlement_counterparty_left':
      final other = value('other_name');
      if (actor != null && other != null && amount != null && group != null) {
        return NotificationText(
          title: l10n.notificationSettlementRequestTitle,
          body: l10n.notificationSettlementMemberLeftBody(
              actor, other, amount, group),
        );
      }
      break;
    case 'stay_ending_you':
      if (group != null) {
        return NotificationText(
          title: l10n.notificationStayEndingYouTitle,
          body: l10n.notificationStayEndingYouBody(group),
        );
      }
      break;
    case 'stay_ending_housemate':
      if (actor != null && group != null) {
        return NotificationText(
          title: l10n.notificationStayEndingHousemateTitle(actor),
          body: l10n.notificationStayEndingHousemateBody(actor, group),
        );
      }
      break;
    case 'moved_out_asked':
      final leavesOn = DateTime.tryParse(value('leaves_on') ?? '');
      if (actor != null && group != null && leavesOn != null) {
        return NotificationText(
          title: l10n.notificationMovedOutTitle(group),
          body: l10n.notificationMovedOutBody(
              actor, group, DateFormat.MMMd(l10n.localeName).format(leavesOn)),
        );
      }
      break;
    case 'member_claim_asked':
      final guest = value('guest_name');
      if (actor != null && guest != null && group != null) {
        return NotificationText(
          title: l10n.notificationMemberClaimTitle(guest, actor),
          body: l10n.notificationMemberClaimBody(actor, guest, group),
        );
      }
      break;
    case 'member_claim_you':
      if (actor != null && group != null) {
        return NotificationText(
          title: l10n.notificationMemberClaimYouTitle,
          body: l10n.notificationMemberClaimYouBody(actor, group),
        );
      }
      break;
    case 'settlement_requested_you_paid':
      if (actor != null && amount != null && group != null) {
        return NotificationText(
          title: l10n.notificationSettlementRequestTitle,
          body: l10n.notificationSettlementYouPaidBody(actor, amount, group),
        );
      }
      break;
    case 'settlement_confirmed':
      if (actor != null && amount != null && group != null) {
        return NotificationText(
          title: l10n.notificationSettlementConfirmedTitle,
          body: l10n.notificationSettlementConfirmedBody(actor, amount, group),
        );
      }
      break;
    case 'settlement_declined':
      if (actor != null && amount != null && group != null) {
        return NotificationText(
          title: l10n.notificationSettlementDeclinedTitle,
          body: l10n.notificationSettlementDeclinedBody(actor, amount, group),
        );
      }
      break;
    case 'meal_plan_changed':
      if (actor != null && group != null) {
        return NotificationText(
          title: l10n.notificationMealPlanTitle,
          body: l10n.notificationMealPlanBody(actor, group),
        );
      }
      break;
    case 'meal_plan_changed_digest':
      final itemNames = value('item_names');
      final count = int.tryParse(value('change_count') ?? '');
      if (actor != null && group != null && count != null && count > 1) {
        return NotificationText(
          title: l10n.notificationMealPlanTitle,
          body: itemNames == null
              ? l10n.notificationMealPlanDigestBody(actor, count, group)
              : l10n.notificationMealPlanDigestNamesBody(
                  actor, count, group, itemNames),
        );
      }
      break;
    case 'expenses_created_digest':
      final expenseNames = value('expense_names');
      final count = int.tryParse(value('expense_count') ?? '');
      if (actor != null && group != null && count != null && count > 1) {
        return NotificationText(
          title: l10n.notificationExpensesDigestTitle,
          body: expenseNames == null
              ? l10n.notificationExpensesDigestBody(actor, count, group)
              : l10n.notificationExpensesDigestNamesBody(
                  actor, count, group, expenseNames),
        );
      }
      break;
    case 'weekly_week':
      int n(String key) => int.tryParse(value(key) ?? '') ?? 0;
      List<WeekBill> bills = const [];
      try {
        final raw = jsonDecode(value('bills') ?? '[]');
        if (raw is List) {
          bills = [
            for (final b in raw)
              if (WeekBill.fromJson(b) case final bill?) bill,
          ];
        }
      } on FormatException {
        bills = const [];
      }
      final body = weekStoryBody(
        WeekStory(
          choresDone: n('chores_done'),
          itemsBought: n('items_bought'),
          mealsHad: n('meals_had'),
          choresAhead: n('chores_ahead'),
          mealsAhead: n('meals_ahead'),
          billsAhead: bills,
        ),
        l10n,
        clock.now(),
      );
      if (body.isNotEmpty) {
        return NotificationText(
          title: group != null
              ? l10n.weekStoryGroupTitle(group)
              : l10n.weekStoryTitle,
          body: body,
        );
      }
      break;
    case 'weekly_digest':
      final count = int.tryParse(value('activity_count') ?? '');
      if (count != null && count >= 0) {
        return NotificationText(
          title: l10n.notificationWeeklyDigestTitle,
          // Copy from a server that named no household.
          body: group == null
              ? l10n.notificationWeeklyDigestBody(count)
              : l10n.notificationWeeklyDigestGroupBody(group, count),
        );
      }
      break;
    case 'pinwall_reminder':
      // A note can be just a photo: no text, still a reminder.
      return NotificationText(
        title: l10n.notificationPinwallReminderTitle,
        body: value('content') ?? l10n.pinwallPhotoNote,
      );
    case 'list_reminder':
      final list = value('list_name');
      final count = int.tryParse(value('item_count') ?? '');
      if (list != null) {
        return NotificationText(
          title: l10n.notificationListReminderTitle,
          body: l10n.notificationListReminderBody(list, count ?? 0),
        );
      }
      break;
  }
  return NotificationText(title: fallbackTitle, body: fallbackBody);
}

Map<String, dynamic>? _asMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.cast<String, dynamic>();
  if (value is String) {
    try {
      final decoded = jsonDecode(value);
      if (decoded is Map) return decoded.cast<String, dynamic>();
    } catch (_) {
      return null;
    }
  }
  return null;
}

Map<String, String>? _stringMap(dynamic value) {
  final map = _asMap(value);
  if (map == null) return null;
  final result = <String, String>{};
  for (final entry in map.entries) {
    if (entry.value is! String) return null;
    result[entry.key] = entry.value as String;
  }
  return result;
}

/// An amount as money in the reader's language. Servers send minor units and
/// the currency code; older ones sent only "20.00 EUR", which is read back
/// into the same parts. Anything else is shown as sent.
String? _money(
  String? sent, {
  String? minor,
  String? currency,
  required String locale,
}) {
  final cents = int.tryParse(minor ?? '');
  if (cents != null && currency != null) {
    return formatCurrency(cents, currency, locale: locale);
  }
  if (sent == null) return null;
  final legacy = RegExp(r'^(-?\d+(?:\.\d{1,2})?) ([A-Z]{3})$').firstMatch(sent);
  if (legacy == null) return sent;
  final major = double.parse(legacy.group(1)!);
  return formatCurrency(
    (major * 100).round(),
    legacy.group(2)!,
    locale: locale,
  );
}
