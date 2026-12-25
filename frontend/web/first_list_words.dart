import 'dart:convert';
import 'dart:js_interop';

import 'package:mitlist/services/first_list_words.dart';

@JS('mitlistWords')
external set _words(JSFunction ask);

// Compiled to `first_list_words.dart.js` by the web build; web/first_list.js
// fetches it with the first letter typed.
void main() {
  _words = ((JSString asked) => jsonEncode(firstListWords(
          (jsonDecode(asked.toDart) as Map).cast<String, Object?>()))
      .toJS).toJS;
}
