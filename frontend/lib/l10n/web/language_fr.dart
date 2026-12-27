import 'package:flutter_localizations/flutter_localizations.dart';

import '../first/first_words_fr.dart';
import 'dates_fr.dart';
import 'web_language.dart';

final language = WebLanguage(
  code: 'fr',
  first: const FirstWordsFr(),
  material: MaterialLocalizationFr.new,
  cupertino: CupertinoLocalizationFr.new,
  widgets: const WidgetsLocalizationFr(),
  dateSymbols: dateSymbols,
  datePatterns: datePatterns,
);
