import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/moments/pieces/rolling_figure.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/animated_check_toggle.dart';
import 'package:mitlist/widgets/app_bottom_sheet.dart';
import 'package:mitlist/widgets/app_button.dart';
import 'package:mitlist/widgets/app_card.dart';
import 'package:mitlist/widgets/app_input.dart';
import 'package:mitlist/widgets/app_switch.dart';
import 'package:mitlist/widgets/app_toast.dart';
import 'package:mitlist/widgets/chip.dart';
import 'package:mitlist/widgets/list/list_done_section_header.dart';
import 'package:mitlist/widgets/list/list_suggestion_line.dart';
import 'package:mitlist/widgets/odometer.dart';
import 'package:mitlist/widgets/settings_list.dart';

import '../support/semantics_audit.dart';

// The shared pieces every screen is built from, worked with keys and heard
// through a screen reader.

Widget _app(Widget child, {double text = 1}) => MaterialApp(
      theme: MitlistTheme.light,
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(text)),
        child: child!,
      ),
      home: Scaffold(body: Center(child: child)),
    );

/// Enter as a browser sends it.
Future<void> _webEnter(WidgetTester tester) async {
  Actions.maybeInvoke(FocusManager.instance.primaryFocus!.context!,
      const ButtonActivateIntent());
  await tester.pump();
}

