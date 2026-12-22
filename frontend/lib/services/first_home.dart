import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_localizations.dart';
import '../models/group_models.dart';
import '../models/list_models.dart';
import '../providers/group_provider.dart';
import '../providers/list_provider.dart';
import '../repositories/list_repository.dart' show ListRepository;
import '../router.dart' show currentGroupIdProvider;
import '../utils/list_composer_parser.dart' show parseComposerItem;
import '../widgets/app_currency_dropdown.dart' show deviceCurrency;
import 'response_cache_interceptor.dart';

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
/// lines typed before the list existed (already written to it by
/// [writeFirstLines], so the list opens with them; it recognises and
/// pictures them like any other) and what was still in the add line.
class ColdStartHandoff {
  const ColdStartHandoff({
    required this.listId,
    this.lines = const [],
    this.itemIds = const [],
    this.composerText = '',
    this.list,
    this.items = const [],
  });

  final String listId;

  /// The list and its rows as written, read right before the hand-over: the
  /// list screen shows them on its first frame (title, lines, the shopping
  /// list's staples, the add line's focus) instead of a blank body until its
  /// own read answers. On the web that read takes long enough to flash.
  final ItemList? list;
  final List<ListItem> items;

  /// Lines still to add through the list's own add path.
  final List<String> lines;

  /// Lines already written to the list (the cold start writes them before
  /// it hands over, so the list opens with them on its first frame); the
  /// list recognises them.
  final List<String> itemIds;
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
/// Reads a provider: a widget's `ref.read` or the app's container's, for
/// work that must finish when the screen that started it has gone.
typedef ProviderReader = T Function<T>(ProviderListenable<T> provider);

Future<ItemList> makeFirstHome(ProviderReader read, AppLocalizations l10n,
    {required Locale locale}) async {
  final groups = await read(groupServiceProviderAsync.future);
  // Only the server's own answer says there is none yet: a read that fails,
  // or a copy saved before the household was made, would make a second one
  // after the answer to making the first was lost. A failure is the caller's
  // to try again.
  final existing =
      await ResponseCacheInterceptor.liveOnly(() => groups.listGroups());
  var group = existing.where((g) => g.isPersonal != true).firstOrNull;
  final made = group == null;
  group ??= await groups.createGroup(CreateGroupRequest(
    name: l10n.coldStartHouseholdName,
    currency: deviceCurrency(locale.languageCode),
  ));
  await read(refreshCachedGroupsProvider)(ensure: group);
  await read(currentGroupIdProvider.notifier).set(group.id);

  final lists = await read(listRepositoryProvider.future);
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

/// Writes the lines typed on the cold start into the first list, in order,
/// once each (a repeat adds nothing), as the list's own add line would:
/// "2 kg rice" is two kilos of rice. They go out with the list's next sync
/// like anything added on it. Answers the new items' ids.
/// Writes one line typed on the cold start to [listId]; null for a line
/// with no name.
Future<String?> writeFirstLine(
  ListRepository repo,
  String listId,
  String line, {
  String? addedBy,
}) async {
  final parsed = parseComposerItem(line);
  if (parsed.name.trim().isEmpty) return null;
  final item = await repo.createItemOfflineFirst(
    listId,
    CreateListItemRequest(
      name: parsed.name,
      quantity: parsed.quantity,
      unit: parsed.unit,
    ),
    // The list recognises them (and sends them) once it is open.
    deferImmediateSync: true,
    addedBy: addedBy,
  );
  return item.id;
}

Future<List<String>> writeFirstLines(
  ListRepository repo,
  String listId,
  List<String> lines, {
  String? addedBy,
}) async {
  if (lines.isEmpty) return const [];
  final seen = <String>{};
  final ids = <String>[];
  for (final line in lines) {
    final parsed = parseComposerItem(line);
    if (parsed.name.trim().isEmpty) continue;
    if (!seen.add(parsed.name.trim().toLowerCase())) continue;
    final item = await repo.createItemOfflineFirst(
      listId,
      CreateListItemRequest(
        name: parsed.name,
        quantity: parsed.quantity,
        unit: parsed.unit,
      ),
      // The list recognises them (and sends them) once it is open.
      deferImmediateSync: true,
      addedBy: addedBy,
    );
    ids.add(item.id);
  }
  return ids;
}
