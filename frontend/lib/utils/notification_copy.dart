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
  // The server leaves params out when a copy has none (a photo-only note).
  final params = copy?['params'] == null
      ? const <String, String>{}
      : _stringMap(copy!['params']);
  final template = copy?['template'];
  final text = copy?['version'] != 1 || template is! String || params == null
      ? null
      : _textOf(l10n, template, params);
  if (text == null) {
    return NotificationText(title: fallbackTitle, body: fallbackBody);
  }
  // Which household, for someone who lives in several.
  final where = params!['where']?.trim() ?? '';
  if (where.isEmpty) return text;
  final body = text.body.endsWith('.')
      ? text.body.substring(0, text.body.length - 1)
      : text.body;
  return NotificationText(title: text.title, body: '$body · $where');
}

/// The words of a copy, or null when it lacks what they need.
NotificationText? _textOf(
    AppLocalizations l10n, String template, Map<String, String> params) {
  String? value(String key) {
    final result = params[key]?.trim();
    return result == null || result.isEmpty ? null : result;
  }

  final actor = value('actor_name');
  final group = value('group_name');
  String? money(String key) => value(key) == '0' || value('currency') == null
      ? null
      : _money(null,
          minor: value(key),
          currency: value('currency'),
          locale: l10n.localeName);
  final total = money('amount_minor');
  final payer = value('payer_name');
  final share = money('share_minor');
  // What the others owe the reader, who paid.
  final owed = money('owed_minor');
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
    case 'area_today':
      final area = value('area_names');
      if (area != null) {
        return NotificationText(
          title: l10n.notificationAreaTodayTitle,
          body: l10n.notificationAreaTodayBody(area),
        );
      }
      break;
    case 'chores_today_area':
      final chores = value('chore_names'), area = value('area_names');
      if (chores != null && area != null) {
        return NotificationText(
          title: l10n.notificationChoresTodayTitle,
          body: l10n.notificationChoresAndAreaTodayBody(chores, area),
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
        final names = itemNames ?? (count == 1 ? item : null);
        if (names != null) {
          return NotificationText(
            title: others > 0
                ? l10n.notificationListAddedSeveralTitle(actor, others, list)
                : l10n.notificationListAddedTitle(actor, list),
            body: names,
          );
        }
        return NotificationText(
          title: l10n.notificationListUpdatedTitle(list),
          body: others > 0
              ? l10n.notificationListUpdatedSeveralBody(
                  actor, others, count, list, group)
              : l10n.notificationListUpdatedManyBody(actor, count, list, group),
        );
      }
      break;
    case 'expense_created':
      final expense = value('expense_name');
      if (actor != null && expense != null && group != null) {
        if (total != null && owed != null) {
          return NotificationText(
            title: l10n.notificationExpenseNewTitle(actor, expense),
            body: l10n.notificationExpenseYouPaidBody(total, owed),
          );
        }
        if (total != null && payer != null && share != null) {
          return NotificationText(
            title: l10n.notificationExpensePaidTitle(payer, total, expense),
            body: l10n.notificationExpenseShareBody(share),
          );
        }
        // Copy from a server that did not say how much.
        return NotificationText(
          title: l10n.notificationExpenseCreatedTitle,
          body: l10n.notificationExpenseCreatedBody(actor, expense, group),
        );
      }
      break;
    case 'recurring_expense_created':
      final expense = value('expense_name');
      if (expense != null) {
        if (total != null && owed != null) {
          return NotificationText(
            title: l10n.notificationBillTitle(expense),
            body: l10n.notificationBillYouPayBody(total, owed),
          );
        }
        if (total != null && payer != null && share != null) {
          return NotificationText(
            title: l10n.notificationBillTitle(expense),
            body: l10n.notificationBillShareBody(payer, total, share),
          );
        }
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
          title: l10n.notificationSettlementPaidYouTitle(actor, amount),
          body: l10n.notificationSettlementAskBody,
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
          title: l10n.notificationMemberClaimTitle(actor),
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
          title: l10n.notificationSettlementYouPaidTitle(actor, amount),
          body: l10n.notificationSettlementAskBody,
        );
      }
      break;
    case 'settlement_confirmed':
      if (actor != null && amount != null && group != null) {
        return NotificationText(
          title: l10n.notificationSettlementConfirmedTitle(actor, amount),
          body: l10n.notificationSettlementConfirmedBody,
        );
      }
      break;
    case 'settlement_declined':
      if (actor != null && amount != null && group != null) {
        return NotificationText(
          title: l10n.notificationSettlementDeclinedTitle(actor, amount),
          body: l10n.notificationSettlementDeclinedBody(actor),
        );
      }
      break;
    case 'member_joined':
      if (actor != null && group != null) {
        return NotificationText(
          title: l10n.notificationMemberJoinedTitle(actor, group),
          body: l10n.notificationMemberJoinedBody,
        );
      }
      break;
    case 'meal_plan_changed':
      if (_meals(value('meals'), l10n) case final meals? when actor != null) {
        return NotificationText(
          title: l10n.notificationMealsTitle(actor),
          body: meals,
        );
      }
      if (actor != null && group != null) {
        return NotificationText(
          title: l10n.notificationMealPlanTitle,
          body: l10n.notificationMealPlanBody(actor, group),
        );
      }
      break;
    case 'meal_plan_changed_digest':
      if (_meals(value('meals'), l10n) case final meals? when actor != null) {
        return NotificationText(
          title: l10n.notificationMealsTitle(actor),
          body: meals,
        );
      }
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
        if (expenseNames == null) {
          return NotificationText(
            title: l10n.notificationExpensesDigestTitle,
            body: l10n.notificationExpensesDigestBody(actor, count, group),
          );
        }
        return NotificationText(
          title: l10n.notificationExpensesNewTitle(actor, count),
          body: share == null
              ? expenseNames
              : l10n.notificationExpensesShareBody(share, expenseNames),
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
  return null;
}

/// The dinners of a changed meal plan, each with its weekday where the server
/// said the day: "Lasagne (Thursday), Curry (Saturday)".
String? _meals(String? sent, AppLocalizations l10n) {
  if (sent == null) return null;
  final Object? read;
  try {
    read = jsonDecode(sent);
  } on FormatException {
    return null;
  }
  if (read is! List) return null;
  final meals = [
    for (final meal in read)
      if (meal is Map && meal['name'] is String && meal['name'] != '')
        switch (DateTime.tryParse('${meal['date'] ?? ''}')) {
          final day? =>
            '${meal['name']} (${DateFormat.EEEE(l10n.localeName).format(day)})',
          null => meal['name'] as String,
        },
  ];
  return meals.isEmpty ? null : meals.join(', ');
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
