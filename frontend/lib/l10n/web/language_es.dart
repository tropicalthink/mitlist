import 'package:flutter_localizations/flutter_localizations.dart';

import '../app_localizations_es.dart';
import 'dates_es.dart';
import 'web_language.dart';

final language = WebLanguage(
  code: 'es',
  app: AppLocalizationsEs(),
  material: MaterialLocalizationEs.new,
  cupertino: CupertinoLocalizationEs.new,
  widgets: const WidgetsLocalizationEs(),
  dateSymbols: dateSymbols,
  datePatterns: datePatterns,
);
