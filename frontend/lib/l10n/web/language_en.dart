import 'package:flutter_localizations/flutter_localizations.dart';

import '../app_localizations_en.dart';
import 'dates_en.dart';
import 'web_language.dart';

final language = WebLanguage(
  code: 'en',
  app: AppLocalizationsEn(),
  material: MaterialLocalizationEn.new,
  cupertino: CupertinoLocalizationEn.new,
  widgets: const WidgetsLocalizationEn(),
  dateSymbols: dateSymbols,
  datePatterns: datePatterns,
);
