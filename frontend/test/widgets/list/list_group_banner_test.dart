import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/widgets/list/list_group_banner.dart';

void main() {
  final now = DateTime.utc(2026, 1, 1);
  Group group(String id, String name) =>
      Group(id: id, name: name, createdAt: now, updatedAt: now);

  Future<void> pump(WidgetTester tester, List<Group> groups) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cachedGroupsProvider.overrideWith((ref) async => groups),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: ListGroupBanner(groupId: 'g1')),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('says nothing for someone in one household', (tester) async {
    await pump(tester, [group('g1', 'Lindenstrasse 12')]);
    expect(find.textContaining('Lindenstrasse 12'), findsNothing);
  });

  testWidgets('names the household for someone in several', (tester) async {
    await pump(tester, [group('g1', 'Lindenstrasse 12'), group('g2', 'Work')]);
    expect(find.textContaining('Lindenstrasse 12'), findsOneWidget);
  });
}
