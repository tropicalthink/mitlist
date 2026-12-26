import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A browser has no home screen widgets to offer, so the offer and its
/// pictures (widget_promo_sheet.dart) stay out of what it downloads.
Future<bool> noteListVisitAndMaybeOfferWidgets(
  BuildContext context,
  WidgetRef ref,
) async =>
    false;
