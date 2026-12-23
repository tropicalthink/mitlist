/// Whether the source line had a visual mark on it.
enum MarkStatus {
  normal,
  crossedOut,
  checked,

  /// Probably not a list entry: print around the list, a date, a smudge.
  notList,
}

/// What kind of page a photo shows, which decides how it is read.
enum OcrPageKind {
  /// A household list, usually handwritten: lines are read against the
  /// household's own words and the grocery catalog.
  list,

  /// Printed or written text taken as it stands: a receipt, a recipe. Lines
  /// are never rewritten towards a vocabulary, and a long page is read whole.
  document,
}

/// Pixel bounding box within the original image.
class OcrBBox {
  final double left, top, width, height;
  const OcrBBox(this.left, this.top, this.width, this.height);
}

/// Another transcription supported by the same recognizer logits.
///
/// Alternatives are produced locally by CTC beam decoding. They are evidence
/// for the grocery resolver, not extra detected lines and not cloud guesses.
class OcrAlternative {
  final String text;

  /// Probability relative to the strongest beam (1.0 is the strongest).
  final double relativeScore;

  const OcrAlternative({required this.text, required this.relativeScore});
}

/// One OCR-recognised line from the recognition engine.
class OcrLine {
  final String text;

  /// Pixel bounding box within the original image. Null if engine did not
  /// provide position data.
  final OcrBBox? bbox;

  /// Recognition-engine confidence when the engine exposes one. Null means
  /// unavailable, not zero confidence.
  final double? confidence;

  /// Visual state detected from the source pixels. This is separate from the
  /// recognized text because strikethrough strokes are not transcript tokens.
  final MarkStatus markStatus;

  /// Other transcriptions from the same pixels, strongest first.
  final List<OcrAlternative> alternatives;

  const OcrLine({
    required this.text,
    this.bbox,
    this.confidence,
    this.markStatus = MarkStatus.normal,
    this.alternatives = const [],
  });
}

/// Lines as plain JSON, for a worker that cannot hand objects over.
List<Object?> encodeOcrLines(List<OcrLine> lines) => [
      for (final line in lines)
        [
          line.text,
          line.confidence,
          line.markStatus.name,
          if (line.bbox case final box?)
            [box.left, box.top, box.width, box.height]
          else
            null,
          [
            for (final other in line.alternatives)
              [other.text, other.relativeScore],
          ],
        ],
    ];

List<OcrLine> decodeOcrLines(List<Object?> json) => [
      for (final line in json.cast<List<Object?>>())
        OcrLine(
          text: line[0] as String,
          confidence: (line[1] as num?)?.toDouble(),
          markStatus: MarkStatus.values.byName(line[2] as String),
          bbox: switch (line[3]) {
            [final num l, final num t, final num w, final num h] =>
              OcrBBox(l.toDouble(), t.toDouble(), w.toDouble(), h.toDouble()),
            _ => null,
          },
          alternatives: [
            for (final other in (line[4] as List).cast<List<Object?>>())
              OcrAlternative(
                text: other[0] as String,
                relativeScore: (other[1] as num).toDouble(),
              ),
          ],
        ),
    ];
