import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'rest_direct.dart' if (dart.library.js_interop) 'rest_deferred.dart';
import 'rest_of_app.dart';

export 'rest_direct.dart' if (dart.library.js_interop) 'rest_deferred.dart';
export 'rest_of_app.dart';

/// [restOfApp], for what is to change when it comes.
final restProvider = StateProvider<RestOfApp?>((ref) => restOfApp);

/// Whether the app shows its pages. Until then the first list stands on its
/// own (app.dart).
final pagesProvider = StateProvider<bool>((ref) => restOfApp != null);
