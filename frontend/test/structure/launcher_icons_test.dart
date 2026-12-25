import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `dart run flutter_launcher_icons` writes more than pictures: it points every
/// `android:icon` it finds at the launcher icon and sets every asset-catalog
/// setting of the Xcode project to the icon's name. Both must be put back.
void main() {
  test('the quick-add tile keeps its own icon', () {
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    final tile = RegExp(r'<service[^>]*QuickAddTileService[^>]*>', dotAll: true)
        .firstMatch(manifest)![0]!;
    expect(tile, contains('android:icon="@drawable/ic_widget_add"'));
  });

  test('the widget extension keeps its colours', () {
    final project =
        File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
    expect(
        project,
        contains(
            'ASSETCATALOG_COMPILER_WIDGET_BACKGROUND_COLOR_NAME = WidgetBackground;'));
    expect(
        project,
        contains(
            'ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;'));
    // Two of the three were already overwritten by an earlier run; the widget
    // extension's own is the one that still says YES.
    expect(
        project,
        contains(
            'ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS = YES;'));
  });

  test('the iPhone icon set holds exactly the pictures it names', () {
    final dir = Directory('ios/Runner/Assets.xcassets/AppIcon.appiconset');
    final contents =
        jsonDecode(File('${dir.path}/Contents.json').readAsStringSync())
            as Map<String, dynamic>;
    final named = {
      for (final image in contents['images'] as List)
        if ((image as Map)['filename'] != null) image['filename'] as String,
    };
    final there = {
      for (final file in dir.listSync())
        if (file.path.endsWith('.png')) file.uri.pathSegments.last,
    };
    expect(there, named);
    final looks = {
      for (final image in contents['images'] as List)
        jsonEncode((image as Map)['appearances'] ?? 'light'),
    };
    expect(looks, hasLength(3), reason: 'light, dark and tinted');
  });

  test('a push and the cook timer show the squirrel in the status bar', () {
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    for (final (name, resource) in [
      ('default_notification_icon', '@drawable/ic_stat_mitlist'),
      ('default_notification_color', '@color/notification_accent'),
    ]) {
      expect(
          manifest,
          matches(RegExp('com\\.google\\.firebase\\.messaging\\.$name"'
              '\\s+android:resource="$resource"')));
    }
    expect(
        File('android/app/src/main/res/values/colors.xml').readAsStringSync(),
        contains('<color name="notification_accent">#F97316</color>'));
    expect(File('lib/services/cook_timer_alarms.dart').readAsStringSync(),
        contains("AndroidInitializationSettings('ic_stat_mitlist')"));
  });

  test('Android has the themed icon and a status-bar icon', () {
    final adaptive =
        File('android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml')
            .readAsStringSync();
    expect(adaptive, contains('<monochrome>'));
    for (final density in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
      expect(
          File('android/app/src/main/res/drawable-$density/ic_stat_mitlist.png')
              .existsSync(),
          isTrue,
          reason: density);
    }
  });
}
