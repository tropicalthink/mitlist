import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

// Comes with the onnxruntime package; the app itself never imports it.
// ignore: depend_on_referenced_packages
import 'package:ffi/ffi.dart';
import 'package:onnxruntime/src/bindings/onnxruntime_bindings_generated.dart'
    as bg;

/// ONNX Runtime for the evaluation tool on a desktop: the smallest FFI
/// wrapper that runs a one-input, one-output graph. The library file comes
/// from MITLIST_ORT_LIB (any libonnxruntime from 1.20 on, for example the one
/// inside the onnxruntime Python wheel).
class HostOrt {
  HostOrt._(this._api, this._env, this._memory);

  final bg.OrtApi _api;
  final Pointer<bg.OrtEnv> _env;
  final Pointer<bg.OrtMemoryInfo> _memory;

  static HostOrt? _instance;

  static HostOrt get instance => _instance ??= _open();

  static HostOrt _open() {
    final path = Platform.environment['MITLIST_ORT_LIB'];
    if (path == null) throw StateError('Set MITLIST_ORT_LIB.');
    final bindings = bg.OnnxRuntimeBindings(DynamicLibrary.open(path));
    final api = bindings.OrtGetApiBase()
        .ref
        .GetApi
        .asFunction<Pointer<bg.OrtApi> Function(int)>()(14)
        .ref;
    final env = calloc<Pointer<bg.OrtEnv>>();
    _check(
        api,
        api.CreateEnv.asFunction<
                bg.OrtStatusPtr Function(
                    int, Pointer<Char>, Pointer<Pointer<bg.OrtEnv>>)>()(
            3, 'scan-bar'.toNativeUtf8().cast(), env));
    final memory = calloc<Pointer<bg.OrtMemoryInfo>>();
    _check(
        api,
        api.CreateCpuMemoryInfo.asFunction<
            bg.OrtStatusPtr Function(
                int, int, Pointer<Pointer<bg.OrtMemoryInfo>>)>()(1, 0, memory));
    return HostOrt._(api, env.value, memory.value);
  }

  static void _check(bg.OrtApi api, bg.OrtStatusPtr status) {
    if (status == nullptr) return;
    final message = api.GetErrorMessage.asFunction<
            Pointer<Char> Function(Pointer<bg.OrtStatus>)>()(status)
        .cast<Utf8>()
        .toDartString();
    throw StateError(message);
  }

  HostSession load(String path, {int threads = 4}) {
    final options = calloc<Pointer<bg.OrtSessionOptions>>();
    _check(
        _api,
        _api.CreateSessionOptions.asFunction<
            bg.OrtStatusPtr Function(
                Pointer<Pointer<bg.OrtSessionOptions>>)>()(options));
    _check(
        _api,
        _api.SetIntraOpNumThreads.asFunction<
            bg.OrtStatusPtr Function(
                Pointer<bg.OrtSessionOptions>, int)>()(options.value, threads));
    final bytes = File(path).readAsBytesSync();
    final native = malloc<Uint8>(bytes.length);
    native.asTypedList(bytes.length).setAll(0, bytes);
    final session = calloc<Pointer<bg.OrtSession>>();
    _check(
        _api,
        _api.CreateSessionFromArray.asFunction<
                bg.OrtStatusPtr Function(
                    Pointer<bg.OrtEnv>,
                    Pointer<Void>,
                    int,
                    Pointer<bg.OrtSessionOptions>,
                    Pointer<Pointer<bg.OrtSession>>)>()(
            _env, native.cast(), bytes.length, options.value, session));
    malloc.free(native);
    return HostSession._(this, session.value);
  }
}

class HostSession {
  HostSession._(this._ort, this._session) {
    final allocator = calloc<Pointer<bg.OrtAllocator>>();
    final api = _ort._api;
    HostOrt._check(
        api,
        api.GetAllocatorWithDefaultOptions.asFunction<
            bg.OrtStatusPtr Function(
                Pointer<Pointer<bg.OrtAllocator>>)>()(allocator));
    final name = calloc<Pointer<Char>>();
    HostOrt._check(
        api,
        api.SessionGetInputName.asFunction<
            bg.OrtStatusPtr Function(
                Pointer<bg.OrtSession>,
                int,
                Pointer<bg.OrtAllocator>,
                Pointer<Pointer<Char>>)>()(_session, 0, allocator.value, name));
    _input = name.value;
    HostOrt._check(
        api,
        api.SessionGetOutputName.asFunction<
            bg.OrtStatusPtr Function(
                Pointer<bg.OrtSession>,
                int,
                Pointer<bg.OrtAllocator>,
                Pointer<Pointer<Char>>)>()(_session, 0, allocator.value, name));
    _output = name.value;
  }

