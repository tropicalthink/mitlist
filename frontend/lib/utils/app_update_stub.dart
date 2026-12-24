/// Outside a browser the app is all there: nothing to reload or fetch.
Future<bool> reloadIfAppUpdated() async => false;

void sayAppCannotStart() {}

Future<void> whenBrowserIsIdle() async {}

Future<void> saveAppForOffline() async {}

bool savesData() => false;
