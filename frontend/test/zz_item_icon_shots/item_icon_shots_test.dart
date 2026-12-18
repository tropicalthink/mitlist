import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/item_icon.dart';
import 'package:mitlist/widgets/list/list_item_line.dart';

/// A long shopping list drawn with the app's fonts, as PNGs for looking at
/// item pictures (light and dark, English and German, 360 wide). Runs only
/// with ITEM_SHOTS=<dir>: `ITEM_SHOTS=.shots/after flutter test
/// test/zz_item_icon_shots`.
final _out = Platform.environment['ITEM_SHOTS'];

/// (name, canonical id, category, amount, unit, checked, note)
typedef _Line = (String, String?, String, double, String, bool, String);

const _lines = <String, List<_Line>>{
  'en': [
    ('Oat milk', 'oat_milk', 'dairy', 2, 'l', false, ''),
    ('Eggs', 'eggs', 'dairy', 10, '', false, ''),
    ('Sourdough bread', null, '', 1, '', false, ''),
    ('Bananas', 'banana', 'produce', 6, '', false, 'not too ripe'),
    ('Cherry tomatoes', 'cherry_tomato', 'produce', 1, '', false, ''),
    ('Red bell pepper', 'bell_pepper', 'produce', 2, '', false, ''),
    ('Blueberries', 'blueberry', 'produce', 1, '', false, ''),
    ('Ginger', 'ginger', 'produce', 1, '', false, ''),
    ('Garlic', 'garlic', 'produce', 1, '', false, ''),
    ('Onions', 'onion', 'produce', 1, 'kg', false, ''),
    ('Carrots', 'carrot', 'produce', 1, 'kg', false, ''),
    ('Spinach', 'spinach', 'produce', 1, '', false, ''),
    ('Chickpeas', 'chickpeas', 'pantry', 2, '', false, ''),
    ('Spaghetti', 'spaghetti', 'pantry', 500, 'g', false, ''),
    ('Basmati rice', 'basmati_rice', 'pantry', 1, 'kg', false, ''),
    ('Olive oil', 'olive_oil', 'pantry', 1, '', false, ''),
    ('Peanut butter', 'peanut_butter', 'spreads', 1, '', false, ''),
    ('Cream cheese', 'cream_cheese', 'dairy', 1, '', false, ''),
    ('Greek yogurt', 'greek_yogurt', 'dairy', 1, '', false, ''),
    ('Chicken breast', 'chicken_breast', 'meat', 600, 'g', false, ''),
    ('Salmon fillet', 'salmon', 'fish', 2, '', false, ''),
    ('Frozen peas', 'frozen_peas', 'frozen', 1, '', false, ''),
    ('Coffee beans', 'coffee_beans', 'beverages', 1, '', false, ''),
    ('Sparkling water', 'sparkling_water', 'beverages', 6, '', false, ''),
    ('Red wine', 'red_wine', 'beverages', 1, '', false, ''),
    ('Dark chocolate', 'dark_chocolate', 'snacks', 2, '', false, ''),
    ('Toilet paper', 'toilet_paper', 'household', 1, '', false, ''),
    ('Dish soap', 'dish_soap', 'household', 1, '', false, ''),
    ('Toothbrush', null, '', 2, '', false, ''),
    ('Sponges', 'sponge', 'household', 1, '', false, ''),
    ('Cat food', 'cat_food', 'pet', 12, '', false, ''),
    ('Fassi', null, '', 1, '', false, ''),
    ('Butter', 'butter', 'dairy', 1, '', true, ''),
    ('Apples', 'apple', 'produce', 1, 'kg', true, ''),
    ('Cheddar', 'cheddar', 'dairy', 1, '', true, ''),
    ('Lemons', 'lemon', 'produce', 3, '', true, ''),
  ],
  'de': [
    ('Hafermilch', 'oat_milk', 'dairy', 2, 'l', false, ''),
    ('Eier', 'eggs', 'dairy', 10, '', false, ''),
    ('Sauerteigbrot', null, '', 1, '', false, ''),
    ('Bananen', 'banana', 'produce', 6, '', false, 'nicht zu reif'),
    ('Kirschtomaten', 'cherry_tomato', 'produce', 1, '', false, ''),
    ('Rote Paprika', 'bell_pepper', 'produce', 2, '', false, ''),
    ('Heidelbeeren', 'blueberry', 'produce', 1, '', false, ''),
    ('Ingwer', 'ginger', 'produce', 1, '', false, ''),
    ('Knoblauch', 'garlic', 'produce', 1, '', false, ''),
    ('Zwiebeln', 'onion', 'produce', 1, 'kg', false, ''),
    ('Karotten', 'carrot', 'produce', 1, 'kg', false, ''),
    ('Blattspinat', 'spinach', 'produce', 1, '', false, ''),
    ('Kichererbsen', 'chickpeas', 'pantry', 2, '', false, ''),
    ('Spaghetti', 'spaghetti', 'pantry', 500, 'g', false, ''),
    ('Basmatireis', 'basmati_rice', 'pantry', 1, 'kg', false, ''),
    ('Olivenöl', 'olive_oil', 'pantry', 1, '', false, ''),
    ('Erdnussbutter', 'peanut_butter', 'spreads', 1, '', false, ''),
    ('Frischkäse', 'cream_cheese', 'dairy', 1, '', false, ''),
    ('Griechischer Joghurt', 'greek_yogurt', 'dairy', 1, '', false, ''),
    ('Hähnchenbrust', 'chicken_breast', 'meat', 600, 'g', false, ''),
    ('Lachsfilet', 'salmon', 'fish', 2, '', false, ''),
    ('Tiefkühlerbsen', 'frozen_peas', 'frozen', 1, '', false, ''),
    ('Kaffeebohnen', 'coffee_beans', 'beverages', 1, '', false, ''),
    ('Sprudelwasser', 'sparkling_water', 'beverages', 6, '', false, ''),
    ('Rotwein', 'red_wine', 'beverages', 1, '', false, ''),
    ('Zartbitterschokolade', 'dark_chocolate', 'snacks', 2, '', false, ''),
    ('Klopapier', 'toilet_paper', 'household', 1, '', false, ''),
    ('Spülmittel', 'dish_soap', 'household', 1, '', false, ''),
    ('Zahnbürste', null, '', 2, '', false, ''),
    ('Schwämme', 'sponge', 'household', 1, '', false, ''),
    ('Katzenfutter', 'cat_food', 'pet', 12, '', false, ''),
    ('Fassi', null, '', 1, '', false, ''),
    ('Butter', 'butter', 'dairy', 1, '', true, ''),
    ('Äpfel', 'apple', 'produce', 1, 'kg', true, ''),
    ('Bergkäse', 'cheddar', 'dairy', 1, '', true, ''),
    ('Zitronen', 'lemon', 'produce', 3, '', true, ''),
  ],
};

