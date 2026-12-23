import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'dart:typed_data';
import 'package:web/web.dart' as web;

import 'scan_models.dart';

/// Reads photos in a browser. A web worker (web/scan_worker.dart) runs the
/// phones' own engine; nothing of it is fetched before the first scan, and
/// the photo never leaves the browser.
///
/// The worker ends with the photo it was started for: what it took (hundreds
/// of megabytes) is given back at once, where a phone's browser would rather
/// close the tab, and starting the next one takes about a second.
class PpOcrInference {
  /// A worker says something at least this often, unless the browser took its
  /// memory away, which it does without a word.
  static const _kSilence = Duration(minutes: 2);

  web.Worker? _worker;
  Timer? _silence;
  var _nextId = 0;
  final _waiting = <int, Completer<List<OcrLine>>>{};
  final _watching = <int, void Function(PageSeen seen)>{};

  Future<List<OcrLine>> recognise(
    Uint8List imageBytes, {
    Map<String, int> household = const {},
    OcrPageKind kind = OcrPageKind.list,
    void Function(PageSeen seen)? onSeen,
  }) async {
    final worker = _worker ??= _start();
    _heard();
    final id = _nextId++;
    final reading = _waiting[id] = Completer<List<OcrLine>>();
    if (onSeen != null) _watching[id] = onSeen;
    worker.postMessage(_Request(
      id: id,
      models: _here(ui_web.assetManager.getAssetUrl('assets/models/scan/')),
      runtime: _here('scan/'),
      photo: imageBytes.toJS,
      kind: kind.name,
      household: jsonEncode(household),
    ));
    try {
      return await reading.future;
    } finally {
      _waiting.remove(id);
      _watching.remove(id);
      if (_waiting.isEmpty) _stop();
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
      _heard();
      final reply = event.data as _Reply;
      final reading = _waiting[reply.id];
      if (reading == null || reading.isCompleted) return;
      if (reply.seen case final seen?) {
        final [places as List, read as int] = jsonDecode(seen) as List;
        _watching[reply.id]
            ?.call(PageSeen([for (final p in places) decodePlace(p)!], read));
        return;
      }
      final lines = reply.lines;
      if (lines == null && reply.error == null) return;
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

  void _heard() {
    _silence?.cancel();
    _silence = Timer(_kSilence, _stop);
  }

  void _stop() {
    _silence?.cancel();
    _worker?.terminate();
    _worker = null;
    for (final reading in _waiting.values) {
      if (!reading.isCompleted) {
        reading.completeError(StateError('The scanner stopped.'));
      }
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
    String household,
  });
}

extension type _Reply._(JSObject _) implements JSObject {
  external int get id;
  external String? get lines;
  external String? get seen;
  external String? get error;
}
