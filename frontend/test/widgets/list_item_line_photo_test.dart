import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/l10n/app_localizations.dart';
import 'package:mitlist/models/list_item_photo_models.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/providers/outbox_provider.dart';
import 'package:mitlist/widgets/attachment_image.dart';
import 'package:mitlist/widgets/list/list_item_line.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

class _MemoryDisk implements AttachmentImageDisk {
  final files = <String, Uint8List>{};

  @override
  Future<Uint8List?> read(String key) async => files[key];

  @override
  Future<void> write(String key, Uint8List bytes) async => files[key] = bytes;
}

/// Counts what an [Image.network] would download, and fails it.
class _OfflineHttp implements HttpClient {
  _OfflineHttp(this.urls);
  final List<String> urls;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    urls.add('$url');
    throw const SocketException('offline');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

ListItemPhoto _photo(String signature) => ListItemPhoto(
      attachmentId: 'attachment-1',
      contentType: 'image/png',
      byteSize: _png.length,
      createdAt: DateTime.utc(2026),
      url: 'https://photos.test/attachment-1.png?sig=$signature',
    );

final _item = ListItem(
  id: 'item-1',
  listId: 'list-1',
  name: 'tomatoes',
  quantity: 1,
  unit: '',
  checked: false,
  position: 0,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

Widget _line(
  ListItemPhoto? photo, {
  Uint8List? bytes,
  bool sending = false,
  bool failed = false,
  VoidCallback? onPhotoTap,
}) =>
    ProviderScope(
      overrides: [failedEntityIdsProvider.overrideWithValue(const {})],
      child: MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ListItemLine(
            item: _item,
            onToggle: (_) {},
            onEdit: () {},
            photo: photo,
            photoBytes: bytes,
            photoSending: sending,
            photoFailed: failed,
            onPhotoTap: onPhotoTap,
          ),
        ),
      ),
    );

void main() {
  testWidgets(
      "a line's photo is downloaded once, though every refresh and restart "
      'signs a new URL', (tester) async {
    final downloads = <String>[];
    debugNetworkImageHttpClientProvider = () => _OfflineHttp(downloads);
    final disk = _MemoryDisk();
    AttachmentImageCache cacheOverDisk() => AttachmentImageCache(
          fetch: (url) async {
            downloads.add(url);
            return _png;
          },
          disk: disk,
        );
    final previous = AttachmentImageCache.instance;
    AttachmentImageCache.instance = cacheOverDisk();

    // First open, then a refresh that re-signed the URL.
    await tester.pumpWidget(_line(_photo('1')));
    await tester.pump();
    await tester.pumpWidget(_line(_photo('2')));
    await tester.pump();
    // A cold start: nothing in memory, the same disk, a third signature.
    await tester.pumpWidget(const SizedBox.shrink());
    imageCache.clear();
    imageCache.clearLiveImages();
    AttachmentImageCache.instance = cacheOverDisk();
    await tester.pumpWidget(_line(_photo('3')));
    await tester.pump();

    debugNetworkImageHttpClientProvider = null;
    AttachmentImageCache.instance = previous;
    expect(downloads, ['https://photos.test/attachment-1.png?sig=1']);
  });

  testWidgets(
      'a photo on its way shows with a ring; one that failed says so and '
      'retries on a tap', (tester) async {
    await tester.pumpWidget(_line(null, bytes: _png, sending: true));
    expect(find.byType(Image), findsOneWidget);
    expect(find.bySemanticsLabel('View photo for tomatoes'), findsOneWidget);

    var retries = 0;
    await tester.pumpWidget(
        _line(null, bytes: _png, failed: true, onPhotoTap: () => retries++));
    expect(find.bySemanticsLabel('Photo for tomatoes not sent. Try again'),
        findsOneWidget);
    await tester.tap(find.byType(Image));
    expect(retries, 1);
  });
}
