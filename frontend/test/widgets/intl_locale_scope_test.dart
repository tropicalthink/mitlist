import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:mitlist/utils/format_currency.dart';
import 'package:mitlist/widgets/intl_locale_scope.dart';

void main() {
  tearDown(() => Intl.defaultLocale = null);

  Future<String> render(WidgetTester tester, Locale locale) async {
    late String shown;
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        supportedLocales: const [Locale('en'), Locale('de')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, child) => IntlLocaleScope(child: child!),
        home: Builder(
          builder: (context) {
            shown = '${formatCurrency(5685, 'EUR')} | '
                '${DateFormat.MMMd().format(DateTime(2026, 12, 8))}';
            shown = shown.replaceAll('\u{a0}', ' ');
            return Text(shown);
          },
        ),
      ),
    );
    return shown;
  }

  testWidgets('money and dates follow the app language', (tester) async {
    expect(await render(tester, const Locale('de')), '56,85 € | 8. Dez.');
    expect(await render(tester, const Locale('en')), '€56.85 | Dec 8');
  });
}
