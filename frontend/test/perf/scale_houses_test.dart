// Scale harness (plans/064, D-55): the expense sheet in a household of 4, a
// 40-member co-living house and a 120-member student hall. Prints PERF lines:
// time to fill, builds, and what the person is shown (member rows and chips,
// sheet height) folded and unfolded, then with exact amounts.
// Run with `flutter test test/perf/scale_houses_test.dart`.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/auth_models.dart';
import 'package:mitlist/models/group_models.dart';
import 'package:mitlist/providers/auth_provider.dart';
import 'package:mitlist/providers/group_provider.dart';
import 'package:mitlist/services/auth_service.dart';
import 'package:mitlist/services/group_service.dart';
import 'package:mitlist/sheets/expense_creation_sheet.dart';
import 'package:mitlist/widgets/animated_check_toggle.dart';
import 'package:mitlist/widgets/chip.dart';

import 'perf_probe.dart';

const _groupId = '11111111-1111-1111-1111-111111111111';
const _me = '22222222-2222-2222-2222-222222222222';

const _first = [
  'Ada',
  'Ben',
  'Chloe',
  'Dario',
  'Elif',
  'Femi',
  'Greta',
  'Hugo',
  'Ines',
  'Jonas',
  'Kaito',
  'Lea',
  'Mira',
  'Nils',
  'Olu',
  'Pia'
];

List<GroupMemberProfile> _people(int n) => [
      const GroupMemberProfile(
          userId: _me, displayName: 'Test User', role: 'owner'),
      for (var i = 1; i < n; i++)
        GroupMemberProfile(
          userId: '00000000-0000-4000-8000-${i.toString().padLeft(12, '0')}',
          displayName: '${_first[i % _first.length]} ${i ~/ _first.length + 1}',
          role: 'member',
        ),
    ];

class _Groups implements GroupService {
  _Groups(this.group, this.members);
  final Group group;
  final List<GroupMemberProfile> members;
  @override
  Future<List<Group>> listGroups({int limit = 50, int offset = 0}) async =>
      [group];
  @override
  Future<Group> getGroup(String groupId) async => group;
  @override
  Future<List<GroupMemberProfile>> listMembers(String groupId) async => members;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Auth implements AuthService {
  _Auth(this.user);
  final User user;
  @override
  Future<User> getMe() async => user;
  @override
  User? get cachedMe => user;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({'current_group_id': _groupId});
  });

  for (final size in [4, 40, 120]) {
    testWidgets('scale: expense sheet in a household of $size', (tester) async {
      final group = Group(
        id: _groupId,
        name: 'House',
        memberCount: size,
        currency: 'EUR',
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      );
      final user = User(
        id: _me,
        email: 'me@example.com',
        firstName: 'Test',
        lastName: 'User',
        isActive: true,
        isVerified: true,
        isGuest: false,
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      );
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final builds = BuildCounter()..start();
      final watch = Stopwatch()..start();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => true),
          cachedGroupsProvider.overrideWith((ref) async => [group]),
          groupServiceProviderAsync
              .overrideWith((ref) async => _Groups(group, _people(size))),
          authServiceProviderAsync.overrideWith((ref) async => _Auth(user)),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: SingleChildScrollView(
              child: ExpenseCreationSheet(key: ValueKey('sheet')),
            ),
          ),
        ),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final filled = watch.elapsedMilliseconds;
      final filledBuilds = builds.total;

      String shown() {
        final rows = find.byType(AnimatedCheckToggle).evaluate().length;
        final chips = find.byType(AppChip).evaluate().length;
        final height =
            tester.getSize(find.byKey(const ValueKey('sheet'))).height;
        return '$rows member rows, $chips chips, sheet ${height.round()} px '
            '(${(height / 844).toStringAsFixed(1)} screens)';
      }

      final folded = shown();
      final summary = find.textContaining('split equally');
      var unfolded = 'no summary line';
      var unfoldMs = 0;
      var exact = 'not reached';
      var exactMs = 0;
      if (summary.evaluate().isNotEmpty) {
        await tester.ensureVisible(summary.first);
        builds.start();
        watch.reset();
        await tester.tap(summary.first);
        await tester.pump();
        unfoldMs = watch.elapsedMilliseconds;
        await tester.pumpAndSettle();
        unfolded = '${shown()}, builds ${builds.total}';
        final exactChip = find.text('Exact');
        if (exactChip.evaluate().isNotEmpty) {
          await tester.ensureVisible(exactChip.first);
          builds.start();
          watch.reset();
          await tester.tap(exactChip.first);
          await tester.pump();
          exactMs = watch.elapsedMilliseconds;
          await tester.pumpAndSettle();
          exact = '${shown()}, builds ${builds.total}, '
              '${find.byType(TextField).evaluate().length} text fields';
        }
      }
      builds.stop();
      // ignore: avoid_print
      print('PERF houses expense sheet, $size members: filled in $filled ms, '
          'builds $filledBuilds; folded: $folded\n'
          '  unfold: first frame $unfoldMs ms, $unfolded\n'
          '  exact amounts: first frame $exactMs ms, $exact');
    });
  }
}
