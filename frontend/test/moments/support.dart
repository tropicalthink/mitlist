import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/theme/theme.dart';

/// The three ways every piece is held to (plan 072): light, dark, and
/// reduced motion.
enum PieceMode { light, dark, reduced }

Future<void> pumpPiece(
  WidgetTester tester,
  Widget piece, {
  PieceMode mode = PieceMode.light,
}) async {
  await tester.pumpWidget(pieceApp(piece, mode: mode));
}

Widget pieceApp(Widget piece, {PieceMode mode = PieceMode.light}) {
  return MaterialApp(
    theme: MitlistTheme.light,
    darkTheme: MitlistTheme.dark,
    themeMode: mode == PieceMode.dark ? ThemeMode.dark : ThemeMode.light,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: mode == PieceMode.reduced,
        ),
        child: Scaffold(body: Center(child: piece)),
      ),
    ),
  );
}
