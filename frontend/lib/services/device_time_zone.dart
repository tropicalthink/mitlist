import 'package:flutter_timezone/flutter_timezone.dart';

/// The device's IANA time zone ("Europe/Berlin"), or null where the platform
/// cannot tell (tests, an unsupported platform). A new household starts in
/// it, and a household nobody gave a zone follows its members' devices.
Future<String?> deviceTimeZone() async {
  try {
    final zone = (await FlutterTimezone.getLocalTimezone()).identifier;
    return zone.isEmpty ? null : zone;
  } catch (_) {
    return null;
  }
}
