import '../../pages/app_part.dart';
import '../../utils/app_update.dart';
import 'squirrel_act.dart';
import 'squirrel_lottie.dart' deferred as player;

final _part = AppPart('squirrel', player.loadLibrary);

/// Whether the squirrel moves at all: not for someone who asked their
/// browser to save data, as the player and an act are a download each.
bool squirrelMoves = !savesData();

/// The player comes once the browser has nothing better to do: the screen
/// the squirrel sits on goes first.
Future<SquirrelFilm> loadSquirrelFilm(SquirrelAct act) async {
  if (!_part.loaded) await whenBrowserIsIdle();
  await _part.load();
  return player.squirrelFilm(act);
}
