import 'package:flutter/services.dart';

import '../../storage/app_database.dart';
import 'old_catalog_native.dart'
    if (dart.library.js_interop) 'old_catalog_web.dart';
import 'word_model.dart';
import 'word_reference.dart';
import 'words.dart';

/// The app's word list as the rows [AppDatabase] merges under the household's.
final wordReference = WordReference(Words.shipped.list);

const _cleared = '__old_catalog_gone__';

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
        final words = Words.shipped;
        words.list.keep(kept);
        words.model = WordModel.read(model);
        wordReference.readAisles(aisles);
        words.warm().ignore();
      } catch (_) {
        _loading = null;
        rethrow;
      }
      if (await db.getGroceryVersion(_cleared) == 0) {
        await db.clearGlobalGroceries();
        await deleteOldCatalog();
        await db.setGroceryVersion(_cleared, 1);
      }
    }();

Future<void>? _loading;
