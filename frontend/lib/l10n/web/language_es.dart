import 'package:flutter_localizations/flutter_localizations.dart';

import '../first/first_words_es.dart';
import 'dates_es.dart';
import 'web_language.dart';

final language = WebLanguage(
  code: 'es',
  first: const FirstWordsEs(),
  material: MaterialLocalizationEs.new,
  cupertino: CupertinoLocalizationEs.new,
  widgets: const WidgetsLocalizationEs(),
  dateSymbols: dateSymbols,
  datePatterns: datePatterns,
);
