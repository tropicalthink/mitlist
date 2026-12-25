import 'package:flutter/widgets.dart';
import 'package:lottie/lottie.dart';

import 'squirrel_act.dart';

/// The only library that knows the player. In a browser it is a file of its
/// own (squirrel_player_deferred.dart), fetched after the first screen.
Future<SquirrelFilm> squirrelFilm(SquirrelAct act) async {
  final composition = await AssetLottie(act.asset).load();
  return SquirrelFilm(
    length: composition.duration,
    build: (at) => Lottie(
      composition: composition,
      controller: at,
      fit: BoxFit.fill,
    ),
  );
}
