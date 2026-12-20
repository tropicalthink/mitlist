import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/chore_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/list_provider.dart' show appDatabaseProvider;
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/storage/app_database.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/list/list_item_line.dart';

import '../screens/chores/support/chores_harness.dart';

/// Plan 072's data threads at 360 wide, en light, en dark and de light:
/// receipt ink on a list, a turn handed on for time away, and the line on
/// return. Runs only with `DATA_SHOTS=<dir>`.
final _out = Platform.environment['DATA_SHOTS'];

Future<void> _loadFonts() async {
  for (final (family, asset) in [
    ('Space Grotesk', 'assets/fonts/SpaceGrotesk.ttf'),
    ('Inter', 'assets/fonts/InterVariable.ttf'),
    ('JetBrains Mono', 'assets/fonts/JetBrainsMono.ttf'),
    ('Noto Emoji Items', 'assets/fonts/NotoEmoji-ItemIcons.ttf'),
    ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
  ]) {
    try {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    } catch (_) {}
  }
}

ListItem _line(String id, String name,
        {bool checked = false, String? receipt, String note = ''}) =>
    ListItem(
      id: id,
      listId: 'l1',
      name: name,
      quantity: 1,
      unit: '',
      note: note,
      checked: checked,
      position: 0,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      tickedByExpenseId: receipt,
    );

void main() {
  final key = GlobalKey();
  Widget wrap(Widget child) => RepaintBoundary(key: key, child: child);
  final today = DateUtils.dateOnly(DateTime.now());

  // The tab's caches read the device's database; a real one in memory.
  List<Override> memoryDb(WidgetTester tester) {
    FlutterSecureStorage.setMockInitialValues({});
    tester.binding.defaultBinaryMessenger.setMockStreamHandler(
      const EventChannel('dev.fluttercommunity.plus/connectivity_status'),
      MockStreamHandler.inline(onListen: (arguments, events) {}),
    );
    final db = AppDatabase(drift.DatabaseConnection(NativeDatabase.memory(),
        closeStreamsSynchronously: true));
    addTearDown(db.close);
    return [appDatabaseProvider.overrideWithValue(db)];
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory(_out!).createSync(recursive: true);
      File('$_out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  for (final (lang, dark) in const [
    ('en', false),
    ('en', true),
    ('de', false),
  ]) {
    final mode = dark ? ThemeMode.dark : ThemeMode.light;
    final tag = '$lang-${dark ? 'dark' : 'light'}';
    final locale = Locale(lang);

    testWidgets('receipt ink $tag', (tester) async {
      await _loadFonts();
      tester.view.physicalSize = const Size(360 * 2, 420 * 2);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      const receipt = '33333333-3333-4333-8333-333333333333';
      final names = lang == 'de'
          ? ['Hafermilch', 'Brot', 'Äpfel', 'Spülmittel']
          : ['Oat milk', 'Bread', 'Apples', 'Washing-up liquid'];
      await tester.pumpWidget(ProviderScope(
        overrides: [failedEntityIdsProvider.overrideWithValue(const {})],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: MitlistTheme.light,
          darkTheme: MitlistTheme.dark,
          themeMode: mode,
          locale: locale,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: wrap(Scaffold(
            body: SafeArea(
              child: Column(
                children: [
                  for (final item in [
                    _line('a', names[3]),
                    _line('b', names[0], checked: true, receipt: receipt),
                    _line('c', names[1], checked: true, receipt: receipt),
                    _line('d', names[2], checked: true),
                  ])
                    ListItemLine(
                      item: item,
                      currency: 'EUR',
                      onToggle: (_) {},
                      onEdit: () {},
                      onOpenReceipt: (_) {},
                    ),
                ],
              ),
            ),
          )),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 400));
      await shoot(tester, 'receipt-ink-$tag');
    }, skip: _out == null);

    testWidgets('away handoff $tag', (tester) async {
      await _loadFonts();
      final h = ChoresHarness();
      final base = houseChore('c1', lang == 'de' ? 'Müll rausbringen' : 'Bins',
          mine: true);
      final turn = base.pendingAssignment!;
      await h.pump(
        tester,
        chores: [
          CurrentChore(
            chore: base.chore,
            pendingAssignment: ChoreAssignment(
              id: turn.id,
              choreId: turn.choreId,
              userId: turn.userId,
              status: turn.status,
              dueDate: turn.dueDate,
              assignedAt: turn.assignedAt,
              completedAt: null,
              handedFrom: aylinId,
              handedReason: 'away',
              awayEndsOn: today.add(const Duration(days: 3)),
            ),
            dueStatus: base.dueStatus,
            assignedToMe: true,
            nextAssigneeUserId: base.nextAssigneeUserId,
          ),
          houseChore('c2', lang == 'de' ? 'Bad putzen' : 'Clean the bathroom',
              assignee: theoId),
        ],
        load: const [],
        away: [
          MemberAway(
              userId: aylinId,
              startsOn: today,
              endsOn: today.add(const Duration(days: 3))),
        ],
        mode: mode,
        locale: locale,
        size: const Size(360, 720),
        overrides: memoryDb(tester),
        wrap: wrap,
      );
      await shoot(tester, 'away-handoff-$tag');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    }, skip: _out == null);

    testWidgets('away back $tag', (tester) async {
      await _loadFonts();
      final h = ChoresHarness();
      await h.pump(
        tester,
        chores: [
          houseChore('c1', lang == 'de' ? 'Müll rausbringen' : 'Bins',
              mine: true),
        ],
        load: const [],
        userId: 'me',
        away: [
          MemberAway(
            userId: 'me',
            startsOn: today.subtract(const Duration(days: 6)),
            endsOn: today.subtract(const Duration(days: 1)),
            handed: 2,
          ),
        ],
        mode: mode,
        locale: locale,
        size: const Size(360, 720),
        overrides: memoryDb(tester),
        wrap: wrap,
      );
      await shoot(tester, 'away-back-$tag');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    }, skip: _out == null);
  }
}
