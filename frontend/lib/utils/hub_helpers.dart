import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../models/activity_models.dart';
import 'calendar_days.dart';
import 'format_currency.dart';
import 'member_names.dart';

String formatActivityLine(ActivityLogModel a, AppLocalizations l10n,
    {String? currentUserId}) {
  final when = relativeDay(a.createdAt, l10n);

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
        return l10n.activityAddedManyToList(a.count, list, when);
      }
      if (name != null && list != null) {
        return l10n.activityAddedToNamedList(name, list, when);
      }
      return name != null
          ? l10n.activityAddedToList(name, when)
          : l10n.activityAddedItemToList(when);
    case 'list_item_checked':
      if (list != null && a.count > 1) {
        return l10n.activityTickedOffMany(a.count, list, when);
      }
      if (list != null && name != null) {
        return l10n.activityTickedOff(name, list, when);
      }
      return l10n.activityTickedOffMany(a.count, list ?? '', when);
    case 'expense_deleted':
      // A deletion stays visible, with what it was (D-76).
      final amount = money();
      if (name != null && amount != null) {
        return l10n.activityDeletedExpense(name, amount, when);
      }
      return l10n.activityDeletedExpenseGeneric(when);
    case 'settlement_sent':
    case 'settlement_confirmed':
    case 'settlement_declined':
      final amount = money() ?? '';
      // "from": the other side paid the person; "to": the person paid them.
      final paidThem = a.context != 'from';
      return switch (a.action) {
        'settlement_sent' => l10n.activityPaid(other(), amount, when),
        'settlement_confirmed' => paidThem
            ? l10n.activityConfirmedPaymentTo(other(), amount, when)
            : l10n.activityConfirmedPaymentFrom(amount, other(), when),
        _ => paidThem
            ? l10n.activityDeclinedPaymentTo(other(), amount, when)
            : l10n.activityDeclinedPaymentFrom(amount, other(), when),
      };
    case 'chore_skipped':
      return l10n.activitySkippedChore(name ?? '', when);
    case 'chore_rescheduled':
      final due = a.dueAt;
      if (due == null) return l10n.activitySkippedChore(name ?? '', when);
      return l10n.activityMovedChore(name ?? '',
          DateFormat.MMMEd(l10n.localeName).format(due.toLocal()), when);
    case 'chore_handed_on':
      if (a.targetUserId != null && a.targetUserId == currentUserId) {
        return l10n.activityHandedOnChoreToYou(name ?? '', when);
      }
      return l10n.activityHandedOnChore(name ?? '', other(), when);
    case 'pinwall_post_created':
      final text = name?.trim();
      return text != null && text.isNotEmpty
          ? l10n.activityPinnedNote(text, when)
          : l10n.activityPinnedNoteGeneric(when);
    case 'expense_created':
      return name != null
          ? l10n.activityLoggedExpense(name, when)
          : l10n.activityLoggedExpenseGeneric(when);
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
          when,
        );
      }
      return name != null
          ? l10n.activityEditedExpense(name, when)
          : l10n.activityEditedExpenseGeneric(when);
    case 'chore_completed':
      return name != null
          ? l10n.activityCompletedChore(name, when)
          : l10n.activityCompletedChoreGeneric(when);
    case 'recipe_added':
      return name != null
          ? l10n.activitySavedRecipe(name, when)
          : l10n.activitySavedRecipeGeneric(when);
    case 'meal_plan_created':
      return name != null
          ? l10n.activityPlannedMeal(name, when)
          : l10n.activityUpdatedMealPlan(when);
    case 'member_joined':
      // Someone who lived here before is back, not new (D-55).
      final back = a.context == 'rejoined';
      if (a.userId != null && a.userId == currentUserId) {
        return back
            ? l10n.activityYouRejoined(when)
            : l10n.activityYouJoined(when);
      }
      // The server sends the newcomer's first name as the title (empty when
      // they never gave one) and the full name as the user name.
      final who = _memberName(a) ?? l10n.activityMember;
      return back
          ? l10n.activityMemberRejoined(who, when)
          : l10n.activityMemberJoined(who, when);
    case 'member_left':
      return l10n.activityMemberLeft(
          _memberName(a) ?? l10n.activityMember, when);
    // The household's own changes (D-82, include=household): the member
    // they are about by name, the reader's own "moved out" as "you".
    case 'member_removed':
      return l10n.activityRemovedMember(target(), when);
    // "That was me" (D-83, include=member_merge).
    case 'member_claimed':
      return l10n.activityClaimedMember(target(), when);
    case 'member_merged':
      return l10n.activityMergedMember(target(), when);
    case 'member_restored':
      return l10n.activityRestoredMember(target(), when);
    case 'moved_out_asked':
      return a.targetUserId != null && a.targetUserId == currentUserId
          ? l10n.activityAskedMovedOutYou(when)
          : l10n.activityAskedMovedOut(target(), when);
    case 'still_lives_here':
      return l10n.activityStillLivesHere(when);
    case 'moved_out_withdrawn':
      return l10n.activityMovedOutWithdrawn(target(), when);
    case 'household_edited':
      final fields = (a.context ?? '').split(',');
      return fields.contains('name') && name != null && name.trim().isNotEmpty
          ? l10n.activityHouseholdRenamed(name.trim(), when)
          : l10n.activityHouseholdEdited(when);
    case 'section_edited':
      return l10n.activitySectionEdited(name ?? '', when);
    default:
      return '${a.action} \u00b7 $when';
  }
}

String? _memberName(ActivityLogModel a) => [a.title, a.userName]
    .firstWhere((n) => n != null && n.trim().isNotEmpty, orElse: () => null)
    ?.trim();

/// "today", "yesterday", "3 days ago", then the date, in the app's language.
String relativeDay(DateTime t, AppLocalizations l10n, {DateTime? now}) {
  final local = t.toLocal();
  final diff = daysBetween(local, now ?? DateTime.now());
  if (diff <= 0) return l10n.relativeToday;
  if (diff == 1) return l10n.relativeYesterday;
  if (diff < 7) return l10n.relativeDaysAgo(diff);
  return DateFormat.MMMd(l10n.localeName).format(local);
}

/// Compact "when did this happen" for the chores ledger: just now → 5h ago
/// → yesterday (the calendar day before) → Jul 4.
String choreLedgerWhen(AppLocalizations l10n, DateTime at, {DateTime? now}) {
  final current = now ?? DateTime.now();
  final diff = current.difference(at);
  if (diff.inMinutes < 60) return l10n.choreLedgerJustNow;
  final days = daysBetween(at.toLocal(), current);
  if (diff.inHours < 24 || days <= 0) {
    return l10n.choreLedgerHoursAgo(diff.inHours);
  }
  if (days == 1) return l10n.choreLedgerYesterday;
  return DateFormat.MMMd().format(at);
}

String formatUserLabel(String id, String? currentUserId, AppLocalizations l10n,
    {String? name}) {
  if (id.isNotEmpty && id == currentUserId) return l10n.activityYou;
  if (name != null && name.trim().isNotEmpty) return name.trim();
  return l10n.activityMember;
}

String avatarInitials(String label) {
  final parts = label.trim().split(RegExp(r'\s+'));
  if (parts.length >= 2) {
    return firstLetter(parts[0]) + firstLetter(parts[1]);
  }
  return firstLetter(label);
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
