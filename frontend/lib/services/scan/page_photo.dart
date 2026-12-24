import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// A photo as plain bytes, three to a pixel, that any slanted piece can be
/// read from directly. Cutting a line out along its own slant touches only
/// that line's pixels, where turning the whole photo first cost seconds.
class PagePhoto {
  PagePhoto(this.rgb, this.width, this.height)
      : assert(rgb.length >= width * height * 3);

  /// Decodes a photo and stands it upright by its EXIF orientation.
  factory PagePhoto.decode(Uint8List bytes) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) throw const FormatException('Unsupported scan image.');
    final upright = img.bakeOrientation(decoded);
    var photo = PagePhoto(
      upright.convert(numChannels: 3).getBytes(order: img.ChannelOrder.rgb),
      upright.width,
      upright.height,
    );
    while (photo.width * photo.height > kMostPixels) {
      photo = photo._halved();
    }
    return photo;
  }

  /// More than this many pixels are halved while they are taken in, on every
  /// platform: a photo from a 48-megapixel phone would fill a browser tab.
  static const int kMostPixels = 17 * 1000 * 1000;

  /// How many rows [PagePhoto.fromRows] asks for at a time.
  static const int kRows = 256;

  /// From a decoder that gives four bytes a pixel: [rows] has those of [count]
  /// rows from [top] on, a multiple of [kRows]. Taken in piece by piece, so
  /// the whole photo is never there twice.
  factory PagePhoto.fromRows(
      int width, int height, Uint8List Function(int top, int count) rows) {
    var by = 1;
    while ((width ~/ by) * (height ~/ by) > kMostPixels) {
      by *= 2;
    }
    PagePhoto piece(int top, int count) {
      var part = PagePhoto.fromRgba(rows(top, count), width, count);
      for (var b = by; b > 1; b ~/= 2) {
        part = part._halved();
      }
      return part;
    }

    final w = width ~/ by, h = height ~/ by;
    final rgb = Uint8List(w * h * 3);
    for (var y = 0; y < h; y += kRows ~/ by) {
      final count = math.min(kRows, (h - y) * by);
      rgb.setAll(y * w * 3, piece(y * by, count).rgb);
    }
    return PagePhoto(rgb, w, h);
  }

  /// From the four bytes a pixel a browser canvas gives.
  factory PagePhoto.fromRgba(Uint8List rgba, int width, int height) {
    final rgb = Uint8List(width * height * 3);
    for (var i = 0, j = 0; j < rgb.length; i += 4, j += 3) {
      rgb[j] = rgba[i];
      rgb[j + 1] = rgba[i + 1];
      rgb[j + 2] = rgba[i + 2];
    }
    return PagePhoto(rgb, width, height);
  }

  final Uint8List rgb;
  final int width;
  final int height;

  /// The photo at half the size, each pixel the mean of four, so a piece
  /// shrunk a lot is not read from a few stray pixels.
  late final PagePhoto _half = _halved();

  PagePhoto _halved() {
    final w = width ~/ 2, h = height ~/ 2;
    final out = Uint8List(w * h * 3);
    final row = width * 3;
    var o = 0;
    for (var y = 0; y < h; y++) {
      var i = y * 2 * row;
      for (var x = 0; x < w; x++, i += 6) {
        for (var c = 0; c < 3; c++) {
          out[o++] = (rgb[i + c] +
                  rgb[i + c + 3] +
                  rgb[i + c + row] +
                  rgb[i + c + row + 3] +
                  2) >>
              2;
        }
      }
    }
    return PagePhoto(out, w, h);
  }

  /// The photo turned clockwise by [quarters] quarter turns.
  PagePhoto turned(int quarters) {
    final q = quarters % 4;
    if (q == 0) return this;
    final w = q.isOdd ? height : width, h = q.isOdd ? width : height;
    final out = Uint8List(w * h * 3);
    var o = 0;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++, o += 3) {
        final (sx, sy) = switch (q) {
          1 => (y, height - 1 - x),
          2 => (width - 1 - x, height - 1 - y),
          _ => (width - 1 - y, x),
        };
        final i = (sy * width + sx) * 3;
        out[o] = rgb[i];
        out[o + 1] = rgb[i + 1];
        out[o + 2] = rgb[i + 2];
      }
    }
    return PagePhoto(out, w, h);
  }

  /// Reads the slanted rectangle centred on ([cx], [cy]), [boxWidth] along
  /// the direction [radians] and [boxHeight] across it, as [outWidth] by
  /// [outHeight] pixels, and hands each to [write] as red, green and blue
  /// from 0 to 255. Outside the photo its edge goes on.
  void sample({
    required double cx,
    required double cy,
    required double boxWidth,
    required double boxHeight,
    required double radians,
    required int outWidth,
    required int outHeight,
    required void Function(int x, int y, double r, double g, double b) write,
  }) {
    // Whole halvings first, then blend the four nearest pixels.
    if (math.min(boxWidth / outWidth, boxHeight / outHeight) >= 2 &&
        width >= 4 &&
        height >= 4) {
      _half.sample(
        cx: cx / 2,
        cy: cy / 2,
        boxWidth: boxWidth / 2,
        boxHeight: boxHeight / 2,
        radians: radians,
        outWidth: outWidth,
        outHeight: outHeight,
        write: write,
      );
      return;
    }
    final ca = math.cos(radians), sa = math.sin(radians);
    final stepX = boxWidth / outWidth, stepY = boxHeight / outHeight;
    final maxX = width - 1, maxY = height - 1;
    for (var y = 0; y < outHeight; y++) {
      final v = (y + 0.5) * stepY - boxHeight / 2;
      var sx = cx - 0.5 + (0.5 * stepX - boxWidth / 2) * ca - v * sa;
      var sy = cy - 0.5 + (0.5 * stepX - boxWidth / 2) * sa + v * ca;
      for (var x = 0; x < outWidth; x++) {
        final px = sx < 0 ? 0.0 : (sx > maxX ? maxX.toDouble() : sx);
        final py = sy < 0 ? 0.0 : (sy > maxY ? maxY.toDouble() : sy);
        final x0 = px.toInt(), y0 = py.toInt();
        final fx = px - x0, fy = py - y0;
        final i = (y0 * width + x0) * 3;
        final right = x0 < maxX ? 3 : 0;
        final below = y0 < maxY ? width * 3 : 0;
        final w00 = (1 - fx) * (1 - fy), w10 = fx * (1 - fy);
        final w01 = (1 - fx) * fy, w11 = fx * fy;
        double mix(int c) =>
            rgb[i + c] * w00 +
            rgb[i + c + right] * w10 +
            rgb[i + c + below] * w01 +
            rgb[i + c + below + right] * w11;
        write(x, y, mix(0), mix(1), mix(2));
        sx += stepX * ca;
        sy += stepX * sa;
      }
    }
  }
}
