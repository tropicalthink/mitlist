import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Model-ready tensor plus the resized image used to produce it.
class PpOcrImageTensor {
  const PpOcrImageTensor({
    required this.data,
    required this.width,
    required this.height,
  });

  final Float32List data;
  final int width;
  final int height;
}

/// Axis-aligned text region in original-image pixels.
class PpOcrRegion {
  const PpOcrRegion({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    required this.score,
  });

  final int left;
  final int top;
  final int right;
  final int bottom;
  final double score;

  int get width => right - left;
  int get height => bottom - top;
  double get centerY => (top + bottom) / 2;
}

class PpOcrRecognizedRegion {
  const PpOcrRecognizedRegion({
    required this.region,
    required this.text,
    required this.confidence,
    this.crossedOut = false,
    this.alternatives = const [],
  });

  final PpOcrRegion region;
  final String text;
  final double confidence;
  final bool crossedOut;
  final List<PpOcrDecodedText> alternatives;
}

class PpOcrDecodedText {
  const PpOcrDecodedText(this.text, this.confidence);

  final String text;
  final double confidence;
}

/// Portable PP-OCRv6 image transforms and post-processing.
///
/// This intentionally uses only Dart and `package:image`; phones and browsers
/// run exactly the same code. ONNX Runtime is responsible only for graph execution.
class PpOcrProcessor {
  const PpOcrProcessor();