Future<void> _loadFonts() async {
  for (final (family, path) in const [
    ('Inter', 'assets/fonts/InterVariable.ttf'),
    ('Space Grotesk', 'assets/fonts/SpaceGrotesk.ttf'),
    ('JetBrains Mono', 'assets/fonts/JetBrainsMono.ttf'),
    (ItemIcon.fontFamily, 'assets/fonts/NotoEmoji-ItemIcons.ttf'),
  ]) {
    final loader = FontLoader(family)
      ..addFont(File(path).readAsBytes().then(ByteData.sublistView));
    await loader.load();
  }
  final icons = FontLoader('MaterialIcons')
    ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
  await icons.load();
}

void main() {
  setUpAll(_loadFonts);

  for (final lang in const ['en', 'de']) {
    for (final dark in const [false, true]) {
      for (final scale in const [1.0, 2.0]) {
        if (scale != 1.0 && dark) continue;
        final name = '$lang-${dark ? 'dark' : 'light'}'
            '${scale == 1.0 ? '' : '-x${scale.toStringAsFixed(1)}'}';
        testWidgets('item pictures: $name', skip: _out == null,
            (tester) async {
          const width = 360.0;
          final height = scale == 1.0 ? 1880.0 : 3200.0;
          tester.view.physicalSize = Size(width, height) * 2;
          tester.view.devicePixelRatio = 2;
          addTearDown(tester.view.reset);
          final now = DateTime.utc(2026, 12, 18);
          final lines = _lines[lang]!;
          final key = GlobalKey();
          await tester.pumpWidget(ProviderScope(
            overrides: [failedEntityIdsProvider.overrideWithValue(const {})],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: MitlistTheme.light,
              darkTheme: MitlistTheme.dark,
              themeMode: dark ? ThemeMode.dark : ThemeMode.light,
              locale: Locale(lang),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: RepaintBoundary(
                key: key,
                child: Scaffold(
                  body: ListView(
                    physics: const NeverScrollableScrollPhysics(),
                    children: [
                      for (final (i, l) in lines.indexed)
                        ListItemLine(
                          item: ListItem(
                            id: 'i$i',
                            listId: 'l',
                            name: l.$1,
                            canonicalItemId: l.$2,
                            quantity: l.$4,
                            unit: l.$5,
                            checked: l.$6,
                            note: l.$7,
                            position: i,
                            createdAt: now,
                            updatedAt: now,
                          ),
                          category: l.$3,
                          showPicture: true,
                          currency: 'EUR',
                          onToggle: (_) {},
                          onEdit: () {},
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ));
          for (var i = 0; i < 5; i++) {
            await tester.pump(const Duration(milliseconds: 300));
          }
          await tester.runAsync(() async {
            final boundary =
                key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
            final image = await boundary.toImage(pixelRatio: 2);
            final bytes =
                await image.toByteData(format: ui.ImageByteFormat.png);
            final file = File('$_out/$name.png')
              ..createSync(recursive: true);
            file.writeAsBytesSync(bytes!.buffer.asUint8List());
            image.dispose();
          });
        });
      }
    }
  }
}
