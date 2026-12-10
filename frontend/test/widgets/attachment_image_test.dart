import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/widgets/attachment_image.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

class _MemoryDisk implements AttachmentImageDisk {
  final files = <String, Uint8List>{};

  @override
  Future<Uint8List?> read(String key) async => files[key];

  @override
  Future<void> write(String key, Uint8List bytes) async => files[key] = bytes;
}

void main() {
  test(
      'a photo is fetched once, though every refresh and restart signs a new URL',
      () async {
    final disk = _MemoryDisk();
    final fetched = <String>[];
    Future<Uint8List> fetch(String url) async {
      fetched.add(url);
      return _png;
    }

    // First open, then a refresh with a re-signed URL.
    final cache = AttachmentImageCache(fetch: fetch, disk: disk);
    expect(await cache.bytes('attachment-1', 'https://f.test/a?sig=1'), _png);
    expect(await cache.bytes('attachment-1', 'https://f.test/a?sig=2'), _png);
    // A cold start: a new cache over the same disk, a third signature.
    final restarted = AttachmentImageCache(fetch: fetch, disk: disk);
    expect(
        await restarted.bytes('attachment-1', 'https://f.test/a?sig=3'), _png);

    // ignore: avoid_print
    print('B4 three openings of one photo (first, refresh, cold start): '
        '${fetched.length} fetches');
    expect(fetched, ['https://f.test/a?sig=1']);
  });

  test('two screens asking at once share one fetch', () async {
    var fetches = 0;
    final cache = AttachmentImageCache(
      fetch: (url) async {
        fetches++;
        return _png;
      },
      disk: _MemoryDisk(),
    );
    await Future.wait([
      cache.bytes('attachment-1', 'https://f.test/a?sig=1'),
      cache.bytes('attachment-1', 'https://f.test/a?sig=2'),
    ]);
    expect(fetches, 1);
  });

  test('a re-signed URL is the same image to the in-memory image cache', () {
    const first = AttachmentImageProvider(
        cacheKey: 'attachment-1', url: 'https://f.test/a?sig=1');
    const resigned = AttachmentImageProvider(
        cacheKey: 'attachment-1', url: 'https://f.test/a?sig=2');
    const other = AttachmentImageProvider(
        cacheKey: 'attachment-2', url: 'https://f.test/a?sig=1');
    expect(first, resigned);
    expect(first, isNot(other));
    // Image.network keyed the same photo twice, so each refresh refetched it.
    expect(
      const NetworkImage('https://f.test/a?sig=1'),
      isNot(const NetworkImage('https://f.test/a?sig=2')),
    );
  });
}
