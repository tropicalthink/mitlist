import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/animated_check_toggle.dart';
import 'package:mitlist/widgets/app_button.dart';
import 'package:mitlist/widgets/app_tap.dart';
import 'package:mitlist/widgets/focus_ring.dart';
import 'package:mitlist/widgets/menu_arrow_keys.dart';

import '../support/semantics_audit.dart';

Widget _app(Widget child, {TransitionBuilder? wrap}) => MaterialApp(
      theme: MitlistTheme.light,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: wrap,
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  testWidgets('AppTap: one name, one role, every way of pressing it',
      (tester) async {
    final handle = tester.ensureSemantics();
    final done = <String>[];
    await tester.pumpWidget(_app(AppTap(
      label: 'Milk, 2 left',
      tooltip: 'Milk, 2 left',
      selected: true,
      onTap: () => done.add('tap'),
      onLongPress: () => done.add('hold'),
      longPressHint: 'edit',
      onRemove: () => done.add('remove'),
      child: const SizedBox(width: 80, height: 44, child: Text('Milk')),
    )));
    expect(auditSemantics(tester), isEmpty);
    expect(spoken(tester).where((s) => s.contains('Milk')), ['Milk, 2 left']);

    await tester.tap(find.byType(AppTap));
    await tester.longPress(find.byType(AppTap));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    expect(done, ['tap', 'hold', 'tap', 'tap', 'hold', 'remove']);

    done.clear();
    final node = find.semantics.byLabel('Milk, 2 left');
    tester.semantics.tap(node);
    tester.semantics.longPress(node);
    tester.semantics
        .customAction(node, const CustomSemanticsAction(label: 'Delete'));
    expect(done, ['tap', 'hold', 'remove']);
    handle.dispose();
  });

  testWidgets(
      'AppTapAround: the words press the row, the box in it stands beside them',
      (tester) async {
    final handle = tester.ensureSemantics();
    var opened = 0;
    var ticked = 0;
    await tester.pumpWidget(_app(AppTapAround(
      onTap: () => opened++,
      child: Row(children: [
        AnimatedCheckToggle(
          value: false,
          onChanged: (_) => ticked++,
          semanticLabelOff: 'Tick off',
        ),
        const Expanded(child: TapWords(child: Text('Bins'))),
      ]),
    )));
    expect(auditSemantics(tester), isEmpty);
    final words = find.semantics.byLabel('Bins').evaluate().single;
    for (SemanticsNode? up =
            find.semantics.byLabel('Tick off').evaluate().single;
        up != null;
        up = up.parent) {
      expect(up, isNot(words), reason: 'a button hides what is inside it');
    }
    tester.semantics.tap(find.semantics.byLabel('Bins'));
    tester.semantics.tap(find.semantics.byLabel('Tick off'));
    expect((opened, ticked), (1, 1));

    // First stop: the row. Second: the box, whose Enter is its own.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect((opened, ticked), (2, 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect((opened, ticked), (2, 2));
    handle.dispose();
  });

  testWidgets('the focus ring shows for the keyboard only, round the control',
      (tester) async {
    addTearDown(() => FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.automatic);
    final ring = find.byKey(const ValueKey('focus-ring'));
    await tester.pumpWidget(_app(
      Column(mainAxisSize: MainAxisSize.min, children: [
        AppTap(
          onTap: () {},
          child: const SizedBox(width: 120, height: 48, child: Text('One')),
        ),
        AppButton(text: 'Two', onPressed: () {}),
        const TextField(),
      ]),
      wrap: (_, child) => FocusRing(child: child!),
    ));
    expect(ring, findsNothing);

    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.pump();
    expect(ring, findsOneWidget);

    // A button draws its own; a field has its caret.
    for (var i = 0; i < 2; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.pump();
      expect(ring, findsNothing);
    }

    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTouch;
    await tester.tap(find.text('One'));
    await tester.pump();
    await tester.pump();
    expect(ring, findsNothing);
  });

  testWidgets('arrow keys, Home and End walk an open menu', (tester) async {
    String? chosen;
    await tester.pumpWidget(_app(
      PopupMenuButton<String>(
        onSelected: (v) => chosen = v,
        itemBuilder: (_) => [
          for (final v in ['Edit', 'Share', 'Delete'])
            PopupMenuItem(value: v, child: Text(v)),
        ],
      ),
      // As in a browser: no arrow keys of its own.
      wrap: (_, child) => Shortcuts(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.arrowDown):
              DoNothingAndStopPropagationIntent(),
          SingleActivator(LogicalKeyboardKey.arrowUp):
              DoNothingAndStopPropagationIntent(),
        },
        child: MenuArrowKeys(child: child!),
      ),
    ));

    Future<String?> pick(List<LogicalKeyboardKey> keys) async {
      chosen = null;
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      for (final key in keys) {
        await tester.sendKeyEvent(key);
        await tester.pump();
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      return chosen;
    }

    const down = LogicalKeyboardKey.arrowDown;
    expect(await pick([down]), 'Edit');
    expect(await pick([down, down]), 'Share');
    expect(await pick([LogicalKeyboardKey.arrowUp]), 'Delete');
    expect(await pick([LogicalKeyboardKey.end]), 'Delete');
    expect(
        await pick([LogicalKeyboardKey.end, LogicalKeyboardKey.home]), 'Edit');
    expect(await pick([LogicalKeyboardKey.end, down]), 'Edit');
  });
}
