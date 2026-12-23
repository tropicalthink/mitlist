import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:onnxruntime/onnxruntime.dart';

import '../../config/scan_config.dart';
import 'page_photo.dart';
import 'ppocr_processor.dart';
import 'scan_engine.dart';
import 'scan_models.dart';

const _detectorAsset = kOneScanner
    ? 'assets/models/scan/detector.onnx'
    : 'assets/models/ocr/ppocrv6_small_det/inference.onnx';
const _listDetectorAsset =
    kOneScanner ? 'assets/models/scan/list_detector.onnx' : null;
const _recognizerAsset = kOneScanner
    ? 'assets/models/scan/recognizer.onnx'
    : 'assets/models/ocr/ppocrv6_medium_rec/inference.onnx';
const _charactersAsset = kOneScanner
    ? 'assets/models/scan/characters.json'
    : 'assets/models/ocr/ppocrv6_medium_rec/characters.json';

const _wordsAsset = kOneScanner ? 'assets/models/scan/words.txt' : null;

/// Runs both PP-OCRv6 graphs locally through the same ONNX Runtime CPU path on
/// Android and iOS. No platform OCR API, network request, or cloud model is
/// involved.
///
/// Everything after the asset load runs on one long-lived worker isolate:
/// JPEG decode, tensor building, detector post-processing, line crops, CTC
/// beam search and strikethrough analysis are seconds of pure Dart per page,
/// and on the calling (UI) isolate they froze the scan screen. The worker owns
/// both ONNX sessions and runs them synchronously.
class PpOcrInference {
  PpOcrInference({PpOcrProcessor processor = const PpOcrProcessor()})
      : _processor = processor;

  final PpOcrProcessor _processor;
  Future<_OcrWorker>? _worker;
  Completer<void>? _operationLock;
  bool _disposed = false;

  /// Reads [imageBytes]. [household] is every spelling the household has used
  /// and how often: a list's line is read against it and the picture at once.
  /// A [OcrPageKind.document] is read as it stands, with no vocabulary.
  Future<List<OcrLine>> recognise(
    Uint8List imageBytes, {
    Map<String, int> household = const {},
    OcrPageKind kind = OcrPageKind.list,
    void Function(PageSeen seen)? onSeen,
  }) =>
      _withOperationLock(() async {
        final worker = await _ensureWorker();
        return worker.recognise(imageBytes, household, kind, onSeen);
      });

  Future<List<OcrLine>> recogniseFromPath(String path) async =>
      recognise(await File(path).readAsBytes());

  Future<_OcrWorker> _ensureWorker() {
    return _worker ??= _OcrWorker.start(_processor).catchError(
      (Object error, StackTrace stackTrace) {
        // A failed start (missing models) may succeed after a later fetch.
        _worker = null;
        Error.throwWithStackTrace(error, stackTrace);
      },
    );
  }

  /// Scans run one at a time so a second capture never interleaves with the
  /// first inside the worker.
  Future<T> _withOperationLock<T>(Future<T> Function() operation) async {
    while (_operationLock != null) {
      await _operationLock!.future;
    }
    if (_disposed) throw StateError('PP-OCR inference has been disposed.');
    final lock = Completer<void>();
    _operationLock = lock;
    try {
      return await operation();
    } finally {
      if (identical(_operationLock, lock)) _operationLock = null;
      lock.complete();
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    while (_operationLock != null) {
      await _operationLock!.future;
    }
    final pending = _worker;
    _worker = null;
    if (pending == null) return;
    try {
      await (await pending).close();
    } catch (_) {
      // Never started; nothing to release.
    }
  }
}

/// The main-isolate handle on the OCR worker.
class _OcrWorker {
  _OcrWorker._(this._isolate, this._commands);

  final Isolate _isolate;
  final SendPort _commands;

