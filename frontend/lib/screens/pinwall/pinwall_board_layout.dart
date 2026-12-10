import '../../theme/animations.dart';

/// The pinwall board's geometry: the cork's size, a note's footprint at the
/// design text size, and the pinned summary band above the notes.
abstract final class BoardLayout {
  static const double boardW = 3200;
  static const double boardH = 2400;
  // The footprint of a medium note at the text size the board was designed for.
  // Everything that lays out, clamps or measures a card multiplies these by
  // `_cardScale`, so raising the app's text size grows the cards with the text
  // instead of clipping it.
  static const double cardW = 180;
  static const double cardH = 240;
  static const double margin = 80;

  // How far the cards are allowed to grow with the viewer's text size. The lower
  // bound is 1.0 because the board's grid and spacing are tuned for the design
  // size — a "small" text setting should not shrink the cards below it.
  static const double cardScaleMin = 1.0;
  static const double cardScaleMax = 1.4;

  /// The zoom the board opens at, at the very least: below this the note text is
  /// too small to read. Users can still pinch out to `minScale` to see the whole
  /// cork at once.
  static const double minReadableScale = 0.8;

  // Pinned hub-summary band that sits on the cork above the notes.
  static const double summaryStatsW = 600;
  static const double summaryTonightW = 420;
  static const double summaryGap = 40;
  static const double summaryBandH = 300;

  /// Below this shortest side (a phone, either way up) the notes are a
  /// readable column on the cork instead of the free board, which at a phone's
  /// width opens zoomed out with notes cut off at the edges.
  static const double freeBoardMinShortestSide = 600;

  /// A column note never grows wider than this, so a large phone in landscape
  /// keeps a note-shaped note.
  static const double columnNoteMaxW = 480;

  /// The board's zoom out of its hub card, in and out.
  static const Duration zoomDuration = MitlistAnimations.checkToggle;

  /// Every note's pin-in, start to finish, whatever the note count.
  static const Duration pinInDuration = MitlistAnimations.medium;
  static double get summaryRight =>
      margin + summaryStatsW + summaryGap + summaryTonightW;
}
