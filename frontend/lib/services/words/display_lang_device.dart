import 'dart:ui' as ui;

String deviceLang() {
  final code = ui.PlatformDispatcher.instance.locale.languageCode;
  return code.isEmpty ? 'en' : code;
}
