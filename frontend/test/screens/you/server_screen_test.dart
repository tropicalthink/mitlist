import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/screens/you/server_screen.dart';
import 'package:mitlist/services/server_status_service.dart';
import 'package:mitlist/theme/theme.dart';

class _Service implements ServerStatusService {
  _Service(this.answers);

  final List<List<ServerCheck>?> answers;
  var backups = 0;

  @override
  Future<List<ServerCheck>?> status({bool fresh = false}) async =>
      answers.length > 1 ? answers.removeAt(0) : answers.first;

  @override
  Future<void> backUp() async => backups++;
}

ServerCheck _c(String id, String state, String code,
        [Map<String, dynamic> data = const {}]) =>
    ServerCheck(id: id, state: state, code: code, data: data);

/// Every (id, state, code) the server can send, read from its source.
List<ServerCheck> _all() {
  final src = File('../backend/internal/selfhost/checks.go').readAsStringSync();
  const states = {
    'OK': 'ok',
    'Off': 'off',
    'Unknown': 'unknown',
    'Warn': 'warn',
    'Fail': 'fail',
  };
  final found = RegExp(r'\{"(\w+)", (OK|Off|Unknown|Warn|Fail), "(\w+)"')
      .allMatches(src)
      .map((m) => _c(m[1]!, states[m[2]]!, m[3]!, {
            'url': 'https://lists.example.org',
            'days': 3,
            'bytes': 13466647,
            'free_bytes': 67542298624,
            'at': '2026-12-22T03:30:00Z',
            'version': '1.2.0',
            'latest': '1.3.0',
            'minutes': 12,
            'why': 'credentials',
            'job': 'chore-reminder',
          }))
      .toList();
  for (final mode in ['open', 'invite', 'closed']) {
    found.add(_c('signup', 'ok', mode));
  }
  return found;
}

void main() {
  Future<void> show(
    WidgetTester tester,
    _Service service, {
    Locale locale = const Locale('en'),
    double textScale = 1,
    ThemeMode mode = ThemeMode.light,
  }) async {
    await tester.binding.setSurfaceSize(const Size(360, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(
      overrides: [serverStatusServiceProvider.overrideWithValue(service)],
      child: MaterialApp(
        locale: locale,
        theme: MitlistTheme.light,
        darkTheme: MitlistTheme.dark,
        themeMode: mode,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: const ServerScreen(),
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('what needs the owner comes first, with what to do',
      (tester) async {
    await show(
        tester,
        _Service([
          [
            _c('database', 'ok', 'ok', {'bytes': 13466647}),
            _c('version', 'warn', 'newer', {
              'version': '1.2.0',
              'latest': '1.3.0',
            }),
          ]
        ]));
    expect(find.text('One thing needs you.'), findsOneWidget);
    expect(find.textContaining('./mitlist update'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Version')).dy,
        lessThan(tester.getTopLeft(find.text('Database')).dy));
  });

  testWidgets('a backup from the app is followed until it is done',
      (tester) async {
    final service = _Service([
      [_c('backup', 'unknown', 'none')],
      [_c('backup', 'ok', 'running')],
      [
        _c('backup', 'ok', 'ok',
            {'at': '2026-12-23T09:54:48Z', 'bytes': 337408, 'count': 1})
      ],
    ]);
    await show(tester, service);
    expect(find.text('All is well.'), findsOneWidget);
    await tester.tap(find.text('Back up now'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(service.backups, 1);
    expect(find.text('Being made now.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.textContaining('Last one'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
  });

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('has words for all the server can say: $locale',
        (tester) async {
      final all = _all();
      expect(all.length, greaterThan(50));
      await show(tester, _Service([all]),
          locale: locale, textScale: 1.6, mode: ThemeMode.dark);
      expect(tester.takeException(), isNull);
      final context = tester.element(find.byType(ServerScreen));
      final l10n = AppLocalizations.of(context)!;
      for (final c in all) {
        expect(serverCheckTitle(l10n, c.id), isNot(c.id), reason: c.id);
        final line = serverCheckLine(context, l10n, c);
        expect(line, isNotEmpty, reason: '${c.id} ${c.code}');
        // Nothing that needs the owner may read as a bare "could not check".
        if (c.needsYou) {
          expect(line, isNot(l10n.serverCheckUnknown),
              reason: '${c.id} ${c.code}');
        }
      }
    });
  }
}
