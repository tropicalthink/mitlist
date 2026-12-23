import 'dart:js_interop';
import 'dart:typed_data';

@JS()
external JSString get wordNames;
@JS()
external JSArrayBuffer get wordModel;

(String, ByteData) benchData() =>
    (wordNames.toDart, wordModel.toDart.asByteData());
