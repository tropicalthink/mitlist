// Downloads ONNX Runtime Web, which runs the scanner in a browser:
//
//   dart run tool/fetch_scan_runtime.dart
//
// Needed before a web build only (Dockerfile.prod does it). The models are in
// git (assets/models/scan/) and a phone build brings its own runtime, so that
// needs nothing from here.
//
// The files come from the npm package onnxruntime-web, as jsdelivr serves it,
// and each is checked against its SHA-256. MITLIST_SCAN_RUNTIME_URL names
// another place that serves the same three files.
import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;

const _npm = 'https://cdn.jsdelivr.net/npm/onnxruntime-web@1.31.1/dist';

/// They go to web/scan/.
const _files = {
  'ort.wasm.min.js':
      'b8a78c408c40da65fdc8ba0846f7b2948e92a4c6d6b23cc8e4165e428ad95443',
  'ort-wasm-simd-threaded.mjs':
      '30ed0b5cd1182ede931fea448afb567d4dc705ec957af09f108a2be5f770dac3',
  'ort-wasm-simd-threaded.wasm':
      '4b884c203b0fa48d057be3332c65513ff85aa3c5bddd6946acc0fab7ecda001d',
};

Future<void> main() async {
  final said = Platform.environment['MITLIST_SCAN_RUNTIME_URL'] ?? '';
  final base = (said.isEmpty ? _npm : said).replaceFirst(RegExp(r'/+$'), '');
  final folder = Directory.fromUri(Platform.script.resolve('../web/scan/'));
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 30)
    ..userAgent = 'fetch-scan-runtime';
  try {
    for (final MapEntry(key: name, value: wanted) in _files.entries) {
      final file = File('${folder.path}$name');
      if (file.existsSync() && _hashOf(file.readAsBytesSync()) == wanted) {
        stdout.writeln('ok       $name');
        continue;
      }
      stdout.writeln('fetching $base/$name');
      final bytes = await _get(client, Uri.parse('$base/$name'));
      final got = _hashOf(bytes);
      if (got != wanted) {
        throw StateError('$name is another file: want $wanted, got $got');
      }
      file
        ..createSync(recursive: true)
        ..writeAsBytesSync(bytes);
    }
  } on Exception catch (error) {
    stderr.writeln('$error\nThe scanner will not work in this web build.');
    exitCode = 1;
  } on StateError catch (error) {
    stderr.writeln('${error.message}\nNothing of it was kept.');
    exitCode = 1;
  } finally {
    client.close(force: true);
  }
}

String _hashOf(List<int> bytes) => '${sha256.convert(bytes)}';

/// Three tries: a build should not fail for one dropped connection.
Future<List<int>> _get(HttpClient client, Uri url) async {
  for (var tried = 1;; tried++) {
    try {
      final answer = await (await client.getUrl(url)).close();
      if (answer.statusCode != 200) {
        throw HttpException('${answer.statusCode}', uri: url);
      }
      return [await for (final part in answer) ...part];
    } on IOException {
      if (tried == 3) rethrow;
      await Future<void>.delayed(Duration(seconds: 2 * tried));
    }
  }
}
