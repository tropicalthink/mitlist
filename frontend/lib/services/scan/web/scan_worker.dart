import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../ocr_line.dart';
import '../page_photo.dart';
import '../ppocr_processor.dart' show OcrLexiconEntry;
import '../scan_engine.dart';

/// The worker that reads photos in a browser: the phones' own [ScanEngine]
/// with ONNX Runtime Web running the two graphs. Everything heavy happens
/// here, so the page keeps moving while a photo is read.
///
/// The page sends `{id, models, runtime, photo, kind, lexicon, catalog}` (the
/// first two say where the files are) and gets
/// `{id, lines}` or `{id, error}` back.
void scanWorkerMain() {
  final scope = globalContext as web.DedicatedWorkerGlobalScope;
  Future<ScanEngine>? engine;
  // One photo at a time.
  var last = Future<void>.value();
  scope.onmessage = ((web.MessageEvent event) {
    final request = event.data as _Request;
    last = last.then((_) async {
      try {
        final ready = engine ??= _loadEngine(
          scope,
          request.models,
          request.runtime,
          [for (final name in request.catalog.toDart) name.toDart],
        );
        final lines = await (await ready).read(
          await _decode(request.photo.toDart),
          [
            for (final entry in jsonDecode(request.lexicon) as List)
              OcrLexiconEntry(
                (entry as List)[0] as String,
                (entry[1] as num).toDouble(),
              ),
          ],
          OcrPageKind.values.byName(request.kind),
        );
        scope.postMessage(
          _Reply(id: request.id, lines: jsonEncode(encodeOcrLines(lines))),
        );
      } catch (error) {
        // A failed download may work next time.
        engine = null;
        scope.postMessage(_Reply(id: request.id, error: '$error'));
      }
    });
  }).toJS;
}

extension type _Request._(JSObject _) implements JSObject {
  external int get id;
  external String get models;
  external String get runtime;
  external JSUint8Array get photo;
  external String get kind;
  external String get lexicon;
  external JSArray<JSString> get catalog;
}

extension type _Reply._(JSObject _) implements JSObject {
  external factory _Reply({int id, String? lines, String? error});
}

/// The browser decodes a photo many times faster than Dart, knows formats
/// Dart does not (HEIC in Safari), and stands it upright by its EXIF.
Future<PagePhoto> _decode(Uint8List bytes) async {
  try {
    final bitmap = await (globalContext as web.DedicatedWorkerGlobalScope)
        .createImageBitmap(web.Blob([bytes.toJS].toJS))
        .toDart;
    final canvas = web.OffscreenCanvas(bitmap.width, bitmap.height);
    final context =
        canvas.getContext('2d') as web.OffscreenCanvasRenderingContext2D;
    context.drawImage(bitmap, 0, 0);
    final pixels =
        context.getImageData(0, 0, bitmap.width, bitmap.height).data.toDart;
    final photo = PagePhoto.fromRgba(
      pixels.buffer.asUint8List(pixels.offsetInBytes, pixels.lengthInBytes),
      bitmap.width,
      bitmap.height,
    );
    bitmap.close();
    return photo;
  } catch (_) {
    // A browser without a canvas in workers.
    return PagePhoto.decode(bytes);
  }
}

// ------------------------------------------------------------ the engine ---

/// Bumped with any file in web/scan/ or assets/models/scan/, so browsers fetch the new ones.
const _filesVersion = 'scan-files-1';

Future<ScanEngine> _loadEngine(
  web.DedicatedWorkerGlobalScope scope,
  String models,
  String runtimeBase,
  List<String> catalog,
) async {
  final files = await _ScanFiles.open(scope);
  final [runtime, glue, wasm, detector, recognizer, characters] =
      await Future.wait([
    files.fetch('${runtimeBase}ort.wasm.min.js'),
    files.fetch('${runtimeBase}ort-wasm-simd-threaded.mjs'),
    files.fetch('${runtimeBase}ort-wasm-simd-threaded.wasm'),
    files.fetch('${models}detector.onnx'),
    files.fetch('${models}recognizer.onnx'),
    files.fetch('${models}characters.json'),
  ]);
  String script(JSArrayBuffer source) => web.URL.createObjectURL(
      web.Blob([source].toJS, web.BlobPropertyBag(type: 'text/javascript')));
  scope.importScripts(script(runtime).toJS);
  final ort = globalContext['ort'] as _Ort;
  ort.env.wasm
    // Threads need a page isolated from other origins, which sign-in windows
    // and hosted fonts are not.
    ..numThreads = 1
    ..wasmBinary = wasm
    ..wasmPaths = _WasmPaths(mjs: script(glue));
  final options = _SessionOptions(
    executionProviders: ['wasm'.toJS].toJS,
    graphOptimizationLevel: 'all',
  );
  Future<_Session> session(JSArrayBuffer model) =>
      ort.inferenceSession.create(model, options).toDart;
  final detect = await session(detector);
  final recognize = await session(recognizer);
  return ScanEngine(
    detector: (data, shape) => _run(ort, detect, data, shape),
    recognizer: (data, shape) => _run(ort, recognize, data, shape),
    characters:
        (jsonDecode(utf8.decode(characters.toDart.asUint8List())) as List)
            .cast<String>(),
    catalogNames: catalog,
  );
}

