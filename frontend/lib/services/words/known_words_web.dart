import 'dart:js_interop';

import '../../utils/item_pictures.dart';

@JS('fetch')
external JSPromise<_Answer> _fetch(String address);

extension type _Answer._(JSObject _) implements JSObject {
  external bool get ok;
  external JSPromise<JSString> text();
}

/// web/known_words.txt, the pictures' words, an empty line and the names;
/// tool/finish_web_build.dart puts the build's own here.
const _address = '/known_words.txt';

/// Null while they are on their way.
String? get wordNames => _names;
String? _names;
ItemPictures? get itemPictures => _pictures;
ItemPictures? _pictures;

Future<void>? _loading;

/// Fetches them, once. One that failed can be tried again.
Future<void> loadKnownWords() => _loading ??= () async {
      try {
        final answer = await _fetch(_address).toDart;
        final text = answer.ok ? (await answer.text().toDart).toDart : '';
        final end = text.indexOf('\n\n');
        // A server without the file sends the app's page.
        if (end < 0 || !text.contains('\t')) {
          throw StateError('no words of things');
        }
        _pictures = ItemPictures.parse(text.substring(0, end));
        _names = text.substring(end + 2);
      } catch (_) {
        _loading = null;
        rethrow;
      }
    }();
