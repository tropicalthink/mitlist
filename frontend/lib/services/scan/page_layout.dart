import 'dart:math' as math;
import 'dart:typed_data';

import 'ppocr_processor.dart';

/// One piece of text on the photo, lying along its own slant.
class TextStrip {
  const TextStrip({
    required this.cx,
    required this.cy,
    required this.width,
    required this.height,
    required this.radians,
    required this.score,
  });

  final double cx;
  final double cy;
  final double width;
  final double height;
  final double radians;
  final double score;
}

/// Where the text is on a photo and how the page lies on it.
class PageLayout {
  const PageLayout(this.strips, this.skew, {this.sideways = false});

  final List<TextStrip> strips;

  /// Slant of the page's lines (radians, positive: down to the right).
  final double skew;

  /// Most lines run up or down the photo: it was taken a quarter turned.
  final bool sideways;

  /// Finds the text in the detector's [map] of a photo of [photoWidth] by
  /// [photoHeight].
  ///
  /// Each connected patch becomes a strip along its own slant, so the lines
  /// of a curled receipt or a list held at an angle are each cut straight. A
  /// patch too short to show a slant lies like the rest of the page.
  factory PageLayout.fromDetector(
    List<List<double>> map, {
    required int photoWidth,
    required int photoHeight,
    double threshold = 0.2,
    double boxThreshold = 0.45,
    double unclipRatio = 1.4,
  }) {
    if (map.isEmpty || map.first.isEmpty) return const PageLayout([], 0);
    final height = map.length, width = map.first.length;
    final visited = Uint8List(width * height);
    final queue = Int32List(width * height);
    final patches = <_Patch>[];
    for (var startY = 0; startY < height; startY++) {
      final startRow = map[startY];
      for (var startX = 0; startX < width; startX++) {
        final start = startY * width + startX;
        if (visited[start] != 0 || startRow[startX] <= threshold) continue;
        var head = 0, tail = 0;
        queue[tail++] = start;
        visited[start] = 1;
        var scoreSum = 0.0;
        while (head < tail) {
          final index = queue[head++];
          final y = index ~/ width, x = index % width;
          scoreSum += map[y][x];
          for (var ny = math.max(0, y - 1); ny <= y + 1 && ny < height; ny++) {
            final row = map[ny];
            for (var nx = math.max(0, x - 1); nx <= x + 1 && nx < width; nx++) {
              final next = ny * width + nx;
              if (visited[next] != 0 || row[nx] <= threshold) continue;
              visited[next] = 1;
              queue[tail++] = next;
            }
          }
        }
        if (tail < 10 || scoreSum / tail < boxThreshold) continue;
        patches.add(_Patch(
          Int32List.fromList(Int32List.sublistView(queue, 0, tail)),
          width,
          scoreSum / tail,
          photoWidth / width,
          photoHeight / height,
        ));
      }
    }

    var across = 0, down = 0;
    for (final patch in patches) {
      final slant = patch.slant;
      if (slant == null) continue;
      if (slant.abs() <= math.pi / 4) {
        across += patch.pixels.length;
      } else {
        down += patch.pixels.length;
      }
    }
    final skew = _median([
      for (final patch in patches)
        if (patch.slant case final slant? when slant.abs() <= math.pi / 4)
          (slant, patch.pixels.length),
    ]);
    return PageLayout(
      [
        for (final patch in patches)
          if (patch.strip(skew, unclipRatio) case final strip?) strip,
      ],
      skew,
      sideways: down > across * 2,
    );
  }

  static double _median(List<(double, int)> weighted) {
    if (weighted.length < 3) return 0;
    weighted.sort((a, b) => a.$1.compareTo(b.$1));
    final total = weighted.fold<int>(0, (sum, item) => sum + item.$2);
    var running = 0;
    for (final (value, weight) in weighted) {
      running += weight;
      if (running * 2 >= total) return value;
    }
    return weighted.last.$1;
  }

