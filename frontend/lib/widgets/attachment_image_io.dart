import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'attachment_image.dart';

final HttpClient _client = HttpClient()
  ..connectionTimeout = const Duration(seconds: 15);

/// How long the server may go silent: before the response starts, and
/// between chunks of the image. Without it a stalled link held the request
/// (and the spinner) forever.
const _silenceTimeout = Duration(seconds: 20);

Future<Uint8List> fetchImageBytes(String url) async {
  final request = await _client.getUrl(Uri.parse(url));
  final response = await request.close().timeout(_silenceTimeout);
  if (response.statusCode != HttpStatus.ok) {
    await response.drain<void>().timeout(_silenceTimeout, onTimeout: () {});
    throw HttpException('Image request failed: ${response.statusCode}',
        uri: Uri.parse(url));
  }
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in response.timeout(_silenceTimeout)) {
    bytes.add(chunk);
  }
  return bytes.takeBytes();
}

AttachmentImageDisk createImageDisk() => _FileDisk();

/// One file per key in the app's cache directory, which the OS may clear.
/// Kept to [_maxFiles]: the oldest go first.
class _FileDisk implements AttachmentImageDisk {
  static const int _maxFiles = 400;
  static const int _keepFiles = 300;

  Future<Directory>? _dir;

  Future<Directory> _directory() => _dir ??= () async {
        final base = await getApplicationCacheDirectory();
        final dir = Directory('${base.path}/attachment_images');
        dir.createSync(recursive: true);
        _prune(dir);
        return dir;
      }();

  /// A file name for any key: attachment ids are UUIDs, but a recipe image
  /// is keyed by its URL.
  static String _name(String key) {
    final name = base64Url.encode(utf8.encode(key)).replaceAll('=', '');
    if (name.length <= 160) return name;
    // Keep file names well under the usual 255-byte limit.
    var hash = 0x811c9dc5;
    for (final unit in key.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    return '${name.substring(0, 120)}-${hash.toRadixString(16)}-${key.length}';
  }

  File _file(Directory dir, String key) => File('${dir.path}/${_name(key)}');

  @override
  Future<Uint8List?> read(String key) async {
    try {
      return await _file(await _directory(), key).readAsBytes();
    } on FileSystemException {
      return null;
    }
  }

  @override
  Future<void> write(String key, Uint8List bytes) async {
    final target = _file(await _directory(), key);
    final partial = File('${target.path}.part');
    await partial.writeAsBytes(bytes, flush: true);
    await partial.rename(target.path);
  }

  static void _prune(Directory dir) {
    try {
      final files = dir.listSync().whereType<File>().toList();
      if (files.length <= _maxFiles) return;
      files.sort(
          (a, b) => a.statSync().modified.compareTo(b.statSync().modified));
      for (final f in files.take(files.length - _keepFiles)) {
        f.deleteSync();
      }
    } on FileSystemException {
      // A cache that cannot be tidied still works.
    }
  }
}
