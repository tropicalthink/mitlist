import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

/// Keeps `Intl.defaultLocale` on the app's language, so every `DateFormat`
/// and money format without an explicit locale (`formatCurrency`) writes dates
/// and amounts the way the reader does: "8. Dez." and "56,85 €" in German.
///
/// Sits in `MaterialApp.builder`, below `Localizations`.
class IntlLocaleScope extends StatelessWidget {
  const IntlLocaleScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.maybeLocaleOf(context);
    if (locale != null) {
      Intl.defaultLocale = Intl.canonicalizedLocale(locale.toString());
    }
    return child;
  }
}
