import 'package:flutter_localizations/flutter_localizations.dart';

import '../first/first_words_en.dart';
import 'dates_en.dart';
import 'web_language.dart';

final language = WebLanguage(
  code: 'en',
  first: const FirstWordsEn(),
  material: MaterialLocalizationEn.new,
  cupertino: CupertinoLocalizationEn.new,
  widgets: const WidgetsLocalizationEn(),
  dateSymbols: dateSymbols,
  datePatterns: datePatterns,
);