  img.Image decode(Uint8List bytes) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) throw const FormatException('Unsupported scan image.');
    return img.bakeOrientation(decoded);
  }

  img.Image crop(img.Image source, PpOcrRegion region) {
    final verticalPad = math.max(2, (region.height * 0.08).round());
    final horizontalPad = math.max(2, (region.height * 0.04).round());
    final left = math.max(0, region.left - horizontalPad);
    final top = math.max(0, region.top - verticalPad);
    final right = math.min(source.width, region.right + horizontalPad);
    final bottom = math.min(source.height, region.bottom + verticalPad);
    return img.copyCrop(
      source,
      x: left,
      y: top,
      width: right - left,
      height: bottom - top,
    );
  }

  /// Matches Paddle's dynamic recognition resize: 48px high, minimum 320px
  /// tensor width, aspect-preserving content, zero padding, BGR/CHW, [-1, 1].
  PpOcrImageTensor recognitionTensor(img.Image source) {
    const height = 48;
    final contentWidth = math.max(
      1,
      math.min(3200, (height * source.width / source.height).ceil()),
    );
    final width = math.max(320, contentWidth);
    final resized = img.copyResize(
      source,
      width: contentWidth,
      height: height,
      interpolation: img.Interpolation.linear,
    );
    final plane = width * height;
    final tensor = Float32List(plane * 3);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < contentWidth; x++) {
        final pixel = resized.getPixel(x, y);
        final offset = y * width + x;
        tensor[offset] = pixel.b / 127.5 - 1.0;
        tensor[plane + offset] = pixel.g / 127.5 - 1.0;
        tensor[2 * plane + offset] = pixel.r / 127.5 - 1.0;
      }
    }
    return PpOcrImageTensor(data: tensor, width: width, height: height);
  }

  /// The recognizer classes worth decoding for grocery lists: the CTC blank,
  /// the space class, and every Latin-script character. The bundled dictionary
  /// holds 18,708 classes, 18,208 of them CJK and other scripts, which a
  /// German/English/French/Spanish list never contains. Restricting decoding to
  /// this set removes impossible glyphs and makes each timestep ~37× cheaper.
  static Int32List latinClasses(List<String> characters) {
    final allowed = <int>[0];
    for (var i = 0; i < characters.length; i++) {
      if (_isLatinCharacter(characters[i])) allowed.add(i + 1);
    }
    allowed.add(characters.length + 1);
    return Int32List.fromList(allowed);
  }

  static bool _isLatinCharacter(String character) {
    if (character.runes.length != 1) return false;
    final c = character.runes.single;
    return (c >= 0x20 && c <= 0x7E) || // ASCII
        (c >= 0xA0 && c <= 0x24F) || // Latin-1, Extended-A/B (ß ä é ñ œ ½ ×)
        (c >= 0x1E00 && c <= 0x1EFF) || // Latin Extended Additional
        (c >= 0x2010 && c <= 0x2027) || // dashes, quotes, bullets
        c == 0x20AC; // €
  }

  PpOcrDecodedText decodeCtc(
    List<List<double>> logits,
    List<String> characters, {
    Int32List? allowedClasses,
  }) {
    final text = StringBuffer();
    var confidenceSum = 0.0;
    var emitted = 0;
    var previous = -1;
    for (final timestep in logits) {
      if (timestep.isEmpty) continue;
      var bestIndex = 0;
      var bestScore = timestep.first;
      if (allowedClasses == null) {
        for (var index = 1; index < timestep.length; index++) {
          if (timestep[index] > bestScore) {
            bestIndex = index;
            bestScore = timestep[index];
          }
        }
      } else {
        for (final index in allowedClasses) {
          if (index < timestep.length && timestep[index] > bestScore) {
            bestIndex = index;
            bestScore = timestep[index];
          }
        }
      }
      if (bestIndex != 0 && bestIndex != previous) {
        if (bestIndex <= characters.length) {
          text.write(characters[bestIndex - 1]);
        } else if (bestIndex == characters.length + 1) {
          text.write(' ');
        }
        confidenceSum += bestScore;
        emitted++;
      }
      previous = bestIndex;
    }
    return PpOcrDecodedText(
      text.toString().trim(),
      emitted == 0 ? 0 : confidenceSum / emitted,
    );
  }

  /// Returns the greedy CTC result followed by distinct prefix-beam readings.
  ///
  /// PP-OCR's exported post-process is CTC. Greedy decoding discards every
  /// second-best character even when a whole-word alternative is plausible.
  /// Keeping a very small beam lets the later on-device grocery resolver use
  /// German vocabulary and household history without another model run.
  List<PpOcrDecodedText> decodeCtcCandidates(
    List<List<double>> logits,
    List<String> characters, {
    int beamWidth = 8,
    int classesPerStep = 6,
    int maxAlternatives = 5,
    Int32List? allowedClasses,
  }) {
    final greedy =
        decodeCtc(logits, characters, allowedClasses: allowedClasses);
    if (logits.isEmpty || beamWidth < 2 || classesPerStep < 2) {
      return [greedy];
    }
    // Whether the graph emits probabilities or raw logits is a property of
    // the model, so decide once rather than per timestep.
    final firstStep = logits.firstWhere((step) => step.isNotEmpty,
        orElse: () => const <double>[]);
    final emitsProbabilities = _looksLikeProbabilities(firstStep);

    var beams = <String, _CtcBeam>{
      '': const _CtcBeam(
          tokens: [], blank: 0, nonBlank: double.negativeInfinity),
    };
    for (final timestep in logits) {
      if (timestep.isEmpty) continue;
      // Work on the allowed classes only; `classOf` maps a position in that
      // compact view back to the model's class index.
      final values = allowedClasses == null
          ? timestep
          : [
              for (final index in allowedClasses)
                if (index < timestep.length) timestep[index],
            ];
      int classOf(int position) =>
          allowedClasses == null ? position : allowedClasses[position];
      final logProbabilities = _asLogProbabilities(values, emitsProbabilities);
      final topPositions = _topClassIndices(logProbabilities, classesPerStep);
      // Position 0 is the blank in both views.
      if (!topPositions.contains(0)) topPositions.add(0);
      final next = <String, _CtcBeam>{};

      void updateBlank(_CtcBeam source, double score) {
        final key = _tokenKey(source.tokens);
        final current = next[key];
        next[key] = _CtcBeam(
          tokens: source.tokens,
          blank: _logAdd(current?.blank ?? double.negativeInfinity, score),
          nonBlank: current?.nonBlank ?? double.negativeInfinity,
        );
      }

      void updateNonBlank(List<int> tokens, double score) {
        final key = _tokenKey(tokens);
        final current = next[key];
        next[key] = _CtcBeam(
          tokens: current?.tokens ?? tokens,
          blank: current?.blank ?? double.negativeInfinity,
          nonBlank:
              _logAdd(current?.nonBlank ?? double.negativeInfinity, score),
        );
      }

      for (final beam in beams.values) {
        final total = _logAdd(beam.blank, beam.nonBlank);
        for (final position in topPositions) {
          final logP = logProbabilities[position];
          final classIndex = classOf(position);
          if (classIndex == 0) {
            updateBlank(beam, total + logP);
            continue;
          }
          final previous = beam.tokens.isEmpty ? -1 : beam.tokens.last;
          if (classIndex == previous) {
            // Repeating a class without an intervening blank stays on the same
            // CTC prefix. A repeat after blank appends another character.
            updateNonBlank(beam.tokens, beam.nonBlank + logP);
            updateNonBlank([...beam.tokens, classIndex], beam.blank + logP);
          } else {
            updateNonBlank([...beam.tokens, classIndex], total + logP);
          }
        }
      }
      final ranked = next.values.toList()
        ..sort((a, b) => b.total.compareTo(a.total));
      beams = {
        for (final beam in ranked.take(beamWidth)) _tokenKey(beam.tokens): beam,
      };
    }

    final ranked = beams.values.where((beam) => beam.tokens.isNotEmpty).toList()
      ..sort((a, b) => b.total.compareTo(a.total));
    if (ranked.isEmpty) return [greedy];
    final strongest = ranked.first.total;
    final results = <PpOcrDecodedText>[greedy];
    final seen = <String>{greedy.text};
    for (final beam in ranked) {
      final text = _decodeTokens(beam.tokens, characters).trim();
      if (text.isEmpty || !seen.add(text)) continue;
      results.add(PpOcrDecodedText(text, math.exp(beam.total - strongest)));
      if (results.length > maxAlternatives) break;
    }
    return results;
  }

  /// Pieces of one printed line that belong together, left to right. Print is
  /// set so tight that the boxes of two rows overlap, so a piece only follows
  /// one that ends where it begins, at the same height.
  List<List<PpOcrRecognizedRegion>> printedRuns(
    List<PpOcrRecognizedRegion> input,
  ) {
    final pending = input.where((line) => line.text.trim().isNotEmpty).toList()
      ..sort((a, b) => a.region.left.compareTo(b.region.left));
    final runs = <List<PpOcrRecognizedRegion>>[];
    for (final piece in pending) {
      List<PpOcrRecognizedRegion>? target;
      var nearest = double.infinity;
      for (final run in runs) {
        final last = run.last.region;
        final height = math.min(last.height, piece.region.height);
        final gap = piece.region.left - last.right;
        final apart = (piece.region.centerY - last.centerY).abs();
        if (gap < -0.5 * height || gap > kColumnGapLineHeights * height) {
          continue;
        }
        if (apart <= height * 0.35 && apart < nearest) {
          nearest = apart;
          target = run;
        }
      }
      (target ?? (runs..add(<PpOcrRecognizedRegion>[])).last).add(piece);
    }
    return runs;
  }

  /// The rows of a handwritten list, each left to right. Hands write aslant
  /// and tight, so the boxes of two lines overlap; but two pieces that stand
  /// over one another are never one line.
  List<List<PpOcrRecognizedRegion>> listRows(
    List<PpOcrRecognizedRegion> input,
  ) {
    final pending = input.where((line) => line.text.trim().isNotEmpty).toList()
      ..sort((a, b) => a.region.left.compareTo(b.region.left));
    final rows = <List<PpOcrRecognizedRegion>>[];
    for (final piece in pending) {
      List<PpOcrRecognizedRegion>? target;
      var nearest = double.infinity;
      for (final row in rows) {
        // What is crossed out is no part of what stands beside it.
        if (row.last.crossedOut != piece.crossedOut) continue;
        final last = row.last.region;
        final height = math.min(last.height, piece.region.height);
        final gap = piece.region.left - last.right;
        if (gap < -kRowOverlap * height ||
            gap > kColumnGapLineHeights * height) {
          continue;
        }
        final apart = (piece.region.centerY - last.centerY).abs() / height;
        if (apart <= kRowApart && apart < nearest) {
          nearest = apart;
          target = row;
        }
      }
      (target ?? (rows..add(<PpOcrRecognizedRegion>[])).last).add(piece);
    }
    return rows;
  }

  /// How far a piece of a row may reach back into the one before it, and how
  /// far its middle may stand above or below, in line heights.
  static const double kRowOverlap = 0.8;
  static const double kRowApart = 0.5;

  /// A horizontal gap wider than this many line heights separates columns.
  static const double kColumnGapLineHeights = 1.6;

  /// Joins fragments occupying the same visual row. This recovered split
  /// phrases such as `Olive | oil` and reduced unmatched sample predictions
  /// from nine to two in the six-image benchmark.
  List<PpOcrRecognizedRegion> mergeLineFragments(
    List<PpOcrRecognizedRegion> input, {
    List<List<PpOcrRecognizedRegion>>? rows,
  }) {
    final merged = <PpOcrRecognizedRegion>[];
    for (final group in rows ?? printedRuns(input)) {
      final left = group.map((e) => e.region.left).reduce(math.min);
      final top = group.map((e) => e.region.top).reduce(math.min);
      final right = group.map((e) => e.region.right).reduce(math.max);
      final bottom = group.map((e) => e.region.bottom).reduce(math.max);
      final joined = group
          .map((e) => e.text.trim())
          .join(' ')
          .replaceAll(RegExp(r'-\s+'), '-')
          .trim();
      merged.add(PpOcrRecognizedRegion(
        region: PpOcrRegion(
          left: left,
          top: top,
          right: right,
          bottom: bottom,
          score: group.map((e) => e.region.score).reduce(math.min),
        ),
        text: joined,
        confidence: group.map((e) => e.confidence).reduce(math.min),
        crossedOut: group.any((e) => e.crossedOut),
        alternatives: _mergeAlternatives(group, joined),
      ));
    }
    merged.sort((a, b) => a.region.centerY.compareTo(b.region.centerY));
    return merged;
  }

  List<PpOcrDecodedText> _mergeAlternatives(
    List<PpOcrRecognizedRegion> group,
    String primary,
  ) {
    var combinations = <PpOcrDecodedText>[const PpOcrDecodedText('', 1)];
    for (final region in group) {
      final choices = <PpOcrDecodedText>[
        PpOcrDecodedText(region.text, 1),
        ...region.alternatives,
      ];
      final next = <PpOcrDecodedText>[];
      for (final prefix in combinations) {
        for (final choice in choices) {
          final text = '${prefix.text} ${choice.text}'
              .trim()
              .replaceAll(RegExp(r'-\s+'), '-');
          next.add(PpOcrDecodedText(
            text,
            prefix.confidence * choice.confidence,
          ));
        }
      }
      next.sort((a, b) => b.confidence.compareTo(a.confidence));
      final seen = <String>{};
      combinations = [
        for (final candidate in next)
          if (seen.add(candidate.text)) candidate,
      ].take(8).toList();
    }
    return combinations
        .where((candidate) => candidate.text != primary)
        .take(5)
        .toList(growable: false);
  }

  /// The longest unbroken stroke through the middle of [crop], as a share of
  /// its width.
  double strikeRun(img.Image crop) {
    if (crop.width < 24 || crop.height < 12) return 0;
    final gray = img.grayscale(crop);
    var mean = 0.0;
    for (final pixel in gray) {
      mean += pixel.r;
    }
    mean /= gray.width * gray.height;
    final darkThreshold = math.min(160.0, mean - 35.0);
    if (darkThreshold < 40) return 0;
    final startY = (gray.height * 0.25).floor();
    final endY = (gray.height * 0.75).ceil();
    // A strike is one unbroken stroke across the word. Counting dark pixels
    // per row also fires on a thick pen's letters ("Eis": the E's bar, the i,
    // the s), which leave gaps between them; the longest run does not.
    final maxGap = math.max(2, (gray.height * 0.06).round());
    var longestRun = 0;
    for (var y = startY; y < endY; y++) {
      var run = 0;
      var gap = 0;
      for (var x = 0; x < gray.width; x++) {
        if (gray.getPixel(x, y).r < darkThreshold) {
          run += gap + 1;
          gap = 0;
        } else if (run > 0 && ++gap > maxGap) {
          longestRun = math.max(longestRun, run);
          run = 0;
          gap = 0;
        }
      }
      longestRun = math.max(longestRun, run);
    }
    var widest = longestRun / gray.width;

    // A handwritten strike is commonly diagonal, which spreads its pixels
    // across several raster rows and defeats the horizontal projection above.
    // Sample shallow virtual lines through the crop and require continuous ink
    // across most of the width. Ordinary cursive can be dense, but it does not
    // stay aligned to one straight path for that distance.
    final radius = math.max(1, (gray.height * 0.015).round());
    final sampleCount = (gray.width + 1) ~/ 2;
    for (var riseStep = -4; riseStep <= 4; riseStep++) {
      final totalRise = gray.height * riseStep * 0.075;
      for (var centerY = startY; centerY < endY; centerY += 2) {
        var run = 0;
        var best = 0;
        var misses = 0;
        for (var x = 0; x < gray.width; x += 2) {
          final progress = gray.width <= 1 ? 0.0 : x / (gray.width - 1) - 0.5;
          final y = (centerY + totalRise * progress).round();
          var hit = false;
          for (var dy = -radius; dy <= radius; dy++) {
            final sampleY = y + dy;
            if (sampleY >= 0 &&
                sampleY < gray.height &&
                gray.getPixel(x, sampleY).r < darkThreshold) {
              hit = true;
              break;
            }
          }
          if (hit) {
            run += misses + 1;
            misses = 0;
          } else if (run > 0 && ++misses > 1) {
            best = math.max(best, run);
            run = 0;
            misses = 0;
          }
        }
        best = math.max(best, run);
        widest = math.max(widest, best / sampleCount);
      }
    }
    return widest;
  }
}