  /// [strip] on the page laid straight, around the photo's centre.
  PpOcrRegion onPage(TextStrip strip, int photoWidth, int photoHeight) {
    final ca = math.cos(skew), sa = math.sin(skew);
    final dx = strip.cx - photoWidth / 2, dy = strip.cy - photoHeight / 2;
    final x = photoWidth / 2 + dx * ca + dy * sa;
    final y = photoHeight / 2 - dx * sa + dy * ca;
    return PpOcrRegion(
      left: (x - strip.width / 2).round(),
      top: (y - strip.height / 2).round(),
      right: (x + strip.width / 2).round(),
      bottom: (y + strip.height / 2).round(),
      score: strip.score,
    );
  }

  /// The upright box on the photo that covers [region] of the straight page.
  PpOcrRegion onPhoto(PpOcrRegion region, int photoWidth, int photoHeight) {
    final ca = math.cos(skew), sa = math.sin(skew);
    final xs = <double>[], ys = <double>[];
    for (final x in [region.left, region.right]) {
      for (final y in [region.top, region.bottom]) {
        final dx = x - photoWidth / 2, dy = y - photoHeight / 2;
        xs.add(photoWidth / 2 + dx * ca - dy * sa);
        ys.add(photoHeight / 2 + dx * sa + dy * ca);
      }
    }
    final left = xs.reduce(math.min).floor().clamp(0, photoWidth - 1);
    final top = ys.reduce(math.min).floor().clamp(0, photoHeight - 1);
    return PpOcrRegion(
      left: left,
      top: top,
      right: xs.reduce(math.max).ceil().clamp(left + 1, photoWidth),
      bottom: ys.reduce(math.max).ceil().clamp(top + 1, photoHeight),
      score: region.score,
    );
  }
}

/// A connected patch of the detector's map, measured in photo pixels.
class _Patch {
  _Patch(this.pixels, this.width, this.score, this.scaleX, this.scaleY) {
    var sx = 0.0, sy = 0.0, sxx = 0.0, syy = 0.0, sxy = 0.0;
    for (final index in pixels) {
      final x = (index % width + 0.5) * scaleX;
      final y = (index ~/ width + 0.5) * scaleY;
      sx += x;
      sy += y;
      sxx += x * x;
      syy += y * y;
      sxy += x * y;
    }
    final n = pixels.length;
    final mx = sx / n, my = sy / n;
    final cxx = sxx / n - mx * mx, cyy = syy / n - my * my;
    final cxy = sxy / n - mx * my;
    final spread = math.sqrt((cxx - cyy) * (cxx - cyy) + 4 * cxy * cxy);
    final major = cxx + cyy + spread, minor = cxx + cyy - spread;
    // Only a patch about three times as long as high shows a slant.
    slant = n >= 40 && minor > 0 && major / minor >= 9
        ? 0.5 * math.atan2(2 * cxy, cxx - cyy)
        : null;
  }

  final Int32List pixels;
  final int width;
  final double score;
  final double scaleX;
  final double scaleY;
  late final double? slant;

  TextStrip? strip(double skew, double unclipRatio) {
    final own = slant;
    final radians = own != null && own.abs() <= math.pi / 4 ? own : skew;
    final ca = math.cos(radians), sa = math.sin(radians);
    var minU = double.infinity, maxU = double.negativeInfinity;
    var minV = double.infinity, maxV = double.negativeInfinity;
    for (final index in pixels) {
      final x = (index % width + 0.5) * scaleX;
      final y = (index ~/ width + 0.5) * scaleY;
      final u = x * ca + y * sa, v = y * ca - x * sa;
      if (u < minU) minU = u;
      if (u > maxU) maxU = u;
      if (v < minV) minV = v;
      if (v > maxV) maxV = v;
    }
    final length = maxU - minU + scaleX, across = maxV - minV + scaleY;
    if (length < 3 * scaleX || across < 3 * scaleY) return null;
    // The detector marks the core of a line; Paddle's "unclip" grows it back.
    final grow = math.max(
        2 * scaleY, length * across * unclipRatio / (2 * (length + across)));
    final u = (minU + maxU) / 2, v = (minV + maxV) / 2;
    final strip = TextStrip(
      cx: u * ca - v * sa,
      cy: u * sa + v * ca,
      width: length + 2 * grow,
      height: across + 2 * grow,
      radians: radians,
      score: score,
    );
    return strip.width < 8 || strip.height < 8 ? null : strip;
  }
}
