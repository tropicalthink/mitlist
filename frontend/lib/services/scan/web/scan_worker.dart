import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../ocr_line.dart';
import '../page_photo.dart';
import '../scan_engine.dart';
import '../../words/known_words.dart';

/// The worker that reads photos in a browser: the phones' own [ScanEngine]
/// with ONNX Runtime Web running the graphs. Everything heavy happens here, so
/// the page keeps moving while a photo is read.
///
/// Each graph runs in a worker of its own, one at a time ([_Graphs]): the
/// runtime never gives memory back, and only the end of a worker does.
///
/// The page sends `{id, models, runtime, photo, kind, household}` (the
/// first two say where the files are) and gets
/// `{id, lines}` or `{id, error}` back, and for a list `{id, seen}` on the
/// way: where its lines are and how many are read. `{id}` alone says it is
/// still at work.
void scanWorkerMain() {
  final scope = globalContext as web.DedicatedWorkerGlobalScope;
  Future<ScanEngine>? engine;
  // One photo at a time.
  var last = Future<void>.value();
  scope.onmessage = ((web.MessageEvent event) {
    if ((event.data as _Graph).model != null) {
      _serve(scope, event.data as _Graph);
      return;
    }
    final request = event.data as _Request;
    last = last.then((_) async {
      // Fetching the files can take minutes on a slow network.
      final alive = Timer.periodic(const Duration(seconds: 20),
          (_) => scope.postMessage(_Reply(id: request.id)));
      try {
        // Before the runtime is there: both want the most memory at the start.
        final photo = await _decode(request.photo.toDart);
        final ready = engine ??= _loadEngine(
          scope,
          request.models,
          request.runtime,
        );
        final lines = await (await ready).read(
          photo,
          (jsonDecode(request.household) as Map).cast<String, int>(),
          OcrPageKind.values.byName(request.kind),
          onSeen: (seen) => scope.postMessage(_Reply(
            id: request.id,
            seen: jsonEncode([
              [for (final at in seen.places) encodePlace(at)],
              seen.read,
            ]),
          )),
        );
        scope.postMessage(
          _Reply(id: request.id, lines: jsonEncode(encodeOcrLines(lines))),
        );
      } catch (error) {
        // A failed download may work next time.
        engine = null;
        scope.postMessage(_Reply(id: request.id, error: '$error'));
      } finally {
        alive.cancel();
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
  external String get household;
}

extension type _Reply._(JSObject _) implements JSObject {
  external factory _Reply({int id, String? lines, String? seen, String? error});
}

/// The browser decodes a photo many times faster than Dart, knows formats
/// Dart does not (HEIC in Safari), and stands it upright by its EXIF.
Future<PagePhoto> _decode(Uint8List bytes) async {
  try {
    final bitmap = await (globalContext as web.DedicatedWorkerGlobalScope)
        .createImageBitmap(
          web.Blob([bytes.toJS].toJS),
          // The pixels as they are in the file, as the phones read them.
          web.ImageBitmapOptions(colorSpaceConversion: 'none'),
        )
        .toDart;
    final width = bitmap.width, height = bitmap.height;
    final canvas =
        web.OffscreenCanvas(width, math.min(height, PagePhoto.kRows));
    final context = canvas.getContext(
        '2d',
        web.CanvasRenderingContext2DSettings(
            alpha: false,
            willReadFrequently: true)) as web.OffscreenCanvasRenderingContext2D;
    final photo = PagePhoto.fromRows(width, height, (top, count) {
      context.drawImage(bitmap, 0, -top);
      final pixels = context.getImageData(0, 0, width, count).data.toDart;
      return pixels.buffer
          .asUint8List(pixels.offsetInBytes, pixels.lengthInBytes);
    });
    bitmap.close();
    return photo;
  } catch (_) {
    // A browser without a canvas in workers.
    return PagePhoto.decode(bytes);
  }
}

// ------------------------------------------------------------ the engine ---

/// Bumped with any file in web/scan/ or assets/models/scan/, so browsers fetch the new ones.
const _filesVersion = 'scan-files-4';

Future<ScanEngine> _loadEngine(
  web.DedicatedWorkerGlobalScope scope,
  String models,
  String runtimeBase,
) async {
  final files = await _ScanFiles.open(scope);
  final known = loadKnownWords()..ignore();
  final [runtime, glue, wasm, recognizer, characters, words] =
      await Future.wait([
    files.fetch('${runtimeBase}ort.wasm.min.js'),
    files.fetch('${runtimeBase}ort-wasm-simd-threaded.mjs'),
    files.fetch('${runtimeBase}ort-wasm-simd-threaded.wasm'),
    files.fetch('${models}recognizer.onnx'),
    files.fetch('${models}characters.json'),
    files.fetch('${models}words.txt'),
  ]);
  await known;
  final graphs = _Graphs(scope, runtime, glue, wasm);
  // A page needs one of the two finders, a doubtful receipt both. The other
  // one's file is fetched all the same, for a first use without a network.
  RunGraph finder(String url) {
    final file = files.fetch(url)..ignore();
    return (data, shape) async =>
        graphs.run(await file, data, shape, once: true);
  }

  return ScanEngine(
    detector: finder('${models}detector.onnx'),
    listDetector: finder('${models}list_detector.onnx'),
    recognizer: (data, shape) => graphs.run(recognizer, data, shape),
    onGraphsDone: graphs.end,
    characters:
        (jsonDecode(utf8.decode(characters.toDart.asUint8List())) as List)
            .cast<String>(),
    words: utf8.decode(words.toDart.asUint8List()),
  );
}

/// Runs one graph after the other, each in a worker that ends when the next
/// one is asked: finding the lines takes hundreds of megabytes that reading
/// them does not need, and a phone's browser closes a tab for less.
class _Graphs {
  _Graphs(this._scope, this._runtime, this._glue, this._wasm);

  final web.DedicatedWorkerGlobalScope _scope;
  final JSArrayBuffer _runtime, _glue, _wasm;
  JSArrayBuffer? _model;
  web.Worker? _worker;

  Future<List<List<double>>> run(
      JSArrayBuffer model, Float32List data, List<int> shape,
      {bool once = false}) async {
    if (!identical(model, _model)) end();
    _model = model;
    final fresh = _worker == null;
    final worker = _worker ??= web.Worker(_scope.location.href.toJS);
    final answer = Completer<_Output>();
    worker.onmessage = ((web.MessageEvent event) =>
        answer.complete(event.data as _Output)).toJS;
    worker.onerror = ((web.Event _) {
      if (!answer.isCompleted) {
        answer.completeError(StateError('The runtime stopped.'));
      }
    }).toJS;
    if (fresh) {
      worker.postMessage(
          _Graph(model: model, runtime: _runtime, glue: _glue, wasm: _wasm));
    }
    final tensor = data.toJS;
    worker.postMessage(
        _Input(data: tensor, shape: [for (final n in shape) n.toJS].toJS),
        [(tensor as JSObject)['buffer']!].toJS);
    final output = await answer.future;
    // The memory is given back while the page is worked out, before the next
    // one starts.
    if (once) end();
    final values = output.data?.toDart;
    if (values == null) throw StateError(output.error ?? '');
    final width = output.width;
    return [
      for (var at = 0; at < values.length; at += width)
        Float32List.sublistView(values, at, at + width),
    ];
  }

  void end() {
    _worker?.terminate();
    _worker = null;
    _model = null;
  }
}

/// The other side of [_Graphs]: this worker runs [graph] and nothing else.
void _serve(web.DedicatedWorkerGlobalScope scope, _Graph graph) {
  Future<(_Ort, _Session)> load() async {
    String script(JSArrayBuffer source) => web.URL.createObjectURL(
        web.Blob([source].toJS, web.BlobPropertyBag(type: 'text/javascript')));
    scope.importScripts(script(graph.runtime).toJS);
    final ort = globalContext['ort'] as _Ort;
    ort.env.wasm
      // Threads need a page isolated from other origins, which sign-in windows
      // and hosted fonts are not.
      ..numThreads = 1
      ..wasmBinary = graph.wasm
      ..wasmPaths = _WasmPaths(mjs: script(graph.glue));
    final session = await ort.inferenceSession
        .create(
            graph.model!,
            _SessionOptions(
              executionProviders: ['wasm'.toJS].toJS,
              graphOptimizationLevel: 'all',
              // A page is read in lines of every length, and what the runtime
              // puts by for each is never given back.
              enableCpuMemArena: false,
              enableMemPattern: false,
            ))
        .toDart;
    return (ort, session);
  }

  final loaded = load();
  scope.onmessage = ((web.MessageEvent event) {
    final input = event.data as _Input;
    () async {
      try {
        final (ort, session) = await loaded;
        final feeds = JSObject()
          ..[session.inputNames.toDart.first.toDart] =
              _Tensor('float32', input.data, input.shape);
        final outputs = await session.run(feeds).toDart;
        final output =
            outputs[session.outputNames.toDart.first.toDart] as _Tensor;
        // Its own copy: the runtime's may be a view of its whole memory.
        scope.postMessage(_Output(
          data: Float32List.fromList(output.data.toDart).toJS,
          width: output.dims.toDart.last.toDartInt,
        ));
      } catch (error) {
        scope.postMessage(_Output(error: '$error'));
      }
    }();
  }).toJS;
}

/// The first message to a graph's worker.
extension type _Graph._(JSObject _) implements JSObject {
  external factory _Graph({
    JSArrayBuffer? model,
    JSArrayBuffer runtime,
    JSArrayBuffer glue,
    JSArrayBuffer wasm,
  });
  external JSArrayBuffer? get model;
  external JSArrayBuffer get runtime;
  external JSArrayBuffer get glue;
  external JSArrayBuffer get wasm;
}

extension type _Input._(JSObject _) implements JSObject {
  external factory _Input({JSFloat32Array data, JSArray<JSNumber> shape});
  external JSFloat32Array get data;
  external JSArray<JSNumber> get shape;
}

extension type _Output._(JSObject _) implements JSObject {
  external factory _Output({JSFloat32Array? data, int width, String? error});
  external JSFloat32Array? get data;
  external int get width;
  external String? get error;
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
    bool enableCpuMemArena,
    bool enableMemPattern,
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
