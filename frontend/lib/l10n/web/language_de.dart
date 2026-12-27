import 'package:flutter_localizations/flutter_localizations.dart';

import '../first/first_words_de.dart';
import 'dates_de.dart';
import 'web_language.dart';

final language = WebLanguage(
  code: 'de',
  first: const FirstWordsDe(),
  material: MaterialLocalizationDe.new,
  cupertino: CupertinoLocalizationDe.new,
  widgets: const WidgetsLocalizationDe(),
  dateSymbols: dateSymbols,
  datePatterns: datePatterns,
);
