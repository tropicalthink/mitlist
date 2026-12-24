import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/theme/colors.dart';
import 'package:mitlist/theme/theme.dart';
import 'package:mitlist/widgets/app_icon.dart';
import 'package:mitlist/widgets/app_tap.dart';
import 'package:mitlist/widgets/app_toast.dart';

/// Pumps a screen with a button that fires [fire], then taps it.
Future<BuildContext> _fire(
  WidgetTester tester,
  void Function(BuildContext) fire, {
  ThemeData? theme,
}) async {
  late BuildContext captured;
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? MitlistTheme.light,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) {
            captured = context;
            return Center(
              child: ElevatedButton(
                onPressed: () => fire(context),
                child: const Text('go'),
              ),
            );
          },
        ),
      ),
    ),
  );
  await tester.tap(find.text('go'));
  await tester.pump();
  return captured;
}

final _tones = <Color>{
  MitlistColors.success700,
  MitlistColors.error600,
  MitlistColors.primary700,
};

/// The tone is carried by the glyph itself: its colour.
Color? _toneIconColor(WidgetTester tester) {
  for (final w in tester.widgetList<AppIcon>(find.byType(AppIcon))) {
    if (_tones.contains(w.color)) return w.color;
  }
  return null;
}

/// A box filled with a tone colour: what made the tick read as a checkbox.
bool _hasFilledToneBox(WidgetTester tester) {
  for (final w in tester.widgetList<Container>(find.byType(Container))) {
    final d = w.decoration;
    if (d is BoxDecoration && _tones.contains(d.color)) return true;
  }
  return false;
}

List<String> _hapticSpy(WidgetTester tester) {
  final calls = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        calls.add(call.arguments as String? ?? 'vibrate');
      }
      return null;
    },
  );
  addTearDown(() => tester.binding.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, null));
  return calls;
}

