/// The parts of the app that load on their own in a browser. The first screen
/// (the list and the ways into it) is in the app's main file; everything else
/// is one of these, so a visitor does not wait for screens they have not
/// opened. On phones and desktops all of it is one app, as before.
enum PageArea {
  home,
  lists,
  chores,
  money,
  kitchen,
  calendar,
  you,
  account,
  scanner,
}
