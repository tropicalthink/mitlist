import 'package:flutter/widgets.dart';

/// What the squirrel does where it moves (brand/motion; the files are copies
/// in assets/animations/lottie, held to the originals by a test).
enum SquirrelAct {
  /// Breathes, blinks, looks up, lifts the acorn for a bite. Loops: the
  /// welcome screen.
  idle('squirrel-idle'),

  /// Holds the acorn at its mouth and bites. Loops: a long wait.
  nibble('squirrel-nibble'),

  /// Is caught, hides the acorn, whistles, brings it back. Once: About.
  trick('squirrel-trick');

  const SquirrelAct(this.file);

  final String file;

  String get asset => 'assets/animations/lottie/$file.json';

  bool get loops => this != trick;
}

/// An act that is ready to play: how long it is, and its picture at a moment
/// of it (0 to 1).
class SquirrelFilm {
  const SquirrelFilm({required this.length, required this.build});

  final Duration length;
  final Widget Function(Animation<double> at) build;
}
