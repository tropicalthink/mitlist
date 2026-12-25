/// The squirrel's player: on phones part of the app, in a browser a file
/// that comes after the first screen.
library;

export 'squirrel_player_direct.dart'
    if (dart.library.js_interop) 'squirrel_player_deferred.dart';
