import 'package:flutter_localizations/flutter_localizations.dart';

import '../first/first_words_nl.dart';
import 'dates_nl.dart';
import 'web_language.dart';

final language = WebLanguage(
  code: 'nl',
  first: const FirstWordsNl(),
  material: MaterialLocalizationNl.new,
  cupertino: CupertinoLocalizationNl.new,
  widgets: const WidgetsLocalizationNl(),
  dateSymbols: dateSymbols,
  datePatterns: datePatterns,
);