  final HostOrt _ort;
  final Pointer<bg.OrtSession> _session;
  late final Pointer<Char> _input;
  late final Pointer<Char> _output;

  /// Runs the graph and returns the last two dimensions of its output as rows.
  List<List<double>> run(Float32List data, List<int> shape) {
    final api = _ort._api;
    return using((arena) {
      final buffer = arena<Float>(data.length);
      buffer.asTypedList(data.length).setAll(0, data);
      final dims = arena<Int64>(shape.length);
      for (var i = 0; i < shape.length; i++) {
        dims[i] = shape[i];
      }
      final input = arena<Pointer<bg.OrtValue>>();
      HostOrt._check(
          api,
          api.CreateTensorWithDataAsOrtValue.asFunction<
                  bg.OrtStatusPtr Function(
                      Pointer<bg.OrtMemoryInfo>,
                      Pointer<Void>,
                      int,
                      Pointer<Int64>,
                      int,
                      int,
                      Pointer<Pointer<bg.OrtValue>>)>()(_ort._memory,
              buffer.cast(), data.length * 4, dims, shape.length, 1, input));
      final output = arena<Pointer<bg.OrtValue>>()..value = nullptr;
      final inputs = arena<Pointer<Char>>()..value = _input;
      final outputs = arena<Pointer<Char>>()..value = _output;
      HostOrt._check(
          api,
          api.Run.asFunction<
                  bg.OrtStatusPtr Function(
                      Pointer<bg.OrtSession>,
                      Pointer<bg.OrtRunOptions>,
                      Pointer<Pointer<Char>>,
                      Pointer<Pointer<bg.OrtValue>>,
                      int,
                      Pointer<Pointer<Char>>,
                      int,
                      Pointer<Pointer<bg.OrtValue>>)>()(
              _session, nullptr, inputs, input, 1, outputs, 1, output));
      final info = arena<Pointer<bg.OrtTensorTypeAndShapeInfo>>();
      HostOrt._check(
          api,
          api.GetTensorTypeAndShape.asFunction<
                  bg.OrtStatusPtr Function(Pointer<bg.OrtValue>,
                      Pointer<Pointer<bg.OrtTensorTypeAndShapeInfo>>)>()(
              output.value, info));
      final count = arena<Size>();
      HostOrt._check(
          api,
          api.GetDimensionsCount.asFunction<
              bg.OrtStatusPtr Function(Pointer<bg.OrtTensorTypeAndShapeInfo>,
                  Pointer<Size>)>()(info.value, count));
      final outDims = arena<Int64>(count.value);
      HostOrt._check(
          api,
          api.GetDimensions.asFunction<
              bg.OrtStatusPtr Function(Pointer<bg.OrtTensorTypeAndShapeInfo>,
                  Pointer<Int64>, int)>()(info.value, outDims, count.value));
      final width = outDims[count.value - 1];
      final height = outDims[count.value - 2];
      final raw = arena<Pointer<Void>>();
      HostOrt._check(
          api,
          api.GetTensorMutableData.asFunction<
              bg.OrtStatusPtr Function(Pointer<bg.OrtValue>,
                  Pointer<Pointer<Void>>)>()(output.value, raw));
      final flat = Float32List.fromList(
          raw.value.cast<Float>().asTypedList(width * height));
      api.ReleaseTensorTypeAndShapeInfo.asFunction<
          void Function(Pointer<bg.OrtTensorTypeAndShapeInfo>)>()(info.value);
      final release =
          api.ReleaseValue.asFunction<void Function(Pointer<bg.OrtValue>)>();
      release(output.value);
      release(input.value);
      return [
        for (var y = 0; y < height; y++)
          Float32List.sublistView(flat, y * width, (y + 1) * width),
      ];
    });
  }
}
