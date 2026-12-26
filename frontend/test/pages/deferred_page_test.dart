import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/pages/deferred_page.dart';
import 'package:mitlist/widgets/brand/brand_spinner.dart';

const _noWait = <Duration>[];

Widget _app(AppPart part, {Future<bool> Function()? reload}) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: DeferredPage(
        part: part,
        reloadIfUpdated: reload ?? () async => false,
        builder: () => const Text('the page'),
      ),
    );

void main() {
  testWidgets('a part that is here shows its page on the first frame',
      (tester) async {
    final part = AppPart('a', () async {}, retryAfter: _noWait);
    await part.load();
    await tester.pumpWidget(_app(part));
    expect(find.text('the page'), findsOneWidget);
  });

  testWidgets('a part on its way shows its page when it lands', (tester) async {
    final gate = Completer<void>();
    final part = AppPart('b', () => gate.future, retryAfter: _noWait);
    await tester.pumpWidget(_app(part));
    expect(find.text('the page'), findsNothing);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('the page'), findsOneWidget);
  });

  testWidgets('a part that fails offers a retry, and the retry works',
      (tester) async {
    var online = false;
    final part = AppPart('c', () async {
      if (!online) throw StateError('no network');
    }, retryAfter: _noWait);
    await tester.pumpWidget(_app(part));
    await tester.pumpAndSettle();
    expect(find.text('the page'), findsNothing);
    online = true;
    await tester.tap(find.text('Try again').evaluate().isNotEmpty
        ? find.text('Try again')
        : find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('the page'), findsOneWidget);
  });

  test('a part retries by itself and is fetched once', () async {
    var calls = 0;
    final part = AppPart('d', () async {
      if (++calls < 3) throw StateError('blip');
    }, retryAfter: const [Duration.zero, Duration.zero]);
    await Future.wait([part.load(), part.load()]);
    expect(calls, 3);
    expect(part.loaded, isTrue);
    await part.load();
    expect(calls, 3);
  });

  testWidgets('after a deploy the page is reloaded instead of failing',
      (tester) async {
    final part =
        AppPart('e', () async => throw StateError('404'), retryAfter: _noWait);
    var asked = 0;
    await tester.pumpWidget(_app(part, reload: () async {
      asked++;
      return true;
    }));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(asked, 1);
    expect(find.byType(BrandSpinner).evaluate().length, lessThan(2));
    expect(find.text('Try again'), findsNothing);
  });

  test('preloading goes on past a part that fails', () async {
    final got = <String>[];
    await preloadParts([
      AppPart('x', () async => got.add('x'), retryAfter: _noWait),
      AppPart('y', () async => throw StateError('gone'), retryAfter: _noWait),
      AppPart('z', () async => got.add('z'), retryAfter: _noWait),
    ], idle: () async {});
    expect(got, isNotEmpty);
    expect(got.first, 'x');
  });
}
