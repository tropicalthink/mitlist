import 'dart:js_interop';

@JS('fetch')
external JSPromise<_Answer> _fetch(String address);

extension type _Answer._(JSObject _) implements JSObject {
  external bool get ok;
  external JSPromise<JSString> text();
}

/// web/word_names.txt; tool/finish_web_build.dart puts the build's own here.
const _address = '/word_names.txt';

/// Null while they are on their way.
String? get wordNames => _names;
String? _names;

Future<void>? _loading;

/// Fetches them, once. One that failed can be tried again.
Future<void> loadWordNames() => _loading ??= () async {
      try {
        final answer = await _fetch(_address).toDart;
        final text = answer.ok ? (await answer.text().toDart).toDart : '';
        // A server without the file sends the app's page.
        if (!text.contains('\t')) throw StateError('no names of things');
        _names = text;
      } catch (_) {
        _loading = null;
        rethrow;
      }
    }();
