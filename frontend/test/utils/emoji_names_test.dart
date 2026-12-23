import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/utils/hub_helpers.dart';
import 'package:mitlist/utils/member_names.dart';
import 'package:mitlist/widgets/list/list_household_lines.dart';

// People put emoji in their names. A badge that takes half of one ("🦊"[0])
// is not text, and Flutter refuses to draw it: the whole row turns grey.
void main() {
  testWidgets('a name that starts with an emoji has a badge', (tester) async {
    final badges = [
      avatarInitials('🦊 Fox'),
      avatarInitials('🦊'),
      avatarInitials('Ana 🐻'),
      memberInitial('🇩🇪 Jonas'),
      shortMemberNames({'a': 'Alex 🐻', 'b': 'Alex K'})['a']!,
    ];
    await tester.pumpWidget(MaterialApp(
        home: Column(children: [for (final b in badges) Text(b)])));
    expect(tester.takeException(), isNull);
    expect(badges, ['🦊F', '🦊', 'A🐻', '🇩🇪', 'Alex 🐻.']);
  });

  test('a badge for no name, and for letters as before', () {
    expect(avatarInitials('   '), '?');
    expect(avatarInitials('Émile zola'), 'ÉZ');
    expect(memberInitial('Sam Ortiz'), 'S');
  });
}
