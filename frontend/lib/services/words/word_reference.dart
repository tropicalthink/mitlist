import 'dart:convert';

import '../../storage/app_database.dart';
import '../../storage/grocery_reference.dart';
import 'word_list.dart';

/// The word list as the rows the database merges under the household's own.
class WordReference implements GroceryReference {
  WordReference(this._list);

  final WordList _list;
  final Map<String, CanonicalItemsTableData> _rows = {};
  List<StoreAislesTableData> _aisles = const [];

  static final _since = DateTime.utc(2026);

  /// The shipped store layouts (assets/grocery/store_aisles.json).
  void readAisles(String json) {
    final rows = (jsonDecode(json) as Map)['aisles'] as List;
    _aisles = [
      for (final (i, r) in rows.cast<Map<String, dynamic>>().indexed)
        StoreAislesTableData(
          id: 'aisle:$i',
          groupId: kGlobalGroupId,
          storeId: r['store_id'] as String?,
          canonicalItemId: r['canonical_item_id'] as String,
          aisle: r['aisle'] as String? ?? '',
          sortOrder: (r['sort_order'] as num?)?.toInt() ?? 0,
          confidence: (r['confidence'] as num?)?.toDouble() ?? 0.5,
          version: 0,
          createdAt: _since,
          updatedAt: _since,
        ),
    ]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  }

  CanonicalItemsTableData _row(WordThing thing) => _rows[thing.id] ??= () {
        String name(String lang) => thing.names(lang).firstOrNull ?? '';
        return CanonicalItemsTableData(
          id: thing.id,
          groupId: kGlobalGroupId,
          nameDe: name('de'),
          nameEn: name('en'),
          nameFr: name('fr'),
          nameEs: name('es'),
          category: thing.category,
          defaultUnit: '',
          isGlobal: true,
          version: 0,
          createdAt: _since,
          updatedAt: _since,
        );
      }();

  @override
  CanonicalItemsTableData? getCanonicalItemById(String id) =>
      switch (_list[id]) { final thing? => _row(thing), null => null };

  @override
  List<CanonicalItemsTableData> getCanonicalItemsByIds(Iterable<String> ids) =>
      [
        for (final id in ids.toSet())
          if (_list[id] case final thing?) _row(thing),
      ];

  @override
  List<CanonicalItemsTableData> getAllCanonicalGlobal() =>
      [for (final thing in _list.all) _row(thing)];

  @override
  bool hasCanonicalItems() => true;

  @override
  StoreAislesTableData? getStoreAisle(
          {required String storeId, required String canonicalItemId}) =>
      _aisles
          .where((a) =>
              a.storeId == storeId && a.canonicalItemId == canonicalItemId)
          .firstOrNull;

  @override
  List<StoreAislesTableData> getStoreAisles({String? storeId}) => [
        for (final a in _aisles)
          if (storeId == null || a.storeId == storeId) a,
      ];

  // Words are read by [Words], not looked up as rows.
  @override
  List<ItemAliasesTableData> findAlias(String aliasText) => const [];
  @override
  List<ItemAliasesTableData> findAliasesByText(String aliasText) => const [];
  @override
  List<ItemAliasesTableData> findAliasesByTexts(Set<String> aliasTexts) =>
      const [];
  @override
  List<ItemAliasesTableData> getItemAliasesForFuzzy() => const [];
  @override
  List<ItemAliasesTableData> getAliasFuzzyCandidates(
          {required String query, int maxCandidates = 400}) =>
      const [];
  @override
  List<ItemAliasesTableData> searchAliasPrefix(
          {required String query, int limit = 40}) =>
      const [];
  @override
  List<ItemAliasesTableData> searchAliasWordPrefix(
          {required String query, int limit = 80}) =>
      const [];
}
