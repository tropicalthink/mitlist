import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
import 'first_lines.dart';
import 'response_cache_interceptor.dart';
import 'server_language_sync.dart' show effectiveLanguageCode;

export 'first_lines.dart';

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