/// The model and runtime files, kept by the browser after the first scan so
/// the next one works offline.
class _ScanFiles {
  _ScanFiles._(this._scope, this._cache);

  final web.DedicatedWorkerGlobalScope _scope;
  final web.Cache? _cache;

  static Future<_ScanFiles> open(
    web.DedicatedWorkerGlobalScope scope,
  ) async {
    web.Cache? cache;
    try {
      for (final name in (await scope.caches.keys().toDart).toDart) {
        if (name.toDart.startsWith('scan-files-') &&
            name.toDart != _filesVersion) {
          await scope.caches.delete(name.toDart).toDart;
        }
      }
      cache = await scope.caches.open(_filesVersion).toDart;
    } catch (_) {
      // Private windows and plain http keep nothing.
    }
    return _ScanFiles._(scope, cache);
  }

  Future<JSArrayBuffer> fetch(String url) async {
    // Kept by name: a release moves the app's files to a new address (a/…,
    // tool/finish_web_build.dart), and these are megabytes that did not change.
    final name = url.split('/').last.toJS;
    final kept = await _cache?.match(name).toDart;
    if (kept != null) return kept.arrayBuffer().toDart;
    final answer = await _scope.fetch(url.toJS).toDart;
    // A server without the file answers with the app's own page.
    final type = answer.headers.get('content-type') ?? '';
    if (!answer.ok || type.contains('text/html')) {
      throw StateError('$url: ${answer.status}');
    }
    try {
      await _cache?.put(name, answer.clone()).toDart;
    } catch (_) {
      // Storage is full: it is fetched again next time.
    }
    return answer.arrayBuffer().toDart;
  }
}

Future<List<List<double>>> _run(
  _Ort ort,
  _Session session,
  Float32List data,
  List<int> shape,
) async {
  final input = _Tensor(
    'float32',
    data.toJS,
    [for (final side in shape) side.toJS].toJS,
  );
  final feeds = JSObject()..[session.inputNames.toDart.first.toDart] = input;
  final outputs = await session.run(feeds).toDart;
  final output = outputs[session.outputNames.toDart.first.toDart] as _Tensor;
  final sides = [for (final side in output.dims.toDart) side.toDartInt];
  final values = output.data.toDart;
  final width = sides.last, rows = sides[sides.length - 2];
  return [
    for (var row = 0; row < rows; row++)
      Float32List.sublistView(values, row * width, (row + 1) * width),
  ];
}

// ------------------------------------------------- ONNX Runtime Web's API ---

extension type _Ort(JSObject _) implements JSObject {
  external _Env get env;
  @JS('InferenceSession')
  external _Sessions get inferenceSession;
}

extension type _Env(JSObject _) implements JSObject {
  external _WasmFlags get wasm;
}

extension type _WasmFlags(JSObject _) implements JSObject {
  external set numThreads(int value);
  external set wasmBinary(JSArrayBuffer value);
  external set wasmPaths(_WasmPaths value);
}

extension type _WasmPaths._(JSObject _) implements JSObject {
  external factory _WasmPaths({String mjs});
}

extension type _SessionOptions._(JSObject _) implements JSObject {
  external factory _SessionOptions({
    JSArray<JSString> executionProviders,
    String graphOptimizationLevel,
  });
}

extension type _Sessions(JSObject _) implements JSObject {
  external JSPromise<_Session> create(
      JSArrayBuffer model, _SessionOptions options);
}

extension type _Session(JSObject _) implements JSObject {
  external JSArray<JSString> get inputNames;
  external JSArray<JSString> get outputNames;
  external JSPromise<JSObject> run(JSObject feeds);
}

@JS('ort.Tensor')
extension type _Tensor._(JSObject _) implements JSObject {
  external factory _Tensor(
      String type, JSFloat32Array data, JSArray<JSNumber> dims);
  external JSFloat32Array get data;
  external JSArray<JSNumber> get dims;
}