void main() {
  testWidgets('Enter presses a button in a browser too', (tester) async {
    var pressed = 0;
    await tester
        .pumpWidget(_app(AppButton(text: 'Save', onPressed: () => pressed++)));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await _webEnter(tester);
    expect(pressed, 1);
  });

  testWidgets('a chip takes the keyboard and says whether it is picked',
      (tester) async {
    final handle = tester.ensureSemantics();
    bool? picked;
    await tester.pumpWidget(_app(AppChip(
      label: 'Weekly',
      selected: true,
      onSelected: (v) => picked = v,
    )));
    expect(auditSemantics(tester), isEmpty);
    expect(
      tester.getSemantics(find.text('Weekly')),
      isSemantics(
          label: 'Weekly',
          isButton: true,
          isSelected: true,
          hasTapAction: true),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(picked, isFalse);
    handle.dispose();
  });

  testWidgets('a chip that does nothing is words, not a button',
      (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(const AppChip(label: 'Vegan')));
    expect(tester.getSemantics(find.text('Vegan')),
        isSemantics(label: 'Vegan', isButton: false, hasEnabledState: false));
    handle.dispose();
  });

  testWidgets('a tick box says its name once', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(AnimatedCheckToggle(
      value: false,
      onChanged: (_) {},
      semanticLabelOn: 'Mark milk not done',
      semanticLabelOff: 'Mark milk done',
    )));
    expect(spoken(tester).where((s) => s.contains('Mark milk')), hasLength(1));
    expect(auditSemantics(tester), isEmpty);
    handle.dispose();
  });

  testWidgets('a rolling number is said as one number', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(Column(children: [
      const MitlistOdometer(value: 12, textStyle: TextStyle()),
      const RollingFigure(text: '€30.00', style: TextStyle()),
      ListDoneSectionHeader(doneCount: 3, expanded: true, onToggle: () {}),
    ])));
    await tester.pumpAndSettle();
    final said = spoken(tester);
    expect(said, contains('12'));
    expect(said, contains('€30.00'));
    expect(said.where((s) => RegExp(r'0\s*\|?\s*1\s*\|?\s*2').hasMatch(s)),
        isEmpty);
    expect(auditSemantics(tester), isEmpty);
    handle.dispose();
  });

  testWidgets('a suggestion under the list can be added by a screen reader',
      (tester) async {
    final handle = tester.ensureSemantics();
    var added = 0;
    await tester.pumpWidget(_app(ListSuggestionLine(
      name: 'Coffee',
      semanticLabel: 'Add coffee',
      onTap: () => added++,
    )));
    expect(auditSemantics(tester), isEmpty);
    tester.semantics.tap(find.semantics.byLabel('Add coffee'));
    expect(added, 1);
    handle.dispose();
  });

  testWidgets('a settings row can be opened by a screen reader',
      (tester) async {
    final handle = tester.ensureSemantics();
    var opened = 0;
    var on = false;
    await tester.pumpWidget(_app(StatefulBuilder(
      builder: (context, setState) => Column(children: [
        SettingsRow(label: 'Language', value: 'English', onTap: () => opened++),
        SettingsRow(
          label: 'Share how you use mitlist',
          trailing: Switch(value: on, onChanged: (v) => setState(() => on = v)),
          onTap: () => setState(() => on = !on),
        ),
        const SettingsRow(label: 'Version', value: '1.1.2'),
      ]),
    )));
    expect(auditSemantics(tester), isEmpty);
    tester.semantics.tap(find.semantics.byLabel('Language, English'));
    expect(opened, 1);
    // The switch row is one switch, one stop with Tab.
    final row = find.semantics.byLabel('Share how you use mitlist');
    expect(row, findsOne);
    expect(row.evaluate().single,
        isSemantics(hasToggledState: true, isToggled: false));
    tester.semantics.tap(row);
    expect(on, isTrue);
    handle.dispose();
  });

  testWidgets('a pressable card answers the keyboard', (tester) async {
    var opened = 0;
    await tester.pumpWidget(_app(AppCard(
      interactive: true,
      onTap: () => opened++,
      child: const Text('Groceries'),
    )));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened, 1);
  });

  testWidgets('a field keeps its name once something is typed in it',
      (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(const AppInput(hint: 'Search recipes')));
    final field = find.byType(EditableText);
    expect(tester.getSemantics(field).label, 'Search recipes');
    await tester.enterText(field, 'Soup');
    await tester.pumpAndSettle();
    expect(tester.getSemantics(field).label, 'Search recipes');
    expect(tester.getSemantics(field).value, 'Soup');
    handle.dispose();
  });

  // A browser makes its text field from the field's node: a new node on the
  // first letter is a new, empty field, and what was typed is lost.
  for (final (name, field)
      in <(String, Widget Function(TextEditingController))>[
    (
      'a bare field with a hint',
      (c) => FieldName(
            hint: 'Item name',
            controller: c,
            child: TextField(
              controller: c,
              decoration: const InputDecoration(hintText: 'Item name'),
            ),
          ),
    ),
    (
      'a named bare field',
      (c) => FieldName(
            name: 'Name',
            controller: c,
            child: TextField(controller: c),
          ),
    ),
    ('a labelled input', (c) => AppInput(label: 'Name', controller: c)),
    (
      'an input with a placeholder',
      (c) => AppInput(hint: 'Search', controller: c),
    ),
  ]) {
    testWidgets('$name stays the same field while typed in', (tester) async {
      final handle = tester.ensureSemantics();
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_app(field(controller)));
      final before = tester.getSemantics(find.byType(EditableText)).id;
      await tester.enterText(find.byType(EditableText), 'M');
      await tester.pumpAndSettle();
      expect(tester.getSemantics(find.byType(EditableText)).id, before);
      await tester.enterText(find.byType(EditableText), '');
      await tester.pumpAndSettle();
      expect(tester.getSemantics(find.byType(EditableText)).id, before);
      handle.dispose();
    });
  }

  testWidgets('a switch with a title is one switch, pressed anywhere',
      (tester) async {
    final handle = tester.ensureSemantics();
    bool? now;
    await tester.pumpWidget(_app(Material(
      child: AppSwitchListTile(
          title: 'Make public', value: false, onChanged: (v) => now = v),
    )));
    expect(auditSemantics(tester), isEmpty);
    await tester.tap(find.text('Make public'));
    expect(now, isTrue);
    handle.dispose();
  });

  testWidgets('a field grows with the text', (tester) async {
    await tester.pumpWidget(_app(
      const AppInput(label: 'Name', hint: 'Milk'),
      text: 2,
    ));
    expect(cutTexts(tester), isEmpty);
    final hint = tester.getRect(find.text('Milk'));
    final field = tester.getRect(find.byType(TextField));
    expect(field.contains(hint.topLeft), isTrue);
    expect(field.contains(hint.bottomRight - const Offset(1, 1)), isTrue);
  });

  testWidgets('what is wrong with a field is said when it appears',
      (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
        _app(const AppInput(label: 'Code', errorText: 'No such code')));
    await tester.pumpAndSettle();
    expect(tester.getSemantics(find.text('No such code')),
        isSemantics(isLiveRegion: true));
    handle.dispose();
  });

  group('a sheet', () {
    Future<void> open(WidgetTester tester, {bool dirty = false}) async {
      await tester.pumpWidget(_app(Builder(
        builder: (context) => AppButton(
          text: 'Open',
          onPressed: () => showAppBottomSheet<void>(
            context: context,
            title: 'New list',
            isDirty: dirty,
            body: const AppInput(label: 'Name'),
          ),
        ),
      )));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('New list'), findsOneWidget);
    }

    testWidgets('names itself, closes on Escape and gives the focus back',
        (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester);
      expect(tester.getSemantics(find.text('New list')),
          isSemantics(label: 'New list', isHeader: true));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('New list'), findsNothing);
      // Enter opens it again: the button still has the focus.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('New list'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('with something typed asks before Escape throws it away',
        (tester) async {
      await open(tester, dirty: true);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('New list'), findsOneWidget);
      expect(find.text('Keep editing'), findsOneWidget);
    });

    testWidgets('Tab stays inside it', (tester) async {
      await open(tester);
      for (var i = 0; i < 8; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final focused = FocusManager.instance.primaryFocus!.context!;
        expect(
          focused.findAncestorWidgetOfExactType<AppButton>()?.text,
          isNot('Open'),
        );
      }
    });

    testWidgets('has a way out for who cannot drag it down', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester);
      tester.semantics.tap(find.semantics.byLabel('Close').first);
      await tester.pumpAndSettle();
      expect(find.text('New list'), findsNothing);
      handle.dispose();
    });
  });

  testWidgets('a toast is announced, and its action is a button of its own',
      (tester) async {
    final handle = tester.ensureSemantics();
    var undone = 0;
    await tester.pumpWidget(_app(Builder(
      builder: (context) => AppButton(
        text: 'Delete',
        onPressed: () => AppToast.undo(context,
            message: 'Milk deleted', onUndo: () => undone++),
      ),
    )));
    await tester.tap(find.text('Delete'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final live = find.semantics.byPredicate(
        (n) =>
            n.getSemanticsData().flagsCollection.isLiveRegion &&
            n.getSemanticsData().label.contains('Milk deleted'),
        describeMatch: (_) => 'live toast');
    expect(live, findsOne);
    final undo = find.semantics.byPredicate(
        (n) =>
            !n.isMergedIntoParent &&
            n.getSemanticsData().flagsCollection.isButton &&
            n.getSemanticsData().label == 'Undo' &&
            n.getSemanticsData().hasAction(SemanticsAction.tap),
        describeMatch: (_) => 'Undo button');
    expect(undo, findsOne);
    tester.semantics.tap(undo);
    expect(undone, 1);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    handle.dispose();
  });
}
