import 'package:flutter_localizations/flutter_localizations.dart';

import '../app_localizations_nl.dart';
import 'dates_nl.dart';
import 'web_language.dart';

final language = WebLanguage(
  code: 'nl',
  app: AppLocalizationsNl(),
  material: MaterialLocalizationNl.new,
  cupertino: CupertinoLocalizationNl.new,
  widgets: const WidgetsLocalizationNl(),
  dateSymbols: dateSymbols,
  datePatterns: datePatterns,
);
