import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;

import 'ppocr_processor.dart' show OcrLexiconEntry;
import '../words/word_layer.dart';
import '../words/word_list.dart';
import 'scan_models.dart';

/// Catalog names, for the decoder's unknown-word model.
const _catalogNamesAsset = 'assets/grocery/autocomplete.json';

/// How long the worker (and the models' memory) stays after a scan.
const _kKeepWorker = Duration(minutes: 2);

/// Reads photos in a browser. A web worker (web/scan_worker.dart) runs the
/// phones' own engine; nothing of it is fetched before the first scan, and
/// the photo never leaves the browser.
class PpOcrInference {
  web.Worker? _worker;
  Timer? _rest;
  var _nextId = 0;
  final _waiting = <int, Completer<List<OcrLine>>>{};
  Future<List<String>>? _catalog;

  Future<List<OcrLine>> recognise(
    Uint8List imageBytes, {
    List<OcrLexiconEntry> lexicon = const [],
    OcrPageKind kind = OcrPageKind.list,
  }) async {
    final catalog = await (_catalog ??= _loadCatalog());
    _rest?.cancel();
    final worker = _worker ??= _start();
    final id = _nextId++;
    final reading = _waiting[id] = Completer<List<OcrLine>>();
    worker.postMessage(_Request(
      id: id,
      models: _here(ui_web.assetManager.getAssetUrl('assets/models/scan/')),
      runtime: _here('scan/'),
      photo: imageBytes.toJS,
      kind: kind.name,
      lexicon: jsonEncode([
        for (final entry in lexicon) [entry.text, entry.logPrior],
      ]),
      catalog: [for (final name in catalog) name.toJS].toJS,
    ));
    try {
      return await reading.future;
    } finally {
      _waiting.remove(id);
      if (_waiting.isEmpty) _rest = Timer(_kKeepWorker, _stop);
    }
  }

  Future<List<OcrLine>> recogniseFromPath(String path) async {
    final answer = await web.window.fetch(path.toJS).toDart;
    return recognise(
      (await answer.arrayBuffer().toDart).toDart.asUint8List(),
    );
  }

  Future<void> dispose() async => _stop();

  web.Worker _start() {
    final worker = web.Worker(
      _here('scan_worker.dart.js').toJS,
    );
    worker.onmessage = ((web.MessageEvent event) {
      final reply = event.data as _Reply;
      final reading = _waiting[reply.id];
      if (reading == null || reading.isCompleted) return;
      final lines = reply.lines;
      if (lines == null) {
        reading.completeError(StateError('Scan failed: ${reply.error}'));
      } else {
        reading.complete(decodeOcrLines(jsonDecode(lines) as List));
      }
    }).toJS;
    // The script itself could not be fetched, or it ran out of memory.
    worker.onerror = ((web.Event _) => _stop()).toJS;
    return worker;
  }

  /// A file of this app, whatever page is open ("/lists/…"): next to the
  /// app's own base address, not to the page's.
  static String _here(String path) =>
      Uri.parse(web.document.baseURI).resolve(path).toString();

  void _stop() {
    _rest?.cancel();
    _worker?.terminate();
    _worker = null;
    for (final reading in _waiting.values) {
      if (!reading.isCompleted) {
        reading.completeError(StateError('The scanner stopped.'));
      }
    }
  }

  static Future<List<String>> _loadCatalog() async {
    if (kTinyWords) return [...WordList.shipped.weights().keys];
    try {
      final json = jsonDecode(await rootBundle.loadString(_catalogNamesAsset))
          as Map<String, dynamic>;
      return [
        for (final entry in json['entries'] as List)
          (entry as List)[2] as String,
      ];
    } catch (_) {
      // Without the catalog the decoder still reads against the household.
      return const [];
    }
  }
}

extension type _Request._(JSObject _) implements JSObject {
  external factory _Request({
    int id,
    String models,
    String runtime,
    JSUint8Array photo,
    String kind,
    String lexicon,
    JSArray<JSString> catalog,
  });
}

extension type _Reply._(JSObject _) implements JSObject {
  external int get id;
  external String? get lines;
  external String? get error;
}
