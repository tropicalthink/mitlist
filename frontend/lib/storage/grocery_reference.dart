import 'app_database.dart'
    show CanonicalItemsTableData, ItemAliasesTableData, StoreAislesTableData;

/// What the app knows of the world's things beside the household's own rows,
/// which [AppDatabase] merges over it.
abstract interface class GroceryReference {
  List<ItemAliasesTableData> findAlias(String aliasText);
  List<ItemAliasesTableData> findAliasesByText(String aliasText);
  List<ItemAliasesTableData> findAliasesByTexts(Set<String> aliasTexts);
  List<ItemAliasesTableData> getItemAliasesForFuzzy();
  List<ItemAliasesTableData> getAliasFuzzyCandidates(
      {required String query, int maxCandidates});
  List<ItemAliasesTableData> searchAliasPrefix(
      {required String query, int limit});
  List<ItemAliasesTableData> searchAliasWordPrefix(
      {required String query, int limit});
  List<CanonicalItemsTableData> getCanonicalItemsByIds(Iterable<String> ids);
  CanonicalItemsTableData? getCanonicalItemById(String id);
  List<CanonicalItemsTableData> getAllCanonicalGlobal();
  bool hasCanonicalItems();
  StoreAislesTableData? getStoreAisle(
      {required String storeId, required String canonicalItemId});
  List<StoreAislesTableData> getStoreAisles({String? storeId});
}
