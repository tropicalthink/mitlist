import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'first/first_page.dart';
import 'first/rest.dart';
import 'l10n/app_language.dart';
import 'l10n/app_locale.dart';
import 'l10n/app_localizations.dart';
import 'providers/locale_provider.dart';
import 'providers/text_settings_provider.dart';
import 'providers/theme_provider.dart';
import 'services/words/display_lang.dart' show setGroceryDisplayLang;
import 'theme/theme.dart';
import 'utils/screen_reader_page.dart';
import 'widgets/focus_ring.dart';
import 'widgets/intl_locale_scope.dart';
import 'widgets/menu_arrow_keys.dart';

/// The app: its look, its language and its pages. In a browser on a first
/// visit there are no pages yet, only the first list ([FirstPage]); they come
/// around it as it stands ([pagesProvider]).
class MitlistApp extends ConsumerStatefulWidget {
  const MitlistApp({super.key});

  @override
  ConsumerState<MitlistApp> createState() => _MitlistAppState();
}

class _MitlistAppState extends ConsumerState<MitlistApp> {
  late final _screenReaderPage = ScreenReaderPage();
  late final _firstPage = FirstPage();

  @override
  void initState() {
    super.initState();
    if (kIsWeb) _screenReaderPage.start();
  }

  @override
  void dispose() {
    if (kIsWeb) _screenReaderPage.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rest = ref.watch(pagesProvider) ? ref.watch(restProvider) : null;
    final pages = rest?.pages(ref) ?? _firstPage.config;
    final themeMode = ref.watch(themeModeProvider);
    final accent = ref.watch(effectiveAccentProvider);
    final boldText = ref.watch(boldTextProvider);
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    final locale = ref.watch(localeProvider);
    // Keep the grocery label language in sync with the app locale so canonical
    // items render in the user's language (de/en/fr/es shipped in the seed).
    setGroceryDisplayLang(locale?.languageCode);

    return MaterialApp.router(
      title: 'mitlist',
      debugShowCheckedModeBanner: false,
      theme: MitlistTheme.lightWith(accent,
          boldText: boldText, highContrast: highContrast),
      darkTheme: MitlistTheme.darkWith(accent,
          boldText: boldText, highContrast: highContrast),
      themeMode: themeMode,
      routerConfig: pages,
      locale: locale,
      localizationsDelegates: rest == null
          ? firstLocalizationsDelegates
          : appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      localeListResolutionCallback: resolveAppLocale,
      builder: (context, child) {
        final textSize = ref.watch(textSizeProvider);
        final mediaQuery = MediaQuery.of(context);

        var data = mediaQuery;
        if (textSize != TextSizeOption.defaultSize) {
          // Composed with whatever the platform asks for, so the app setting
          // reads as "a bit bigger than my phone already makes it".
          data = data.copyWith(
            textScaler: TextScaler.linear(
              mediaQuery.textScaler.scale(1.0) * textSize.scale,
            ),
          );
        }

        // Around the frame, not inside it: the sync bar hands the
        // status-bar strip over to the pages as it comes and goes (AppFrame),
        // which a MediaQuery of its own inside would undo.
        var content = rest?.around(child!) ?? child!;
        if (data != mediaQuery) {
          content = MediaQuery(data: data, child: content);
        }
        content = MenuArrowKeys(child: FocusRing(child: content));

        return IntlLocaleScope(child: content);
      },
    );
  }
}
