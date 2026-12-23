/// Taking a photo to read. The list's add line reaches it, so in a browser
/// the camera and the image code behind it load when it is used.
library;

export 'capture_source.dart';
export 'smart_capture_flow.dart'
    if (dart.library.js_interop) 'smart_capture_deferred.dart';
