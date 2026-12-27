# Plugins a browser starts without

`flutter build web` registers every plugin of the app before the first frame,
and with it comes the code of each: 40 KB of the first download for things the
first list never does. Flutter lets a direct dependency stand in for a plugin's
own web side, so each of these does, and does nothing. The real ones are
registered with the rest of the app (`lib/first/web_plugins_web.dart`); those
of Firebase and the local notifications never, as a browser uses neither.

They name only the web as their platform: phones do not see them. A new plugin
with a web side of its own gets one too, unless the first list needs it
(`test/structure/first_load_test.dart`).
