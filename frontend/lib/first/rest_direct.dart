import 'package:flutter/widgets.dart';

import 'rest_of_app.dart';
import 'the_rest.dart';

/// The rest of the app, always there.
RestOfApp? get restOfApp => theRest();

Future<RestOfApp> loadRest(Locale locale) async => theRest();

Future<void> loadThings() async {}