  static Future<_OcrWorker> start(PpOcrProcessor processor) async {
    // rootBundle is a platform channel, so the bytes are read here and moved
    // (not copied) to the worker.
    final detector = await _loadAsset(_detectorAsset);
    final listDetector = _listDetectorAsset == null
        ? null
        : await _loadAsset(_listDetectorAsset!);
    final recognizer = await _loadAsset(_recognizerAsset);
    final characters =
        (jsonDecode(await rootBundle.loadString(_charactersAsset)) as List)
            .cast<String>();
    final words = _wordsAsset == null
        ? ''
        : await rootBundle.loadString(_wordsAsset!, cache: false);

    final handshake = ReceivePort();
    final isolate = await Isolate.spawn(
      _ocrWorkerMain,
      handshake.sendPort,
      debugName: 'ppocr-worker',
    );
    final commands = await handshake.first as SendPort;
    handshake.close();

    final reply = ReceivePort();
    commands.send(_InitRequest(
      reply: reply.sendPort,
      detector: TransferableTypedData.fromList([detector]),
      listDetector: listDetector == null
          ? null
          : TransferableTypedData.fromList([listDetector]),
      recognizer: TransferableTypedData.fromList([recognizer]),
      characters: characters,
      words: words,
      detectorMaxSide: processor.detectorMaxSide,
    ));
    final result = await reply.first;
    reply.close();
    if (result is _WorkerError) {
      isolate.kill(priority: Isolate.immediate);
      throw StateError('PP-OCR worker failed to start: ${result.message}');
    }
    return _OcrWorker._(isolate, commands);
  }

  Future<List<OcrLine>> recognise(
    Uint8List imageBytes,
    Map<String, int> household,
    OcrPageKind kind,
    void Function(PageSeen seen)? onSeen,
  ) async {
    final pixels = kOneScanner ? await decodePixels(imageBytes) : null;
    final reply = ReceivePort();
    _commands.send(_RecogniseRequest(
      reply: reply.sendPort,
      image:
          pixels == null ? TransferableTypedData.fromList([imageBytes]) : null,
      pixels: pixels,
      household: household,
      kind: kind,
      follow: onSeen != null,
    ));
    Object? result;
    await for (final message in reply) {
      if (message is PageSeen) {
        onSeen?.call(message);
        continue;
      }
      result = message;
      break;
    }
    reply.close();
    if (result is _WorkerError) {
      throw StateError('PP-OCR recognition failed: ${result.message}');
    }
    return result as List<OcrLine>;
  }

  Future<void> close() async {
    final reply = ReceivePort();
    _commands.send(_CloseRequest(reply.sendPort));
    await reply.first;
    reply.close();
    _isolate.kill();
  }

  static Future<Uint8List> _loadAsset(String path) async {
    final data = await rootBundle.load(path);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }
}

/// A decoded photo on its way to the worker, [PagePhoto.kRows] rows apiece.
class PhotoPixels {
  const PhotoPixels(this.width, this.height, this.pieces);

  final int width;
  final int height;
  final List<TransferableTypedData> pieces;

  PagePhoto photo() => PagePhoto.fromRows(
      width,
      height,
      (top, count) =>
          pieces[top ~/ PagePhoto.kRows].materialize().asUint8List());
}

/// Decodes a photo with the engine's own decoder: the one browsers have, so
/// the same photo gives the same pixels and reads the same everywhere. Dart's
/// rounds colours otherwise, takes four times as long and knows fewer formats;
/// it is left for a photo the engine refuses (null).
Future<PhotoPixels?> decodePixels(Uint8List bytes) async {
  try {
    final codec = await ui.instantiateImageCodec(bytes);
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    final width = image.width, height = image.height;
    final data = await image.toByteData();
    image.dispose();
    if (data == null) return null;
    final rgba = data.buffer.asUint8List(data.offsetInBytes);
    final pieces = <TransferableTypedData>[];
    final step = PagePhoto.kRows * width * 4, end = width * height * 4;
    for (var at = 0; at < end; at += step) {
      // Copied here, on the screen's own isolate: a little at a time.
      pieces.add(TransferableTypedData.fromList(
          [Uint8List.sublistView(rgba, at, math.min(at + step, end))]));
      await Future<void>.delayed(Duration.zero);
    }
    return PhotoPixels(width, height, pieces);
  } catch (_) {
    return null;
  }
}

class _InitRequest {
  const _InitRequest({
    required this.reply,
    required this.detector,
    required this.listDetector,
    required this.recognizer,
    required this.characters,
    required this.words,
    required this.detectorMaxSide,
  });

  final SendPort reply;
  final TransferableTypedData detector;
  final TransferableTypedData? listDetector;
  final TransferableTypedData recognizer;
  final List<String> characters;
  final String words;
  final int detectorMaxSide;
}

class _RecogniseRequest {
  const _RecogniseRequest({
    required this.reply,
    required this.image,
    required this.pixels,
    required this.household,
    required this.kind,
    required this.follow,
  });

