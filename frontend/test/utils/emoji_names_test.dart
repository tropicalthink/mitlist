import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/member_names.dart';

// People put emoji in their names. A badge that takes half of one ("🦊"[0])
// is not text, and Flutter refuses to draw it: the whole row turns grey.
void main() {
  testWidgets('a name that starts with an emoji has a badge', (tester) async {
    final badges = [
      memberInitials('🦊 Fox'),
      memberInitials('🦊'),
      memberInitials('Ana 🐻'),
      memberInitials('🇩🇪 Jonas'),
      shortMemberNames({'a': 'Alex 🐻', 'b': 'Alex K'})['a']!,
    ];
    await tester.pumpWidget(
        MaterialApp(home: Column(children: [for (final b in badges) Text(b)])));
    expect(tester.takeException(), isNull);
    expect(badges, ['🦊F', '🦊', 'A🐻', '🇩🇪J', 'Alex 🐻.']);
  });

  test('a badge for no name, and for letters as before', () {
    expect(memberInitials('   '), '?');
    expect(memberInitials('Émile zola'), 'ÉZ');
    expect(memberInitials('Sam Ortiz'), 'SO');
    expect(memberInitials('alex'), 'A');
    expect(memberInitials('  Émile  Zola '), 'ÉZ');
    expect(memberInitials(null), '?');
  });
}
