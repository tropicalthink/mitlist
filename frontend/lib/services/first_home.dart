import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_localizations.dart';
import '../models/group_models.dart';
import '../models/list_models.dart';
import '../providers/group_provider.dart';
import '../providers/list_provider.dart';
import '../router.dart' show currentGroupIdProvider;
import '../widgets/app_currency_dropdown.dart' show deviceCurrency;

/// The lines typed into the first list before it exists on the server
/// (D-79): a first launch opens the list at once and makes the guest account
/// and the household behind it. Kept on the device, so lines typed offline or
/// before the app was closed still reach the list once it exists.
abstract final class ColdStartLines {
  static const key = 'cold_start_pending_lines';

  static Future<List<String>> read() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(key) ?? const [];
  }

  static Future<void> write(List<String> lines) async {
    final prefs = await SharedPreferences.getInstance();
    if (lines.isEmpty) {
      await prefs.remove(key);
    } else {
      await prefs.setStringList(key, lines);
    }
  }
}

/// What the first list screen picks up when the cold start hands over: the
/// lines typed before the list existed (added through the list's own add
/// path, so they are recognised and pictured like any other) and what was
/// still in the add line.
class ColdStartHandoff {
  const ColdStartHandoff({
    required this.listId,
    this.lines = const [],
    this.composerText = '',
  });

  final String listId;
  final List<String> lines;
  final String composerText;
}

/// Set right before the cold start signs the new guest in; the list screen
/// for [ColdStartHandoff.listId] takes it once.
final coldStartHandoffProvider =
    StateProvider<ColdStartHandoff?>((ref) => null);

/// Where the cold start lands: the list, with nothing sliding in (the screen
/// already looked like it).
String firstListPath(String listId) =>
    '/lists/${Uri.encodeComponent(listId)}?add=1&start=1';

/// Makes a signed-in person's first household the D-79 way: "Home" (in the
/// app's language, with the device's currency and time zone) and its
/// "Groceries" list, made offline-first so it can be opened at once. Returns
/// the list. Reuses a household the person already has (a retry after the
/// household was made but the list was not).
Future<ItemList> makeFirstHome(WidgetRef ref, AppLocalizations l10n,
    {required Locale locale}) async {
  final groups = await ref.read(groupServiceProviderAsync.future);
  Group? group;
  try {
    final existing = await groups.listGroups();
    group = existing.where((g) => g.isPersonal != true).firstOrNull;
  } catch (_) {
    // Asked only to avoid a second household; creating one decides.
  }
  final made = group == null;
  group ??= await groups.createGroup(CreateGroupRequest(
    name: l10n.coldStartHouseholdName,
    currency: deviceCurrency(locale.languageCode),
  ));
  await refreshCachedGroups(ref, ensure: group);
  await ref.read(currentGroupIdProvider.notifier).set(group.id);

  final lists = await ref.read(listRepositoryProvider.future);
  if (!made) {
    try {
      await lists.refreshLists(group.id);
    } catch (_) {
      // Offline: what this device holds decides.
    }
  }
  final known = await lists.getListsByGroupOnce(group.id);
  final open = known.where((l) => !l.isArchived).toList()
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  if (open.isNotEmpty) return open.first;
  return lists.createListOfflineFirst(CreateListRequest(
    groupId: group.id,
    name: l10n.coldStartListName,
  ));
}
