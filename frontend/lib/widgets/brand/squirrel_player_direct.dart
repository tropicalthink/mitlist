import 'dart:io';

import 'squirrel_act.dart';
import 'squirrel_lottie.dart' as player;

/// Whether the squirrel moves at all. Widget tests stand still unless they
/// ask: a squirrel that breathes for ever never lets a test settle.
bool squirrelMoves = !Platform.environment.containsKey('FLUTTER_TEST');

Future<SquirrelFilm> loadSquirrelFilm(SquirrelAct act) =>
    player.squirrelFilm(act);
