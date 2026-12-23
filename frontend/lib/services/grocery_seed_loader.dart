import 'dart:convert';

import 'package:flutter/services.dart';

import '../storage/app_database.dart';

const _seedAsset = 'assets/grocery/seed_web.txt';
const _seedVersionAsset = 'assets/grocery/seed_web.version.json';
const _versionKey = '__web_seed__';

/// Web fallback for the native read-only grocery reference database.
///
/// The browser cannot use `dart:ffi`, so the same catalogue, aliases and
/// aisles go into Drift's SQLite/WASM database, once per version of the
/// shipped file. The page only cuts the file into lines; the database's worker
/// reads them (lib/services/grocery_web_seed.dart), so scrolling and typing go
/// on meanwhile. Household-scoped rows are never cleared.
class GrocerySeedLoader {
  final AppDatabase _db;
  final AssetBundle _bundle;

  GrocerySeedLoader(
    this._db, {
    AssetBundle? bundle,
  }) : _bundle = bundle ?? rootBundle;

  Future<int> _shippedVersion() async {
    final sidecar = jsonDecode(await _bundle.loadString(_seedVersionAsset))
        as Map<String, dynamic>;
    return (sidecar['version'] as num).toInt();
  }

  /// Whether this browser already holds the shipped catalogue.
  Future<bool> isLoaded() async =>
      await _db.getGroceryVersion(_versionKey) == await _shippedVersion();

  Future<void> loadIfNeeded() async {
    final version = await _shippedVersion();
    if (await _db.getGroceryVersion(_versionKey) == version) return;

    final data = await _bundle.load(_seedAsset);
    // Each line commits on its own, so ordinary list writes run in between.
    // The version is written last: an interrupted load starts over.
    await _db.clearGlobalGroceries();
    for (final line in _lines(Uint8List.sublistView(data))) {
      await _db.insertGlobalGroceries(
          String.fromCharCode(line.first),
          // A copy: a view would send the whole file to the worker each time.
          Uint8List.fromList(Uint8List.sublistView(line, 1)));
    }
    await _db.setGroceryVersion(_versionKey, version);
  }

  static Iterable<Uint8List> _lines(Uint8List bytes) sync* {
    var start = 0;
    while (start < bytes.length) {
      final end = bytes.indexOf(0x0A, start);
      final stop = end < 0 ? bytes.length : end;
      if (stop > start) yield Uint8List.sublistView(bytes, start, stop);
      start = stop + 1;
    }
  }
}
