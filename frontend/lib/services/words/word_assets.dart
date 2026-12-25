import 'package:flutter/services.dart';

import '../../storage/app_database.dart';
import '../../utils/silent_failure.dart';
import '../../utils/uuid_validation.dart';
import 'old_catalog_native.dart'
    if (dart.library.js_interop) 'old_catalog_web.dart';
import 'word_model.dart';
import 'word_reference.dart';
import 'words.dart';

/// The app's word list as the rows [AppDatabase] merges under the household's.
final wordReference = WordReference(() => Words.shipped.list);

/// Raise it when things are added to the list: households may hold them already
/// from a housemate's newer app ([AppDatabase.adoptCanonicalIds]).
const kWordsVersion = 1;
const _version = '__words__';

/// Gives [Words.shipped] its model and the names of the things the app knew
/// before, and [wordReference] the shipped store layouts: 1.3 MB, read once.
/// A failed read (a browser offline before it had them) leaves the list to
/// answer alone; the next call tries again. Then the catalogue an earlier
/// version left on this device goes.
Future<void> loadWords(AppDatabase db, {AssetBundle? bundle}) =>
    _loading ??= () async {
      try {
        final from = bundle ?? rootBundle;
        final (kept, model, aisles) = await (
          from.loadString('assets/words/kept.tsv'),
          from.load('assets/words/model.bin'),
          from.loadString('assets/grocery/store_aisles.json'),
        ).wait;
        // One at a time, with a frame's chance between them.
        final words = Words.shipped;
        words.list;
        await Future<void>(() {});
        words.list.keep(kept);
        await Future<void>(() {});
        words.model = WordModel.read(model);
        wordReference.readAisles(aisles);
      } catch (_) {
        _loading = null;
        rethrow;
      }
      try {
        await settleCatalog(db);
      } catch (e, st) {
        // The words answer without it; the next launch tries again.
        reportSilentFailure(e, st);
      }
    }();

Future<void>? _loading;

/// Once per version of the list: takes away the catalogue an earlier app left
/// on this device and files what households hold under the list's ids.
Future<void> settleCatalog(AppDatabase db) async {
  if (await db.getGroceryVersion(_version) >= kWordsVersion) return;
  await db.clearGlobalGroceries();
  await deleteOldCatalog();
  await db.adoptCanonicalIds(() => {
        for (final thing in Words.shipped.list.all)
          apiCanonicalId(thing.id): thing.id,
      });
  await db.setGroceryVersion(_version, kWordsVersion);
}
