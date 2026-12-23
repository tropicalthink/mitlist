import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../../pages/deferred_page.dart';
import '../../services/scan/scan_models.dart';
import 'scan_review_view.dart' deferred as view;

final _part = AppPart('scan_review', view.loadLibrary);

class ScanReviewScreen extends StatelessWidget {
  const ScanReviewScreen({
    super.key,
    this.photo,
    this.scanResult,
    required this.groupId,
    required this.userId,
    this.targetListId,
    this.targetListName,
  });

  final Uint8List? photo;
  final GroceryScanResult? scanResult;
  final String groupId;
  final String userId;
  final String? targetListId;
  final String? targetListName;

  @override
  Widget build(BuildContext context) => DeferredPage(
        part: _part,
        builder: () => view.ScanReviewScreen(
          photo: photo,
          scanResult: scanResult,
          groupId: groupId,
          userId: userId,
          targetListId: targetListId,
          targetListName: targetListName,
        ),
      );
}
