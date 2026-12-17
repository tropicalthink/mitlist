import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../utils/connection_trouble.dart';
import '../widgets/attachment_image.dart';

/// What an attach throws while the photo's owner is still on its way to the
/// server (its create is queued and has not failed for good): the photo
/// waits for it, as the rest of the outbox does, instead of failing.
class OwnerNotSyncedYet implements Exception {
  const OwnerNotSyncedYet();

  @override
  String toString() => 'OwnerNotSyncedYet';
}

/// A photo that already belongs to something on screen (a pinwall note, an
/// expense's receipt) and is still on its way to the server. Its owner shows
/// [bytes] from this device until the photo lands, and a retry when
/// [failed].
class PendingPhoto {
  PendingPhoto._(this.ownerId, this.bytes, this._upload, this._attach,
      this._resolveOwnerId);

  /// The owner's id when the photo was added: a temp id while the owner's
  /// own create is still queued.
  final String ownerId;
  final Uint8List bytes;
  final Future<String> Function() _upload;
  final Future<void> Function(String attachmentId) _attach;
  final String Function(String id) _resolveOwnerId;

  /// Set once the upload finished, so a retry after a failed attach does
  /// not upload the photo again.
  String? attachmentId;
  bool failed = false;

  /// Whether this photo belongs to the owner a screen knows as [id]: under
  /// the temp id it was added with, or the server id that replaced it.
  bool isFor(String id) => id == ownerId || id == _resolveOwnerId(ownerId);
}

/// Photo uploads that carry on after the sheet or composer that started them
/// has closed. Each photo uploads, then attaches to its owner. A bad
/// connection (one bar, a dropped request) is tried again on its own after
/// each of [retryDelays]; only after the last, or a failure that is not the
/// connection's, is the photo marked failed for [retry] to get it through.
class BackgroundUploads extends ChangeNotifier {
  /// The waits before each automatic try of a photo that met a bad
  /// connection. A try again can at worst store the same file twice; the
  /// owner still gets one attachment, as attaching runs once.
  static const retryDelays = [
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(seconds: 30),
    Duration(seconds: 60),
  ];

  final List<PendingPhoto> _photos = [];
  bool _disposed = false;

  /// The photos still on their way to the owner a screen knows as [ownerId].
  List<PendingPhoto> of(String ownerId) => [
        for (final p in _photos)
          if (p.isFor(ownerId)) p
      ];

  /// Starts uploading [bytes] for [ownerId]. [upload] stores the photo and
  /// returns its attachment id; [attach] puts that attachment on the owner
  /// (resolving the owner's server id first) and refreshes what shows it.
  /// [resolveOwnerId] maps a temp owner id to its server id once known.
  void add({
    required String ownerId,
    required Uint8List bytes,
    required Future<String> Function() upload,
    required Future<void> Function(String attachmentId) attach,
    String Function(String id)? resolveOwnerId,
  }) {
    final photo = PendingPhoto._(
        ownerId, bytes, upload, attach, resolveOwnerId ?? (id) => id);
    _photos.add(photo);
    notifyListeners();
    unawaited(_send(photo));
  }

  void retry(PendingPhoto photo) {
    if (!photo.failed || !_photos.contains(photo)) return;
    photo.failed = false;
    notifyListeners();
    unawaited(_send(photo));
  }

  Future<void> _send(PendingPhoto photo) async {
    var attempt = 0;
    var ownerWaits = 0;
    while (true) {
      try {
        var attachmentId = photo.attachmentId;
        if (attachmentId == null) {
          attachmentId = await photo._upload();
          photo.attachmentId = attachmentId;
          // The owner shows the attachment next: paint it from the bytes this
          // device just sent instead of downloading them back.
          unawaited(AttachmentImageCache.instance
              .remember(attachmentId, photo.bytes));
        }
        await photo._attach(attachmentId);
        _photos.remove(photo);
        break;
      } catch (error) {
        if (_disposed) return;
        final Duration wait;
        if (error is OwnerNotSyncedYet) {
          // Not the photo's trouble: it goes on once its owner has gone out,
          // however long that takes, at most a minute apart.
          wait = retryDelays[ownerWaits < retryDelays.length
              ? ownerWaits++
              : retryDelays.length - 1];
        } else if (!isConnectionTrouble(error) ||
            attempt >= retryDelays.length) {
          photo.failed = true;
          break;
        } else {
          wait = retryDelays[attempt++];
        }
        await Future<void>.delayed(wait);
        if (_disposed || !_photos.contains(photo)) return;
      }
    }
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

final backgroundUploadsProvider =
    ChangeNotifierProvider<BackgroundUploads>((ref) => BackgroundUploads());
