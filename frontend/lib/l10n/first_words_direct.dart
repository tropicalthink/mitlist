import 'package:flutter/widgets.dart';

import 'app_localizations.dart';
import 'first/first_words.dart';
import 'first/first_words_of_app.dart';

FirstWords firstWordsOf(BuildContext context) => maybeFirstWordsOf(context)!;

/// Null where nothing above has the app's words (a widget on its own).
FirstWords? maybeFirstWordsOf(BuildContext context) =>
    switch (AppLocalizations.of(context)) {
      final app? => FirstWordsOfApp(app),
      null => null,
    };
