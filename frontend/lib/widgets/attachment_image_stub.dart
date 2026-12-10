import 'package:flutter/foundation.dart';

import 'attachment_image.dart';

/// Web: the widget uses [NetworkImage] and never reaches these.
Future<Uint8List> fetchImageBytes(String url) =>
    throw UnsupportedError('No attachment image fetch on this platform');

AttachmentImageDisk createImageDisk() => _NoDisk();

class _NoDisk implements AttachmentImageDisk {
  @override
  Future<Uint8List?> read(String key) async => null;

  @override
  Future<void> write(String key, Uint8List bytes) async {}
}
