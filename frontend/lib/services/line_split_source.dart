import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/grocery_provider.dart';
import '../providers/list_provider.dart'
    show appDatabaseProvider, grocerySeedProvider;
import '../utils/line_split.dart';
import 'error_reporter.dart';
import 'scan/receipt_parser.dart';
import 'scan/receipt_purchase_matcher.dart';

/// Each line's keys (its canonical item when it links, then its words) and
/// what the household's records say about who lines are for.
class LineSplitDefaults {
  const LineSplitDefaults(this.keys, this.evidence);

  final List<List<String>> keys;
  final LineEvidence evidence;

  /// Who each line starts out split between ([defaultLinePeople]).
  List<Set<String>> peopleFor(List<String> members) {
    final share = evidence.overallShare;
    return [
      for (final k in keys)
        defaultLinePeople(
          keys: k,
          members: members,
          evidence: evidence,
          overallShare: share,
        ),
    ];
  }

  /// Whether this household has split some of these lines by item before,
  /// so the sheet may split the new receipt the same way unasked.
  bool knowsAnyOf(List<String> members) {
    final remembered = LineEvidence(chosen: evidence.chosen);
    return keys.any((k) =>
        defaultLinePeople(keys: k, members: members, evidence: remembered)
            .length <
        members.length);
  }
}

/// Where the defaults for splitting an expense by item come from, and where
/// a split by item is remembered. On the device only.
abstract class LineSplitSource {
  Future<LineSplitDefaults> load(String groupId, List<ExpenseLine> lines);

  Future<void> remember(
    String groupId,
    List<List<String>> keys,
    List<Set<String>> people,
  );
}

final lineSplitSourceProvider =
    Provider<LineSplitSource>((ref) => DeviceLineSplitSource(ref));

/// How many lines a household's memory keeps; the oldest go first.
const int kLineSplitMemoryLimit = 600;

String _prefKey(String groupId) => 'line_split_chosen:$groupId';

class DeviceLineSplitSource implements LineSplitSource {
  DeviceLineSplitSource(this._ref);

  final Ref _ref;

  @override
  Future<LineSplitDefaults> load(
    String groupId,
    List<ExpenseLine> lines,
  ) async {
    final chosen = await _chosen(groupId);
    final addedBy = <String, Map<String, int>>{};
    final canonicalByLine = <String, String>{};
    try {
      final db = _ref.read(appDatabaseProvider);
      for (final row in await db.getListItemAdders(groupId)) {
        for (final key in [
          if (row.canonicalId != null) row.canonicalId!,
          lineKey(row.name),
        ]) {
          final counts = addedBy[key] ??= {};
          counts[row.addedBy] = (counts[row.addedBy] ?? 0) + 1;
        }
      }
      await _ref.read(grocerySeedProvider.future);
      final purchases = await ReceiptPurchaseMatcher(
        db,
        _ref.read(canonicalLinkServiceProvider),
      ).match(
        ReceiptReading(items: [
          for (final line in lines)
            ReceiptItem(name: line.name, amountCents: line.cents),
        ]),
        groupId,
      );
      for (final purchase in purchases) {
        canonicalByLine[purchase.name] = purchase.canonicalItemId;
      }
    } catch (error, stack) {
      // The lines' words and what was chosen before still work.
      ErrorReporter().captureException(error, stackTrace: stack);
    }
    return LineSplitDefaults(
      [
        for (final line in lines)
          [
            if (canonicalByLine[line.name] case final id?) id,
            lineKey(line.name),
          ],
      ],
      LineEvidence(addedBy: addedBy, chosen: chosen),
    );
  }

  Future<Map<String, Set<String>>> _chosen(String groupId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefKey(groupId));
    if (raw == null) return {};
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return {
        for (final e in map.entries)
          e.key: {for (final p in e.value as List) p as String},
      };
    } catch (_) {
      return {};
    }
  }

  @override
  Future<void> remember(
    String groupId,
    List<List<String>> keys,
    List<Set<String>> people,
  ) async {
    final chosen = await _chosen(groupId);
    for (var i = 0; i < keys.length && i < people.length; i++) {
      for (final key in keys[i]) {
        chosen.remove(key);
        chosen[key] = people[i];
      }
    }
    final kept = chosen.entries.toList();
    final from = kept.length > kLineSplitMemoryLimit
        ? kept.length - kLineSplitMemoryLimit
        : 0;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefKey(groupId),
      jsonEncode({
        for (final e in kept.skip(from)) e.key: e.value.toList(),
      }),
    );
  }
}
