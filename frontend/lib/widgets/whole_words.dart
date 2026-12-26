import 'package:flutter/material.dart';

/// Words that are never broken inside a word at large text: one too long for
/// its line is written a little smaller ("Benachrichtigungen" at 200 % on a
/// phone). At ordinary sizes this is a [Text] and measures nothing.
///
/// For a name in a bar that must keep to its lines there is [FittingTitle].
class WholeWords extends StatelessWidget {
  const WholeWords(
    this.text, {
    super.key,
    this.style,
    this.maxLines,
    this.textAlign,
  });

  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextAlign? textAlign;

  /// Text sizes and words below these fit a phone's line anyway.
  static const double _fromScale = 1.15;
  static const int _fromLetters = 9;

  /// How small a long word may get, of its style's size.
  static const double _minScale = 0.6;

  static final _breaks = RegExp(r'[\s\-/]+');

  /// The longest word of [text] that could be too long for a line at the
  /// text size of [scaler]; null when none is.
  static String? _longWord(String text, TextScaler scaler) {
    if (scaler.scale(1) <= _fromScale || text.length < _fromLetters) {
      return null;
    }
    var longest = '';
    for (final word in text.split(_breaks)) {
      if (word.length > longest.length) longest = word;
    }
    return longest.length < _fromLetters ? null : longest;
  }

  /// Whether [styleFor] may answer another style than it was given.
  static bool mayShrink(BuildContext context, String text) =>
      _longWord(text, MediaQuery.textScalerOf(context)) != null;

  /// [style], or a smaller one in which every word of [text] fits a line of
  /// [maxWidth].
  static TextStyle styleFor(
    BuildContext context,
    String text,
    TextStyle? style, {
    required double maxWidth,
  }) {
    final base = style ?? const TextStyle();
    final scaler = MediaQuery.textScalerOf(context);
    final word = _longWord(text, scaler);
    if (word == null || !maxWidth.isFinite || maxWidth <= 0) return base;
    final full = DefaultTextStyle.of(context).style.merge(base);
    final painter = TextPainter(
      text: TextSpan(text: word, style: full),
      textDirection: Directionality.of(context),
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    // A little less than the room: letters are placed on whole pixels.
    final scale = (maxWidth - 1) / painter.width;
    painter.dispose();
    if (scale >= 1) return base;
    return base.copyWith(
        fontSize: (full.fontSize ?? 14) * scale.clamp(_minScale, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    Text words(TextStyle? style) => Text(
          text,
          maxLines: maxLines,
          overflow: maxLines == null ? null : TextOverflow.ellipsis,
          textAlign: textAlign,
          style: style,
        );
    if (!mayShrink(context, text)) return words(style);
    return LayoutBuilder(
      builder: (context, constraints) =>
          words(styleFor(context, text, style, maxWidth: constraints.maxWidth)),
    );
  }
}
