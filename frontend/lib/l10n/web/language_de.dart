import 'package:flutter_localizations/flutter_localizations.dart';

import '../app_localizations_de.dart';
import 'dates_de.dart';
import 'web_language.dart';

final language = WebLanguage(
  code: 'de',
  app: AppLocalizationsDe(),
  material: MaterialLocalizationDe.new,
  cupertino: CupertinoLocalizationDe.new,
  widgets: const WidgetsLocalizationDe(),
  dateSymbols: dateSymbols,
  datePatterns: datePatterns,
);
