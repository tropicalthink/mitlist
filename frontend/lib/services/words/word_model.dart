// A small model that reads the letters of a line and says what kind of thing it
// is: its category, its picture, and a point in space where the same thing in
// another language, or a near one, lies close by. It answers for words nobody
// wrote down, and says how sure it is.
//
// Trained by intelligence/words/train.py, which reads letters exactly the same
// way (features.py); test/words/word_model_test.dart holds the two together.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../utils/item_glyph.dart' show foldItemWords;

/// What the model makes of a line.
class WordGuess {
  const WordGuess({
    required this.category,
    required this.categoryChance,
    required this.picture,
    required this.pictureChance,
    required this.chances,
  });

  /// The likeliest category, and how likely: the rest is shared by the others
  /// and "nothing to buy".
  final String category;
  final double categoryChance;

  /// The likeliest picture; the rest is shared by the others and "none fits".
  final String picture;
  final double pictureChance;

  final Map<String, double> chances;
}

class WordModel {
  WordModel._(this._table, this._scales, this._scale, this._buckets, this.dim,
      this._heads, this.categories, this.pictures);

  /// Reads what intelligence/words/export.py wrote.
  factory WordModel.read(ByteData data) {
    final headSize = data.getUint32(0, Endian.little);
    final head = jsonDecode(utf8
            .decode(data.buffer.asUint8List(data.offsetInBytes + 4, headSize)))
        as Map<String, dynamic>;
    var at = 4 + headSize;
    Float32List floats(int n, double step) {
      final out = Float32List(n);
      for (var i = 0; i < n; i++) {
        out[i] = data.getInt16(at + 2 * i, Endian.little) * step;
      }
      at += 2 * n;
      return out;
    }

    final buckets = head['buckets'] as int, dim = head['dim'] as int;
    final heads = {
      for (final MapEntry(:key, :value)
          in (head['heads'] as Map<String, dynamic>).entries)
        key: floats((value as List)[0] as int, (value[1] as num).toDouble()),
    };
    return WordModel._(
      data.buffer
          .asUint8List(data.offsetInBytes + at + buckets, buckets * dim ~/ 2),
      data.buffer.asUint8List(data.offsetInBytes + at, buckets),
      (head['scale'] as num).toDouble(),
      buckets,
      dim,
      heads,
      (head['categories'] as List).cast<String>(),
      (head['pictures'] as List).cast<String>(),
    );
  }

  /// Two numbers a byte, -7 to 7 as 1 to 15; each row in steps of its own,
  /// [_scales] of 255 parts of [_scale].
  final Uint8List _table, _scales;
  final double _scale;
  final int _buckets, dim;
  final Map<String, Float32List> _heads;

  /// The last of each is "none of them" and left out.
  final List<String> categories, pictures;

  /// Where [folded] lies. Longer the more of its letters the model knows, so a
  /// word it never met a part of says little.
  Float32List place(String folded) {
    final sum = Float32List(dim);
    final found = wordFeatures(folded, _buckets);
    for (final bucket in found) {
      final half = dim ~/ 2, row = bucket * half;
      final step = _scales[bucket] / 255;
      for (var i = 0; i < half; i++) {
        final two = _table[row + i];
        sum[2 * i] += step * ((two & 15) - 8);
        sum[2 * i + 1] += step * ((two >> 4) - 8);
      }
    }
    final by = found.isEmpty ? 0.0 : _scale / math.sqrt(found.length);
    for (var i = 0; i < dim; i++) {
      sum[i] *= by;
    }
    return sum;
  }

  WordGuess? guess(String text) {
    final folded = foldItemWords(text);
    if (folded.length < 2) return null;
    var h = place(folded);
    if (_heads['wide0'] case final w0?) {
      final inner = _linear(w0, _heads['wide1']!, h);
      for (var i = 0; i < inner.length; i++) {
        if (inner[i] < 0) inner[i] = 0;
      }
      final more = _linear(_heads['wide2']!, _heads['wide3']!, inner);
      h = Float32List.fromList([for (var i = 0; i < dim; i++) h[i] + more[i]]);
    }
    final c = _chances(_linear(_heads['cat_w']!, _heads['cat_b']!, h));
    final p = _chances(_linear(_heads['pic_w']!, _heads['pic_b']!, h));
    final cat = _best(c, categories.length), pic = _best(p, pictures.length);
    return WordGuess(
      category: categories[cat],
      categoryChance: c[cat],
      picture: pictures[pic],
      pictureChance: p[pic],
      chances: {for (final (i, name) in categories.indexed) name: c[i]},
    );
  }

  static Float32List _linear(Float32List w, Float32List b, Float32List x) {
    final out = Float32List(b.length);
    for (var o = 0; o < b.length; o++) {
      var sum = b[o];
      final row = o * x.length;
      for (var i = 0; i < x.length; i++) {
        sum += w[row + i] * x[i];
      }
      out[o] = sum;
    }
    return out;
  }

  static Float32List _chances(Float32List z) {
    final top = z.reduce(math.max);
    var all = 0.0;
    for (var i = 0; i < z.length; i++) {
      all += z[i] = math.exp(z[i] - top);
    }
    for (var i = 0; i < z.length; i++) {
      z[i] /= all;
    }
    return z;
  }

  static int _best(Float32List p, int n) {
    var best = 0;
    for (var i = 1; i < n; i++) {
      if (p[i] > p[best]) best = i;
    }
    return best;
  }
}

/// The letters of a folded line as places in a table of [buckets] (a power of
/// two): every run of three to five letters within a word and its edges, every
/// whole word, those of the first and last of several words once more as such,
/// and the line as a whole. See features.py.
List<int> wordFeatures(String folded, int buckets) {
  const most = 50, keep = 0x3FFFFFFF;
  final text = ' $folded ';
  final n = math.min(text.length, most);
  final codes = List<int>.generate(n, (i) {
    final c = text.codeUnitAt(i);
    return c >= 97 ? c - 96 : 0;
  }, growable: false);
  var words = -1;
  for (final c in codes) {
    if (c == 0) words++;
  }
  final many = words > 1;
  final out = <int>[];

  int mix(int h) {
    h ^= h >> 15;
    h = (h * 0x2F5B) & keep;
    h ^= h >> 13;
    return h & (buckets - 1);
  }

  void emit(int h, int salt, int word) {
    out.add(mix(h ^ (salt * 7919)));
    if (!many) return;
    if (word == 0) out.add(mix(h ^ ((salt + 16) * 7919)));
    if (word == words - 1) out.add(mix(h ^ ((salt + 32) * 7919)));
  }

  var word = -1;
  var whole = 0;
  for (var i = 0; i < n; i++) {
    if (codes[i] == 0) word++;
    var h = 0;
    for (var size = 1; size <= 5 && i + size <= n; size++) {
      final c = codes[i + size - 1];
      h = (h * 31 + c) & keep;
      if (size >= 3) emit(h, size, word);
      if (size > 1 && c == 0) break;
    }
    whole = codes[i] == 0 ? 0 : (whole * 31 + codes[i]) & keep;
    if (codes[i] != 0 && i + 1 < n && codes[i + 1] == 0) emit(whole, 9, word);
  }
  if (many) {
    var h = 0;
    for (final c in codes) {
      h = (h * 31 + c + 1) & keep;
    }
    out.add(mix(h ^ (12 * 7919)));
  }
  return out;
}
