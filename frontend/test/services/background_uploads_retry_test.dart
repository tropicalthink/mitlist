import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/services/background_uploads.dart';

// plans/058: a photo saved in a supermarket with one bar must not need the
// person to come back and tap retry after every dropped request.

DioException _dropped() => DioException.connectionError(
    requestOptions: RequestOptions(path: '/attachments'),
    reason: 'Connection reset by peer');

void main() {
  testWidgets('a photo that meets a dropped connection gets through on its own',
      (tester) async {
    final uploads = BackgroundUploads();
    var tries = 0;
    String? attached;
    uploads.add(
      ownerId: 'note-1',
      bytes: Uint8List.fromList([1, 2, 3]),
      upload: () async {
        if (++tries < 3) throw _dropped();
        return 'att-1';
      },
      attach: (id) async => attached = id,
    );

    await tester.pump(const Duration(seconds: 30));

    expect(attached, 'att-1');
    expect(tries, 3);
    expect(uploads.of('note-1'), isEmpty);
    uploads.dispose();
  });

  testWidgets('a photo the server refuses is marked failed at once',
      (tester) async {
    final uploads = BackgroundUploads();
    var tries = 0;
    uploads.add(
      ownerId: 'note-1',
      bytes: Uint8List.fromList([1]),
      upload: () async {
        tries++;
        throw DioException.badResponse(
          statusCode: 413,
          requestOptions: RequestOptions(path: '/attachments'),
          response: Response(
              requestOptions: RequestOptions(path: '/attachments'),
              statusCode: 413),
        );
      },
      attach: (_) async {},
    );

    await tester.pump(const Duration(seconds: 1));

    expect(tries, 1);
    expect(uploads.of('note-1').single.failed, isTrue);
    uploads.dispose();
  });

  testWidgets('a link that stays down ends failed, with retry left to tap',
      (tester) async {
    final uploads = BackgroundUploads();
    var tries = 0;
    uploads.add(
      ownerId: 'note-1',
      bytes: Uint8List.fromList([1]),
      upload: () async {
        tries++;
        throw _dropped();
      },
      attach: (_) async {},
    );

    await tester.pump(const Duration(minutes: 3));

    expect(tries, BackgroundUploads.retryDelays.length + 1);
    expect(uploads.of('note-1').single.failed, isTrue);
    uploads.dispose();
  });
}
