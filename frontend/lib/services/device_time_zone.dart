import 'package:flutter_timezone/flutter_timezone.dart';

/// What [deviceTimeZone] last answered, for what cannot wait: the app asks at
/// its start and before it makes a guest. Null until then.
String? lastDeviceTimeZone;

/// The device's IANA time zone ("Europe/Berlin"), or null where the platform
/// cannot tell (tests, an unsupported platform). A new household starts in
/// it, and a household nobody gave a zone follows its members' devices.
Future<String?> deviceTimeZone() async {
  try {
    final zone = (await FlutterTimezone.getLocalTimezone()).identifier;
    return lastDeviceTimeZone = zone.isEmpty ? null : zone;
  } catch (_) {
    return null;
  }
}
