import 'package:flutter/services.dart';

import 'word_model.dart';
import 'words.dart';

/// Gives [Words.shipped] its model and the names of the things the app knew
/// before: 1.2 MB, read once. A failed read (a browser offline before it had
/// them) leaves the list to answer alone; the next call tries again.
Future<void> loadWords({AssetBundle? bundle}) => _loading ??= () async {
      try {
        final from = bundle ?? rootBundle;
        final (kept, model) = await (
          from.loadString('assets/words/kept.tsv'),
          from.load('assets/words/model.bin'),
        ).wait;
        Words.shipped.list.keep(kept);
        Words.shipped.model = WordModel.read(model);
      } catch (_) {
        _loading = null;
        rethrow;
      }
    }();

Future<void>? _loading;
