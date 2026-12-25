import 'display_lang_plain.dart'
    if (dart.library.ui) 'display_lang_device.dart';

/// The 2-letter language the grocery UI labels canonical items in.
///
/// Resolution services are built in many places — some without a Riverpod
/// `ref`, plus the nested scan pipeline — so rather than thread the locale
/// through every constructor we keep one app-wide value (the same pattern as
/// `Intl.defaultLocale`). It is set from `localeProvider` in `app.dart` and
/// defaults to the platform locale. Here and not beside the names' rows, so
/// the add line's words also compile without Flutter (web/first_list.dart).
String groceryDisplayLang = deviceLang();

/// Sets [groceryDisplayLang] from a possibly-null locale code (null = follow the
/// device). Called from `app.dart` whenever the app locale changes.
void setGroceryDisplayLang(String? langCode) {
  groceryDisplayLang =
      (langCode == null || langCode.isEmpty) ? deviceLang() : langCode;
}
