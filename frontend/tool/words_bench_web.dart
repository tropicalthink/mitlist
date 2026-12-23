import 'dart:js_interop';
import 'dart:typed_data';

@JS()
external JSArrayBuffer get wordModel;

ByteData benchData() => wordModel.toDart.asByteData();
