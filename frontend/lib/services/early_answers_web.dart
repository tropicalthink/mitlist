import 'dart:js_interop';

@JS('mitlistEarly')
external _Early? get _early;

extension type _Early._(JSObject _) implements JSObject {
  external String get api;
  external JSPromise<JSString?> get providers;
  external JSPromise<JSBoolean> get signedOut;
}

/// Null when the page did not ask, or asked another server.
_Early? _of(String api) {
  final early = _early;
  return early != null && early.api == api ? early : null;
}

Future<bool?>? pageSignedOut(String api) =>
    _of(api)?.signedOut.toDart.then((said) => said.toDart);

Future<String?>? pageProviders(String api) =>
    _of(api)?.providers.toDart.then((said) => said?.toDart);