  final SendPort reply;

  /// The photo as a file, or as [pixels].
  final TransferableTypedData? image;
  final PhotoPixels? pixels;
  final Map<String, int> household;
  final OcrPageKind kind;

  /// Someone looks on: say what is seen on the way.
  final bool follow;
}

class _CloseRequest {
  const _CloseRequest(this.reply);

  final SendPort reply;
}

class _WorkerError {
  const _WorkerError(this.message);

  final String message;
}

void _ocrWorkerMain(SendPort handshake) {
  final commands = ReceivePort();
  handshake.send(commands.sendPort);
  _OcrEngine? engine;

  commands.listen((message) async {
    switch (message) {
      case _InitRequest():
        try {
          engine = _OcrEngine.create(message);
          message.reply.send(true);
        } catch (error) {
          message.reply.send(_WorkerError('$error'));
        }
      case _RecogniseRequest():
        final current = engine;
        if (current == null) {
          message.reply.send(const _WorkerError('worker not initialised'));
          return;
        }
        try {
          message.reply.send(await current.recognise(
            message.image?.materialize().asUint8List(),
            message.pixels,
            message.household,
            message.kind,
            message.follow ? message.reply.send : null,
          ));
        } catch (error) {
          message.reply.send(_WorkerError('$error'));
        }
      case _CloseRequest():
        engine?.release();
        engine = null;
        message.reply.send(true);
        commands.close();
    }
  });
}

/// The worker's ONNX sessions, and the shared reader that uses them.
class _OcrEngine {
  _OcrEngine._(this._sessions, this._reader);

  final List<OrtSession> _sessions;
  final ScanEngine _reader;

  static _OcrEngine create(_InitRequest request) {
    OrtEnv.instance.init();
    final options = OrtSessionOptions()
      ..setIntraOpNumThreads(4)
      ..setInterOpNumThreads(1)
      ..setSessionGraphOptimizationLevel(GraphOptimizationLevel.ortEnableAll);
    final sessions = <OrtSession>[];
    OrtSession open(TransferableTypedData model) {
      final session =
          OrtSession.fromBuffer(model.materialize().asUint8List(), options);
      sessions.add(session);
      return session;
    }

    try {
      final detector = open(request.detector);
      final listModel = request.listDetector;
      final listDetector = listModel == null ? detector : open(listModel);
      final recognizer = open(request.recognizer);
      return _OcrEngine._(
        sessions,
        ScanEngine(
          detector: (data, shape) => _run(detector, data, shape),
          listDetector: (data, shape) => _run(listDetector, data, shape),
          recognizer: (data, shape) => _run(recognizer, data, shape),
          characters: request.characters,
          words: request.words,
          processor: PpOcrProcessor(detectorMaxSide: request.detectorMaxSide),
        ),
      );
    } catch (_) {
      for (final session in sessions) {
        session.release();
      }
      OrtEnv.instance.release();
      rethrow;
    } finally {
      options.release();
    }
  }

  Future<List<OcrLine>> recognise(
    Uint8List? imageBytes,
    PhotoPixels? pixels,
    Map<String, int> household,
    OcrPageKind kind,
    void Function(PageSeen seen)? onSeen,
  ) =>
      kOneScanner
          ? _reader.read(
              pixels?.photo() ?? PagePhoto.decode(imageBytes!), household, kind,
              onSeen: onSeen)
          : _reader.recognise(imageBytes!, household, kind);

  /// Runs a graph and returns the last two sides of what it answers as rows.
  static List<List<double>> _run(
      OrtSession session, Float32List data, List<int> shape) {
    final input = OrtValueTensor.createTensorWithDataList(data, shape);
    final options = OrtRunOptions();
    List<OrtValue?>? outputs;
    try {
      outputs = session.run(options, {'x': input});
      final output = outputs.isEmpty ? null : outputs.first;
      if (output is! OrtValueTensor) {
        throw StateError('ONNX inference returned no output.');
      }
      final width = output.shape.last;
      final all = output.floats;
      return [
        for (var at = 0; at < all.length; at += width)
          Float32List.sublistView(all, at, at + width),
      ];
    } finally {
      input.release();
      options.release();
      if (outputs != null) {
        for (final output in outputs) {
          output?.release();
        }
      }
    }
  }

  void release() {
    for (final session in _sessions) {
      session.release();
    }
    OrtEnv.instance.release();
  }
}
