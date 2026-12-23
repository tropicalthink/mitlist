import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:mitlist/services/scan/page_photo.dart';
import 'package:mitlist/services/scan/ppocr_inference_native.dart';

img.Image _picture(int width, int height) {
  final image = img.Image(width: width, height: height);
  for (final p in image) {
    p.setRgb(p.x * 7 % 256, p.y * 5 % 256, (p.x + p.y) * 3 % 256);
  }
  return image;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a photo reaches the reader pixel by pixel, whatever its height',
      () async {
    for (final height in [100, 256, 600]) {
      final bytes = img.encodePng(_picture(40, height));
      final photo = (await decodePixels(bytes))!.photo();
      final plain = PagePhoto.decode(bytes);
      expect((photo.width, photo.height), (40, height));
      expect(photo.rgb, plain.rgb);
    }
  });

  test('a photo nobody can decode is left to Dart, which says so', () async {
    expect(await decodePixels(Uint8List(20)), isNull);
  });

  test('a huge photo is halved as it is taken in, the same both ways', () {
    const width = 6000, height = 3003;
    final rgba = Uint8List(width * height * 4);
    for (var i = 0; i < rgba.length; i++) {
      rgba[i] = i * 31 % 251;
    }
    final photo = PagePhoto.fromRows(
        width,
        height,
        (top, count) => Uint8List.sublistView(
            rgba, top * width * 4, (top + count) * width * 4));
    expect((photo.width, photo.height), (3000, 1501));
    int mean(int x, int y, int c) =>
        (rgba[(y * 2 * width + x * 2) * 4 + c] +
            rgba[(y * 2 * width + x * 2 + 1) * 4 + c] +
            rgba[((y * 2 + 1) * width + x * 2) * 4 + c] +
            rgba[((y * 2 + 1) * width + x * 2 + 1) * 4 + c] +
            2) >>
        2;
    for (final (x, y) in [(0, 0), (2999, 1500), (17, 128), (1000, 1279)]) {
      for (var c = 0; c < 3; c++) {
        expect(photo.rgb[(y * 3000 + x) * 3 + c], mean(x, y, c));
      }
    }
  });
}
