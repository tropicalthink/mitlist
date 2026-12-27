/// What a browser's plugins do, registered with the rest of the app and not
/// before the first frame (web_plugins/README.md).
library;

export 'web_plugins_direct.dart'
    if (dart.library.js_interop) 'web_plugins_web.dart';
