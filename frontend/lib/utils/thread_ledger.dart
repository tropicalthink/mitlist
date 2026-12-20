import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// The ends of threads a person has been told (plan 072, law 8: "said where
/// the origin lives, once"): pref `thread_told:<userId>`, keys such as
/// `meal_in:<mealPlanId>` or `leftovers:<cookId>`. Kept to the newest
/// [keep], which is far more than a household's threads in a month.
abstract final class ThreadLedger {
  static const int keep = 200;

  static String prefKey(String userId) => 'thread_told:$userId';

  /// Which of [keys] [userId] was already told.
  static Set<String> toldOf(
      SharedPreferences prefs, String userId, Iterable<String> keys) {
    final told = prefs.getStringList(prefKey(userId)) ?? const [];
    final wanted = keys.toSet();
    return {
      for (final k in told)
        if (wanted.contains(k)) k,
    };
  }

  /// Records [keys] as told to [userId].
  static Future<void> markTold(
      SharedPreferences prefs, String userId, Iterable<String> keys) async {
    final add = keys.toList();
    if (add.isEmpty) return;
    final told = [...?prefs.getStringList(prefKey(userId))];
    for (final k in add) {
      told
        ..remove(k)
        ..add(k);
    }
    final kept = told.length > keep ? told.sublist(told.length - keep) : told;
    await prefs.setStringList(prefKey(userId), kept);
  }
}

/// A shop's expense waiting to be told on Money (plan 072, thread 2): the
/// list's "Split this shop" made [expenseId] from [listName] at [at]. Money
/// reads it the next time it opens, rolls the balance from where it was
/// before the expense, names the shop under it, and lets it go.
class ShopThreadNote {
  const ShopThreadNote({
    required this.expenseId,
    required this.listName,
    required this.at,
  });

  final String expenseId;
  final String listName;
  final DateTime at;

  /// A note older than this is history: Money says nothing about it.
  static const Duration window = Duration(days: 7);

  static String prefKey(String userId, String groupId) =>
      'shop_thread:$userId:$groupId';

  static Future<void> save(
    SharedPreferences prefs, {
    required String userId,
    required String groupId,
    required ShopThreadNote note,
  }) =>
      prefs.setString(
        prefKey(userId, groupId),
        jsonEncode({
          'expense_id': note.expenseId,
          'list': note.listName,
          'at': note.at.toUtc().toIso8601String(),
        }),
      );

  /// The note waiting in [groupId], or null (none, unreadable, or older
  /// than [window]).
  static ShopThreadNote? read(
    SharedPreferences prefs, {
    required String userId,
    required String groupId,
    required DateTime now,
  }) {
    final raw = prefs.getString(prefKey(userId, groupId));
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final note = ShopThreadNote(
        expenseId: json['expense_id'] as String,
        listName: json['list'] as String? ?? '',
        at: DateTime.parse(json['at'] as String).toLocal(),
      );
      if (note.expenseId.isEmpty || now.difference(note.at) > window) {
        return null;
      }
      return note;
    } catch (_) {
      return null;
    }
  }

  static Future<void> clear(
          SharedPreferences prefs, String userId, String groupId) =>
      prefs.remove(prefKey(userId, groupId));
}

/// The person's balance in a household as Money last showed it (plan 072,
/// thread 4): pref `balance_seen:<userId>:<groupId>`, in minor units, with
/// whom it was owed. A balance that was not zero then and is zero now
/// reached even while Money was closed (a payment confirmed on the other
/// phone): the two inks meet the next time Money opens, on each phone.
class BalanceSeen {
  const BalanceSeen({required this.cents, this.withIds = const {}});

  final int cents;

  /// Whom it was owed to or by while it was not zero.
  final Set<String> withIds;

  static String prefKey(String userId, String groupId) =>
      'balance_seen:$userId:$groupId';

  static BalanceSeen? read(
      SharedPreferences prefs, String userId, String groupId) {
    final raw = prefs.getString(prefKey(userId, groupId));
    if (raw == null) return null;
    final parts = raw.split('|');
    final cents = int.tryParse(parts.first);
    if (cents == null) return null;
    return BalanceSeen(
      cents: cents,
      withIds: parts.length < 2 || parts[1].isEmpty
          ? const {}
          : parts[1].split(',').toSet(),
    );
  }

  static Future<void> write(SharedPreferences prefs, String userId,
      String groupId, BalanceSeen seen) {
    final ids =
        seen.cents == 0 ? '' : (seen.withIds.toList()..sort()).join(',');
    return prefs.setString(prefKey(userId, groupId), '${seen.cents}|$ids');
  }

  /// Whether the balance reached even since [before] was seen: then with
  /// whom it was even.
  static Set<String>? evenSince(BalanceSeen? before, int nowCents) =>
      before != null && before.cents != 0 && nowCents == 0
          ? before.withIds
          : null;
}
