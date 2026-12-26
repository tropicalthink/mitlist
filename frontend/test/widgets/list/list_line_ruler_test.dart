import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/list_item_photo_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/list/list_item_line.dart';

import '../../support/a11y.dart';

/// A jump over lines that were never built lands by what [ListLineRuler] says
/// they are high. Every kind of line, in the widths, languages and text sizes
/// it has to be right in, is laid out here and measured.
void main() {
  setUpAll(loadAppFonts);

  final at = DateTime.utc(2026);
  ListItem item(String name,
          {double quantity = 1,
          String unit = '',
          int? priceCents,
          String note = '',
          String? claimedBy}) =>
      ListItem(
        id: name,
        listId: 'l',
        name: name,
        quantity: quantity,
        unit: unit,
        checked: false,
        position: 0,
        createdAt: at,
        updatedAt: at,
        priceCents: priceCents,
        note: note,
        claimedBy: claimedBy,
      );

  const long = 'Tiefgekühlte Himbeeren aus der Region ohne Zucker';
  final lines = [
    item('Milk'),
    item('Milk', quantity: 2, unit: 'l'),
    item('WWWWWWWWWWWWWWWWWW'),
    item('Wholemeal bread rolls'),
    item('Extra virgin olive oil, the good one'),
    item(long),
    item(long, quantity: 1.5, unit: 'kg', priceCents: 1299),
    item('Donaudampfschifffahrtsgesellschaft Kekse', quantity: 12),
    item('牛乳と卵とパンとチーズと牛乳と卵とパン'),
    item('Eggs 🥚🥚🥚🥚🥚🥚🥚🥚🥚🥚🥚🥚'),
    item('two\nlines'),
    item('Butter', note: 'ripe ones'),
    item('Butter', note: '$long, and $long, and one more of the same kind'),
    item(long, note: long, priceCents: 5, claimedBy: 'sam'),
    item('Tea', claimedBy: 'sam', quantity: 3),
  ];

  for (final (width, locale, scale) in [
    (390.0, const Locale('en'), 1.0),
    (360.0, const Locale('de'), 1.0),
    (412.0, const Locale('fr'), 1.15),
    (360.0, const Locale('de'), 2.0),
    (840.0, const Locale('en'), 1.0),
  ]) {
    testWidgets('as high as it is, $width wide, $locale, $scale',
        (tester) async {
      tester.view.physicalSize = Size(width, 900) * 3;
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final photo = ListItemPhoto(
          attachmentId: 'a',
          contentType: 'image/jpeg',
          byteSize: 1,
          createdAt: at,
          url: 'https://x.test/a');
      late BuildContext within;
      final wrong = <String>[];
      for (final (withPhoto, failed, pictures) in [
        (false, false, true),
        (true, false, true),
        (false, true, true),
        (false, false, false),
      ]) {
        for (final line in lines) {
          final key = GlobalKey();
          await tester.pumpWidget(ProviderScope(
            key: UniqueKey(),
            overrides: [
              failedEntityIdsProvider
                  .overrideWithValue(failed ? {line.id} : const {}),
            ],
            child: MaterialApp(
              locale: locale,
              theme: MitlistTheme.light,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Material(
                child: Builder(builder: (context) {
                  within = context;
                  return Align(
                    alignment: Alignment.topLeft,
                    child: ListItemLine(
                      key: key,
                      item: line,
                      onToggle: (_) {},
                      onEdit: () {},
                      onEditAt: (_) {},
                      onMove: (_) {},
                      currency: 'EUR',
                      claimed: line.claimedBy != null,
                      showPicture: pictures,
                      photo: withPhoto ? photo : null,
                    ),
                  );
                }),
              ),
            ),
          ));
          final box = key.currentContext!.findRenderObject()! as RenderBox;
          final ruler = ListLineRuler(within,
              width: box.size.width, showPicture: pictures, currency: 'EUR');
          final said = ruler.heightOf(line, photo: withPhoto, failed: failed);
          if ((said - box.size.height).abs() > 0.01) {
            wrong.add('${line.name} (photo $withPhoto, failed $failed, '
                'pictures $pictures): $said, is ${box.size.height}');
          }
          tester.takeException();
        }
      }
      expect(wrong, isEmpty);
    });
  }
}
