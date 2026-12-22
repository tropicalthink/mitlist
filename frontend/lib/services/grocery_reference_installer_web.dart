import 'package:flutter/services.dart';

import '../storage/app_database.dart';
import '../storage/grocery_reference_database.dart';
import '../utils/app_update.dart';
import 'grocery_seed_loader.dart';

/// Web cannot open the native FFI reference database. Load the equivalent
/// bundled dataset into Drift's SQLite/WASM database instead.
class GroceryReferenceInstaller {
  final AppDatabase _db;
  final AssetBundle _bundle;

  GroceryReferenceInstaller(this._db, {AssetBundle? bundle})
      : _bundle = bundle ?? rootBundle;

  /// Someone who just opened a link waits for their list, and the catalogue
  /// shares the network and the database with it, so it goes second.
  static const _afterTheFirstScreen = Duration(seconds: 4);

  Future<GroceryReferenceDatabase> installAndOpen() async {
    final loader = GrocerySeedLoader(_db, bundle: _bundle);
    if (!await loader.isLoaded()) {
      // Not before an invite page has made way for the list.
      await whenBrowserIsIdle();
      await Future<void>.delayed(_afterTheFirstScreen);
      await whenBrowserIsIdle();
      await loader.loadIfNeeded();
    }
    return GroceryReferenceDatabase.empty();
  }
}