void main() {
  testWidgets('a success and a failure no longer look identical',
      (tester) async {
    // The whole point of the layer: Material gave both the same grey pill.
    await _fire(tester, (c) => AppToast.success(c, 'Settlement recorded'));
    expect(_toneIconColor(tester), MitlistColors.success700);

    await _fire(tester, (c) => AppToast.error(c, 'Settlement failed'));
    expect(_toneIconColor(tester), MitlistColors.error600);

    await _fire(tester, (c) => AppToast.info(c, 'Timer done'));
    expect(_toneIconColor(tester), MitlistColors.primary700);
  });

  testWidgets('a success reads as done, not as a ticked checkbox',
      (tester) async {
    await _fire(tester, (c) => AppToast.success(c, 'Trip finished'));
    final icons = tester.widgetList<AppIcon>(find.byType(AppIcon));
    expect(icons.map((i) => i.name), contains('checkCircle'));
    expect(_hasFilledToneBox(tester), isFalse);
  });

  testWidgets('errors stay on screen longer than confirmations',
      (tester) async {
    expect(AppToast.errorDuration, greaterThan(AppToast.successDuration));
    expect(AppToast.undoDuration, greaterThan(AppToast.errorDuration));

    await _fire(tester, (c) => AppToast.success(c, 'Saved'));
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);

    await tester.pump(AppToast.successDuration + const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsNothing);
  });

  testWidgets('a success feels different from a failure', (tester) async {
    final calls = _hapticSpy(tester);

    await _fire(tester, (c) => AppToast.success(c, 'Saved'));
    expect(calls, ['HapticFeedbackType.lightImpact']);

    calls.clear();
    await _fire(tester, (c) => AppToast.error(c, 'Nope'));
    expect(calls, ['HapticFeedbackType.heavyImpact']);

    // Info is a state notice, not something the user did. It stays silent.
    calls.clear();
    await _fire(tester, (c) => AppToast.info(c, 'Timer done'));
    expect(calls, isEmpty);
  });

  testWidgets('undo runs the callback and dismisses', (tester) async {
    var undone = false;
    await _fire(
      tester,
      (c) => AppToast.undo(
        c,
        message: 'Milk purchased',
        onUndo: () => undone = true,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Milk purchased'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(undone, isTrue);
    expect(find.text('Milk purchased'), findsNothing);
  });

  testWidgets('a burst of confirmations does not queue up behind itself',
      (tester) async {
    // Material queues SnackBars, so five quick saves used to mean the user
    // watched five toasts drain long after the moment had passed.
    await tester.pumpWidget(
      MaterialApp(
        theme: MitlistTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () {
                  AppToast.success(context, 'first');
                  AppToast.success(context, 'second');
                },
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();

    expect(find.text('second'), findsOneWidget);
    expect(find.text('first'), findsNothing);
  });

  // With a screen reader on, a toast with something to press waits a minute:
  // the next thing that happens is still told at once.
  testWidgets(
      'with a screen reader on, the next toast takes the last one\'s place',
      (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final context = await _fire(
        tester,
        (context) => AppToast.success(context, '7 things went on Groceries',
            actionLabel: 'Open', onAction: () {}));
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('7 things went on Groceries'), findsOneWidget);
    if (!context.mounted) return;
    AppToast.success(context, 'Expense added');
    await tester.pumpAndSettle();
    expect(find.text('7 things went on Groceries'), findsNothing);
    expect(find.text('Expense added'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Expense added'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an action fires and the toast announces itself', (tester) async {
    final handle = tester.ensureSemantics();
    var tapped = false;
    await _fire(
      tester,
      (c) => AppToast.error(
        c,
        'Upload failed',
        actionLabel: 'Retry upload',
        onAction: () => tapped = true,
      ),
    );
    await tester.pumpAndSettle();

    // SnackBar declares its content a live region, so the message is said;
    // its action is a button beside it, with a name of its own.
    final data =
        tester.getSemantics(find.text('Upload failed')).getSemanticsData();
    expect(data.label, 'Upload failed');
    expect(data.flagsCollection.isLiveRegion, isTrue);
    expect(
      tester.getSemantics(find.widgetWithText(AppTap, 'Retry upload')),
      isSemantics(label: 'Retry upload', isButton: true, hasTapAction: true),
    );

    await tester.tap(find.text('Retry upload'));
    await tester.pumpAndSettle();
    expect(tapped, isTrue);
    handle.dispose();
  });

  // "Voilà les courses. 2 choses pri…" beside "Ajouter une dépense".
  testWidgets('on a narrow phone a long action goes under the words',
      (tester) async {
    tester.view
      ..physicalSize = const Size(360, 780)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const long = 'Voilà les courses. 2 choses prises.';
    await _fire(
        tester,
        (context) => AppToast.success(context, long,
            actionLabel: 'Ajouter une dépense', onAction: () {}));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getTopLeft(find.text('Ajouter une dépense')).dy,
        greaterThan(tester.getBottomLeft(find.text(long)).dy));

    await _fire(
        tester,
        (context) => AppToast.success(context, 'Item deleted',
            actionLabel: 'Undo', onAction: () {}));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getCenter(find.text('Undo')).dy,
        closeTo(tester.getCenter(find.text('Item deleted')).dy, 1));
  });

  testWidgets('taking any toast\'s action closes it', (tester) async {
    await _fire(
      tester,
      (c) => AppToast.success(
        c,
        'List created',
        actionLabel: 'Track costs',
        onAction: () {},
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Track costs'));
    await tester.pumpAndSettle();
    expect(find.text('List created'), findsNothing);
  });

  testWidgets('a push with no body does not print its title twice',
      (tester) async {
    late ScaffoldMessengerState messenger;
    await tester.pumpWidget(
      MaterialApp(
        theme: MitlistTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) {
              messenger = ScaffoldMessenger.of(context);
              return const SizedBox();
            },
          ),
        ),
      ),
    );

    AppToast.notification(messenger, title: null, body: 'Chore due today');
    await tester.pumpAndSettle();
    expect(find.text('Chore due today'), findsOneWidget);

    AppToast.notification(messenger, title: 'Rent', body: 'Due tomorrow');
    await tester.pumpAndSettle();
    expect(find.text('Rent'), findsOneWidget);
    expect(find.text('Due tomorrow'), findsOneWidget);
  });
}
