import 'app_database.dart' show CanonicalItemsTableData, StoreAislesTableData;

/// The things the app itself knows, as the rows [AppDatabase] puts under the
/// household's own.
abstract interface class GroceryReference {
  List<CanonicalItemsTableData> getCanonicalItemsByIds(Iterable<String> ids);
  CanonicalItemsTableData? getCanonicalItemById(String id);
  List<CanonicalItemsTableData> getAllCanonicalGlobal();
  StoreAislesTableData? getStoreAisle(
      {required String storeId, required String canonicalItemId});
  List<StoreAislesTableData> getStoreAisles({String? storeId});
}
