import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/utils/notification_copy.dart';

/// The inbox shows what the server writes on a locked phone and in an email:
/// both run contracts/notification-copy/vectors_v1.json (the server's side is
/// backend/internal/notifcopy/contract_test.go).
void main() {
  // The app has the day names from its Material localizations.
  setUpAll(() => initializeDateFormatting());

  final contract = jsonDecode(
    File('../contracts/notification-copy/vectors_v1.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final vectors = (contract['vectors'] as List).cast<Map<String, dynamic>>();

  for (final vector in vectors) {
    final expected = vector['expected'] as Map<String, dynamic>;
    for (final language in expected.keys) {
      test('${vector['name']} in $language', () {
        final text = resolveNotificationText(
          l10n: lookupAppLocalizations(Locale(language)),
          fallbackTitle: 'sent title',
          fallbackBody: 'sent body',
          data: {'copy': vector['copy']},
        );
        final want = expected[language] as Map<String, dynamic>;
        expect(text.title, want['title']);
        expect(text.body, want['body']);
      });
    }
  }
}
