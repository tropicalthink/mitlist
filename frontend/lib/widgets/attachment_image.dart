import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'attachment_image_stub.dart'
    if (dart.library.io) 'attachment_image_io.dart' as platform;

/// Where [AttachmentImageCache] keeps image bytes between launches.
abstract class AttachmentImageDisk {
  Future<Uint8List?> read(String key);
  Future<void> write(String key, Uint8List bytes);
}

/// Image bytes kept in memory, for a browser: the oldest go once they are more
/// than [maxBytes] together.
class MemoryImageStore implements AttachmentImageDisk {
  MemoryImageStore({this.maxBytes = 32 * 1024 * 1024});

  final int maxBytes;
  final Map<String, Uint8List> _images = {};
  int _held = 0;

  @override
  Future<Uint8List?> read(String key) async {
    final image = _images.remove(key);
    if (image != null) _images[key] = image;
    return image;
  }

  @override
  Future<void> write(String key, Uint8List bytes) async {
    _held += bytes.length - (_images.remove(key)?.length ?? 0);
    _images[key] = bytes;
    while (_held > maxBytes && _images.length > 1) {
      _held -= _images.remove(_images.keys.first)!.length;
    }
  }
}

/// Image bytes by attachment id, on disk and shared by every screen.
///
/// The server signs a new URL for an attachment in every response, so a
/// cache keyed by URL (what [Image.network] does, in memory only) misses
/// after each refresh and each cold start. An attachment's bytes never
/// change, so its id is the key, and the URL is only how to fetch it the
/// first time.
class AttachmentImageCache {
  AttachmentImageCache({
    Future<Uint8List> Function(String url)? fetch,
    AttachmentImageDisk? disk,
  })  : _fetch = fetch ?? platform.fetchImageBytes,
        _disk = disk ?? platform.createImageDisk();

  static AttachmentImageCache instance = AttachmentImageCache();

  final Future<Uint8List> Function(String url) _fetch;
  final AttachmentImageDisk _disk;
  final Map<String, Future<Uint8List>> _inFlight = {};

  /// The bytes of the image saved under [key], fetched from [url] when this
  /// device has never had them. Concurrent asks for one key share a fetch.
  Future<Uint8List> bytes(String key, String url) {
    // A block body: an arrow would hand whenComplete the removed future,
    // which it would then wait for, i.e. wait for itself.
    return _inFlight[key] ??= _load(key, url).whenComplete(() {
      _inFlight.remove(key);
    });
  }

  /// Keeps [bytes] this device already has (a photo it just uploaded) under
  /// [key], so the attachment paints without being downloaded.
  Future<void> remember(String key, Uint8List bytes) {
    final held = Future.value(bytes);
    _inFlight[key] = held;
    // Unsaved, the image is fetched from its URL next time.
    return _disk.write(key, bytes).catchError((Object _) {}).whenComplete(() {
      if (identical(_inFlight[key], held)) _inFlight.remove(key);
    });
  }

  Future<Uint8List> _load(String key, String url) async {
    final saved = await _disk.read(key);
    if (saved != null) return saved;
    final fresh = await _fetch(url);
    unawaited(_disk.write(key, fresh).catchError((Object _) {}));
    return fresh;
  }
}

/// An [ImageProvider] keyed by [cacheKey] rather than [url], so Flutter's
/// in-memory image cache also survives a re-signed URL.
@immutable
class AttachmentImageProvider extends ImageProvider<AttachmentImageProvider> {
  const AttachmentImageProvider({required this.cacheKey, required this.url});

  final String cacheKey;
  final String url;

  @override
  Future<AttachmentImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    AttachmentImageProvider key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _decode(key, decode),
      scale: 1.0,
      debugLabel: key.cacheKey,
    );
  }

  static Future<ui.Codec> _decode(
    AttachmentImageProvider key,
    ImageDecoderCallback decode,
  ) async {
    final bytes =
        await AttachmentImageCache.instance.bytes(key.cacheKey, key.url);
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) =>
      other is AttachmentImageProvider && other.cacheKey == cacheKey;

  @override
  int get hashCode => cacheKey.hashCode;
}

/// An uploaded photo (a pinwall note's, a receipt, a recipe's) that paints
/// from this device once it has been seen, whatever URL the server signed
/// this time. Use it for every attachment image instead of [Image.network].
class AttachmentImage extends StatelessWidget {
  const AttachmentImage({
    super.key,
    required this.cacheKey,
    required this.url,
    this.width,
    this.height,
    this.fit,
    this.cacheWidth,
    this.placeholder,
    this.errorBuilder,
  });

  /// What identifies the bytes: the attachment id, or for an image that is
  /// not an attachment, its URL.
  final String cacheKey;
  final String url;
  final double? width;
  final double? height;
  final BoxFit? fit;

  /// Decode width in physical pixels, as [Image.network]'s.
  final int? cacheWidth;

  /// Shown until the first frame is ready.
  final Widget? placeholder;
  final ImageErrorWidgetBuilder? errorBuilder;

  @override
  Widget build(BuildContext context) {
    final ImageProvider provider =
        AttachmentImageProvider(cacheKey: cacheKey, url: url);
    final waiting = placeholder;
    return Image(
      image: ResizeImage.resizeIfNeeded(cacheWidth, null, provider),
      width: width,
      height: height,
      fit: fit,
      errorBuilder: errorBuilder,
      frameBuilder: waiting == null
          ? null
          : (context, child, frame, wasSynchronouslyLoaded) =>
              frame == null && !wasSynchronouslyLoaded ? waiting : child,
    );
  }
}
