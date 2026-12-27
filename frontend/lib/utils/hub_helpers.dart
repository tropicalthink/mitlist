import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../models/activity_models.dart';
import 'calendar_days.dart';
import 'format_currency.dart';

/// What happened, in one line, without who did it and when: the feed says
/// those once for everything a person did in a row (`activityLines`).
String formatActivityLine(ActivityLogModel a, AppLocalizations l10n,
    {String? currentUserId}) {
  String? name = a.title;
  if (name == null && a.metadata is Map) {
    final m = a.metadata as Map;
    name = (m['name'] ?? m['title'] ?? m['item_name']) as String?;
  }
  final list = a.context;

  // The other side of a payment or a handed-on turn: "you" for the reader.
  String other() {
    if (a.targetUserId != null && a.targetUserId == currentUserId) {
      return l10n.activityYouObject;
    }
    final n = a.targetUserName?.trim();
    return n != null && n.isNotEmpty ? n : l10n.activityMember;
  }

  // The member a household change is about, by name.
  String target() {
    final n = a.targetUserName?.trim();
    return n != null && n.isNotEmpty ? n : l10n.activityMember;
  }

  String? money() => a.amount != null && a.currency != null
      ? formatCurrency(a.amount!, a.currency!, locale: l10n.localeName)
      : null;

  switch (a.action) {
    case 'list_item_added':
      // A run of adds by one person to one list is one line (plans/069).
      if (a.count > 1 && list != null) {
        return l10n.activityAddedManyToList(a.count, list);
      }
      if (name != null && list != null) {
        return l10n.activityAddedToNamedList(name, list);
      }
      return name != null
          ? l10n.activityAddedToList(name)
          : l10n.activityAddedItemToList;
    case 'list_item_checked':
      if (list != null && a.count > 1) {
        return l10n.activityTickedOffMany(a.count, list);
      }
      if (list != null && name != null) {
        return l10n.activityTickedOff(name, list);
      }
      return l10n.activityTickedOffMany(a.count, list ?? '');
    case 'expense_deleted':
      // A deletion stays visible, with what it was (D-76).
      final amount = money();
      if (name != null && amount != null) {
        return l10n.activityDeletedExpense(name, amount);
      }
      return l10n.activityDeletedExpenseGeneric;
    case 'settlement_sent':
    case 'settlement_confirmed':
    case 'settlement_declined':
      final amount = money() ?? '';
      // "from": the other side paid the person; "to": the person paid them.
      final paidThem = a.context != 'from';
      return switch (a.action) {
        'settlement_sent' => _begun(l10n.activityPaid(other(), amount)),
        'settlement_confirmed' => paidThem
            ? l10n.activityConfirmedPaymentTo(other(), amount)
            : l10n.activityConfirmedPaymentFrom(amount, other()),
        _ => paidThem
            ? l10n.activityDeclinedPaymentTo(other(), amount)
            : l10n.activityDeclinedPaymentFrom(amount, other()),
      };
    case 'chore_skipped':
      return l10n.activitySkippedChore(name ?? '');
    case 'chore_rescheduled':
      final due = a.dueAt;
      if (due == null) return l10n.activitySkippedChore(name ?? '');
      return l10n.activityMovedChore(
          name ?? '', DateFormat.MMMEd(l10n.localeName).format(due.toLocal()));
    case 'chore_handed_on':
      if (a.targetUserId != null && a.targetUserId == currentUserId) {
        return l10n.activityHandedOnChoreToYou(name ?? '');
      }
      return l10n.activityHandedOnChore(name ?? '', other());
    case 'cleaning_plan_started':
      return l10n.activityCleaningStarted;
    case 'cleaning_plan_changed':
      return l10n.activityCleaningChanged;
    case 'cleaning_plan_stopped':
      return l10n.activityCleaningStopped;
    case 'cleaning_plan_swapped':
      final on = a.dueAt;
      if (on == null) return l10n.activityCleaningChanged;
      // A date of the household's, at midnight UTC.
      final day = DateFormat.MMMd(l10n.localeName).format(on.toUtc());
      return a.targetUserId != null && a.targetUserId == currentUserId
          ? l10n.activityCleaningSwappedYou(day)
          : l10n.activityCleaningSwapped(day, target());
    case 'pinwall_post_created':
      final text = name?.trim();
      return text != null && text.isNotEmpty
          ? l10n.activityPinnedNote(text)
          : l10n.activityPinnedNoteGeneric;
    case 'expense_created':
      return name != null
          ? l10n.activityLoggedExpense(name)
          : l10n.activityLoggedExpenseGeneric;
    case 'expense_edited':
      // Anyone may change an expense amount (D-22); the feed says so.
      final change = a.change;
      final changed = (change?['changed'] as List?) ?? const [];
      final before = (change?['amount_before'] as num?)?.toInt();
      final after = (change?['amount_after'] as num?)?.toInt();
      final currency = change?['currency'] as String?;
      if (name != null &&
          changed.contains('amount') &&
          before != null &&
          after != null &&
          currency != null &&
          (before != after || change?['currency_before'] != null)) {
        final beforeCurrency =
            (change?['currency_before'] as String?) ?? currency;
        return l10n.activityChangedExpenseAmount(
          name,
          formatCurrency(before, beforeCurrency, locale: l10n.localeName),
          formatCurrency(after, currency, locale: l10n.localeName),
        );
      }
      return name != null
          ? l10n.activityEditedExpense(name)
          : l10n.activityEditedExpenseGeneric;
    case 'chore_completed':
      return name != null
          ? l10n.activityCompletedChore(name)
          : l10n.activityCompletedChoreGeneric;
    case 'recipe_added':
      return name != null
          ? l10n.activitySavedRecipe(name)
          : l10n.activitySavedRecipeGeneric;
    case 'meal_plan_created':
      return name != null
          ? l10n.activityPlannedMeal(name)
          : l10n.activityUpdatedMealPlan;
    case 'member_joined':
      // Someone who lived here before is back, not new (D-55).
      return a.context == 'rejoined'
          ? l10n.activityMemberRejoined
          : l10n.activityMemberJoined;
    case 'member_left':
      return l10n.activityMemberLeft;
    // The household's own changes (D-82, include=household): the member
    // they are about by name, the reader's own "moved out" as "you".
    case 'member_removed':
      return l10n.activityRemovedMember(target());
    // "That was me" (D-83, include=member_merge).
    case 'member_claimed':
      return l10n.activityClaimedMember(target());
    case 'member_merged':
      return l10n.activityMergedMember(target());
    case 'member_restored':
      return l10n.activityRestoredMember(target());
    case 'moved_out_asked':
      return a.targetUserId != null && a.targetUserId == currentUserId
          ? l10n.activityAskedMovedOutYou
          : l10n.activityAskedMovedOut(target());
    case 'still_lives_here':
      return l10n.activityStillLivesHere;
    case 'moved_out_withdrawn':
      return l10n.activityMovedOutWithdrawn(target());
    case 'household_edited':
      final fields = (a.context ?? '').split(',');
      return fields.contains('name') && name != null && name.trim().isNotEmpty
          ? l10n.activityHouseholdRenamed(name.trim())
          : l10n.activityHouseholdEdited;
    case 'section_edited':
      return l10n.activitySectionEdited(name ?? '');
    default:
      return a.action;
  }
}

/// A line may begin with "dir": it is still the beginning of a line.
String _begun(String line) =>
    line.isEmpty ? line : line[0].toUpperCase() + line.substring(1);

/// "today", "yesterday", "3 days ago", then the date, in the app's language.
String relativeDay(DateTime t, AppLocalizations l10n, {DateTime? now}) {
  final local = t.toLocal();
  final diff = daysBetween(local, now ?? DateTime.now());
  if (diff <= 0) return l10n.relativeToday;
  if (diff == 1) return l10n.relativeYesterday;
  if (diff < 7) return l10n.relativeDaysAgo(diff);
  return DateFormat.MMMd(l10n.localeName).format(local);
}

String formatUserLabel(String id, String? currentUserId, AppLocalizations l10n,
    {String? name}) {
  if (id.isNotEmpty && id == currentUserId) return l10n.activityYou;
  if (name != null && name.trim().isNotEmpty) return name.trim();
  return l10n.activityMember;
}

bool isNavigableAction(String entityType) {
  return const {
    'list',
    'expense',
    'settlement',
    'chore',
    'recipe',
    'meal_plan',
    'pinwall_post',
  }.contains(entityType);
}