class _CtcBeam {
  const _CtcBeam({
    required this.tokens,
    required this.blank,
    required this.nonBlank,
  });

  final List<int> tokens;
  final double blank;
  final double nonBlank;
  double get total => _logAdd(blank, nonBlank);
}

double _logAdd(double a, double b) {
  if (a == double.negativeInfinity) return b;
  if (b == double.negativeInfinity) return a;
  final larger = math.max(a, b);
  return larger + math.log(math.exp(a - larger) + math.exp(b - larger));
}

String _tokenKey(List<int> tokens) => tokens.join(',');

bool _looksLikeProbabilities(List<double> values) {
  if (values.isEmpty) return false;
  final sum = values.fold<double>(0, (total, value) => total + value);
  return values.every((value) => value >= 0 && value <= 1) &&
      sum >= 0.8 &&
      sum <= 1.2;
}

/// Log-probabilities over [values], renormalised over just these classes so a
/// restricted class set still forms a distribution.
List<double> _asLogProbabilities(List<double> values, bool areProbabilities) {
  if (areProbabilities) {
    final logs =
        values.map((value) => math.log(math.max(value, 1e-30))).toList();
    final maximum = logs.reduce(math.max);
    final denominator = logs.fold<double>(
        0, (total, value) => total + math.exp(value - maximum));
    final logDenominator = maximum + math.log(denominator);
    return logs.map((value) => value - logDenominator).toList();
  }
  final maximum = values.reduce(math.max);
  final denominator = values.fold<double>(
      0, (total, value) => total + math.exp(value - maximum));
  final logDenominator = maximum + math.log(denominator);
  return values.map((value) => value - logDenominator).toList();
}

List<int> _topClassIndices(List<double> values, int count) {
  final indices = <int>[];
  for (var index = 0; index < values.length; index++) {
    var insertAt = 0;
    while (insertAt < indices.length &&
        values[indices[insertAt]] >= values[index]) {
      insertAt++;
    }
    if (insertAt < count) {
      indices.insert(insertAt, index);
      if (indices.length > count) indices.removeLast();
    }
  }
  return indices;
}

String _decodeTokens(List<int> tokens, List<String> characters) {
  final text = StringBuffer();
  for (final index in tokens) {
    if (index > 0 && index <= characters.length) {
      text.write(characters[index - 1]);
    } else if (index == characters.length + 1) {
      text.write(' ');
    }
  }
  return text.toString();
}
