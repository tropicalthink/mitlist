import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_language.dart';
import '../l10n/app_localizations.dart';
import '../models/group_models.dart';
import '../models/list_models.dart';
import '../providers/group_provider.dart';
import '../providers/list_provider.dart';
import '../providers/locale_provider.dart';
import '../repositories/list_repository.dart' show ListRepository;
import '../router.dart' show currentGroupIdProvider;
import '../utils/list_composer_parser.dart' show parseAddLine;
import '../widgets/app_currency_dropdown.dart' show deviceCurrency;
import '../widgets/list/list_composer_bar.dart' show SuggestionPicker;
import 'response_cache_interceptor.dart';
import 'scan/household_suggestion_engine.dart';
import 'server_language_sync.dart' show effectiveLanguageCode;

/// The lines typed into the first list before it exists on the server
/// (D-79): a first launch opens the list at once and makes the guest account
/// and the household behind it. Kept on the device, so lines typed offline or
/// before the app was closed still reach the list once it exists.
abstract final class ColdStartLines {
  static const key = 'cold_start_pending_lines';

  /// The user id of the guest the lines were typed for, once it exists.
  static const ownerKey = 'cold_start_pending_lines_owner';

  /// Records that the lines are [userId]'s: the guest made for them exists,
  /// so a later launch signed in as them may finish what a kill cut short,
  /// and nobody else's list takes them.
  static Future<void> own(String userId) async =>
      (await SharedPreferences.getInstance()).setString(ownerKey, userId);

  /// The person headed for an invite or their own account: the lines are no
  /// longer that guest's to put on a list.
  static Future<void> disown() async =>
      (await SharedPreferences.getInstance()).remove(ownerKey);

  static Future<String?> owner() async =>
      (await SharedPreferences.getInstance()).getString(ownerKey);

  /// The lines [userId]'s new household may take: theirs, or typed before
  /// anyone had an account here.
  static Future<List<String>> readFor(String? userId) async {
    final of = await owner();
    return of == null || of == userId ? read() : const [];
  }

  /// Every line has reached a list.
  static Future<void> done() async {
    await write(const []);
    await disown();
  }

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

/// The cold start's add line itself, which the list goes on with: the same
/// field (by its key), words and focus. A field of the list's own would open
/// a new connection to the keyboard, and letters typed while that happens
/// are lost, in a browser for good.
class HandedAddLine {
  final key = GlobalKey(debugLabel: 'first list add line');
  final text = TextEditingController();
  final focus = FocusNode();
  final picker = SuggestionPicker();
  final tapGroup = Object();
  bool _taken = false;
  bool _disposed = false;

  /// The list's from here on, to dispose too; false when it is gone already.
  bool take() => !_disposed && (_taken = true);

  /// The cold start is done with it.
  void leave() {
    if (!_taken) dispose();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    text.dispose();
    focus.dispose();
    picker.dispose();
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
    this.suggestions,
    this.addLine,
    this.editItemId,
  });

  /// The line whose words were tapped before the list could edit it: the
  /// list opens with it being edited.
  final String? editItemId;

  /// The add line, moved over as it is; the list makes its own without one.
  final HandedAddLine? addLine;

  final String listId;

  /// What was being suggested for [composerText]: the list goes on from it,
  /// so the lines under the add line do not blink at the hand-over.
  final HouseholdSuggestionEngine? suggestions;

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
  return _firstListOf(await read(listRepositoryProvider.future), group.id, l10n,
      refresh: !made);
}

/// [groupId]'s newest open list, else a new "Groceries".
Future<ItemList> _firstListOf(
    ListRepository lists, String groupId, AppLocalizations l10n,
    {required bool refresh}) async {
  if (refresh) {
    try {
      await lists.refreshLists(groupId);
    } catch (_) {
      // Offline: what this device holds decides.
    }
  }
  final known = await lists.getListsByGroupOnce(groupId);
  final open = known.where((l) => !l.isArchived).toList()
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  if (open.isNotEmpty) return open.first;
  return lists.createListOfflineFirst(CreateListRequest(
    groupId: groupId,
    name: l10n.coldStartListName,
  ));
}

/// At launch, signed in as [userId]: finishes a cold start the app was
/// killed in after the household existed but before every typed line was on
/// its list. A line already there is not written again (the kill can fall
/// between a write and its record). Without a household yet, onboarding makes
/// it and takes the lines.
Future<void> placeKeptFirstLines(ProviderReader read, String userId) async {
  if (await ColdStartLines.owner() != userId) return;
  final lines = await ColdStartLines.read();
  if (lines.isEmpty) return;
  final homes = [
    for (final g in await read(cachedGroupsProvider.future))
      if (g.isPersonal != true) g,
  ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  if (homes.isEmpty) return;
  await read(localeProvider.notifier).ready;
  final l10n = appLocalizationsFor(Locale(effectiveLanguageCode(
    read(localeProvider),
    WidgetsBinding.instance.platformDispatcher.locales,
  )));
  final repo = await read(listRepositoryProvider.future);
  final list = await _firstListOf(repo, homes.first.id, l10n, refresh: true);
  final there = [
    for (final i in (await repo.getListWithItemsOnce(list.id)).items)
      i.name.trim().toLowerCase(),
  ];
  final typed = <String>{};
  for (final (i, line) in lines.indexed) {
    final parsed = parseAddLine(line);
    final name = parsed.name.trim().toLowerCase();
    // As [writeFirstLines]: typed twice it is one line, unless with another
    // amount.
    final repeat =
        !typed.add(name) && parsed.quantity == 1 && parsed.unit.isEmpty;
    if (!there.remove(name) && !repeat) {
      await writeFirstLine(repo, list.id, line,
          addedBy: userId, deferImmediateSync: false);
    }
    await ColdStartLines.write(lines.sublist(i + 1));
  }
  await ColdStartLines.done();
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
  bool deferImmediateSync = true,
}) async {
  final parsed = parseAddLine(line);
  if (parsed.name.trim().isEmpty) return null;
  final item = await repo.createItemOfflineFirst(
    listId,
    CreateListItemRequest(
      name: parsed.name,
      quantity: parsed.quantity,
      unit: parsed.unit,
      note: parsed.note,
    ),
    // The list recognises them (and sends them) once it is open.
    deferImmediateSync: deferImmediateSync,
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
    final parsed = parseAddLine(line);
    if (parsed.name.trim().isEmpty) continue;
    final bare = parsed.quantity == 1 && parsed.unit.isEmpty;
    final name = parsed.name.trim().toLowerCase();
    // "2 milk" after "milk" is another amount, not a repeat.
    if (!seen.add(name) && bare) continue;
    final item = await repo.createItemOfflineFirst(
      listId,
      CreateListItemRequest(
        name: parsed.name,
        quantity: parsed.quantity,
        unit: parsed.unit,
        note: parsed.note,
      ),
      // The list recognises them (and sends them) once it is open.
      deferImmediateSync: true,
      addedBy: addedBy,
    );
    ids.add(item.id);
  }
  return ids;
}
