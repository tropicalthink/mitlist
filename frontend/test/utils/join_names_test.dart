import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/utils/join_names.dart';

String _join(String lang, List<String> names) =>
    joinNames(names, lookupAppLocalizations(Locale(lang)));

void main() {
  test('names join the way each language says them', () {
    expect(_join('en', ['Anna', 'Ben', 'Chris']), 'Anna, Ben and Chris');
    expect(_join('de', ['Anna', 'Ben', 'Chris']), 'Anna, Ben und Chris');
    expect(_join('fr', ['Anna', 'Ben']), 'Anna et Ben');
    expect(_join('nl', ['Anna', 'Ben']), 'Anna en Ben');
    expect(_join('es', ['Ana', 'Ben']), 'Ana y Ben');
  });

  test('Spanish says "e" before an i sound', () {
    expect(_join('es', ['Ana', 'Inés']), 'Ana e Inés');
    expect(_join('es', ['Ana', 'Hilda']), 'Ana e Hilda');
    expect(_join('es', ['Ana', 'Hierro']), 'Ana y Hierro');
  });

  test('one name stands alone, none is empty', () {
    expect(_join('de', ['Anna']), 'Anna');
    expect(_join('de', const []), '');
  });
}
