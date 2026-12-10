import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/pinwall_media_models.dart';
import 'package:mitlist/models/pinwall_models.dart';
import 'package:mitlist/providers/pinwall_provider.dart';
import 'package:mitlist/services/pinwall_service.dart';
import 'package:mitlist/widgets/pinwall/pinwall_note_card.dart';

const _groupId = '11111111-1111-1111-1111-111111111111';

/// Counts the per-note photo requests the cards make.
class _CountingPinwallService implements PinwallService {
  int photoRequests = 0;

  @override
  Future<List<PinwallMediaItem>> listPostAttachments({
    required String groupId,
    required String postId,
  }) async {
    photoRequests++;
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  testWidgets('five notes from the post list show with no request per note',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final service = _CountingPinwallService();
    // The list as the server sends it, each note's photos included.
    final posts = [
      for (var i = 0; i < 5; i++)
        PinwallPost.fromJson({
          'id': '33333333-3333-3333-3333-33333333333$i',
          'group_id': _groupId,
          'user_id': '22222222-2222-2222-2222-222222222222',
          'content': 'Note $i',
          'created_at': '2026-01-02T12:00:00Z',
          'media': <Map<String, dynamic>>[],
        }),
    ];

    await tester.pumpWidget(ProviderScope(
      overrides: [
        pinwallServiceProviderAsync.overrideWith((ref) async => service),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ListView(children: [
            for (var i = 0; i < posts.length; i++)
              PinwallNoteCard(
                variant: PinwallNoteCardVariant.hub,
                index: i,
                groupId: _groupId,
                me: null,
                post: posts[i],
                onOpenLinkedEntity: (_) {},
              ),
          ]),
        ),
      ),
    ));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // ignore: avoid_print
    print('F1 five notes: ${service.photoRequests} photo requests');
    expect(find.text('Note 4'), findsOneWidget);
    expect(service.photoRequests, 0);
  });
}
