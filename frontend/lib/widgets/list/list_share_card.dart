import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_language.dart';
import '../../l10n/app_localizations.dart';
import '../../models/list_models.dart';
import '../../theme/spacing.dart';
import '../brand/brand_mark.dart';
import 'list_item_line.dart';

/// How many lines the shared picture draws before "…and N more".
const kListShareCardLines = 8;

/// The picture that travels with a shared list (D-79): the household's name,
/// the list's name and its open lines, drawn by the list's own
/// [ListItemLine], so it looks like what the recipient will open.
class ListShareCard extends StatelessWidget {
  const ListShareCard({
    super.key,
    required this.householdName,
    required this.listName,
    required this.items,
    this.currency = 'USD',
  });

  final String householdName;
  final String listName;
  final List<ListItem> items;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final shown = items.take(kListShareCardLines).toList();
    final more = items.length - shown.length;
    // No tooltips in a picture: one in a line would ask for an overlay,
    // which a tree drawn off screen does not have.
    return TooltipVisibility(
      visible: false,
      child: Material(
        color: scheme.surface,
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: scheme.outlineVariant),
          ),
          padding: const EdgeInsets.symmetric(vertical: MitlistSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: MitlistSpacing.md),
                child: Text(
                  householdName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  MitlistSpacing.md,
                  MitlistSpacing.xs,
                  MitlistSpacing.md,
                  MitlistSpacing.sm,
                ),
                child: Text(
                  listName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge
                      ?.copyWith(color: scheme.onSurface),
                ),
              ),
              Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
              for (final item in shown)
                ListItemLine(
                  item: item,
                  showPicture: true,
                  currency: currency,
                  onToggle: (_) {},
                  onEdit: () {},
                ),
              if (more > 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    MitlistSpacing.md,
                    MitlistSpacing.sm,
                    MitlistSpacing.md,
                    0,
                  ),
                  child: Text(
                    l10n.listShareMore(more),
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  MitlistSpacing.md,
                  MitlistSpacing.md,
                  MitlistSpacing.md,
                  0,
                ),
                // The name alone, small and in the quiet ink: this is the
                // household's list, not an advertisement. Painted, not loaded,
                // so it is on the one frame the picture is taken of.
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: BrandName(height: 13, ink: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Draws a [ListShareCard] off screen, in the app's theme, language and
/// fonts, and answers it as a PNG; null when it cannot be drawn (the message
/// then goes alone).
Future<Uint8List?> renderListShareCard(
  BuildContext context, {
  required String householdName,
  required String listName,
  required List<ListItem> items,
  String currency = 'USD',
  double width = 360,
  double pixelRatio = 3,
}) async {
  try {
    final container = ProviderScope.containerOf(context);
    final locale = Localizations.localeOf(context);
    final card = ListShareCard(
      householdName: householdName,
      listName: listName,
      items: items,
      currency: currency,
    );
    return await renderWidgetToPng(
      context,
      UncontrolledProviderScope(
        container: container,
        child: Localizations(
          locale: locale,
          delegates: appLocalizationsDelegates,
          child: card,
        ),
      ),
      width: width,
      pixelRatio: pixelRatio,
    );
  } catch (_) {
    return null;
  }
}

/// Lays [child] out [width] wide in a tree of its own, never on screen, with
/// [context]'s theme and media around it, and answers its pixels as a PNG.
Future<Uint8List?> renderWidgetToPng(
  BuildContext context,
  Widget child, {
  double width = 360,
  double maxHeight = 2400,
  double pixelRatio = 3,
}) async {
  final view = View.of(context);
  final media = MediaQuery.of(context).copyWith(
    size: Size(width, maxHeight),
    padding: EdgeInsets.zero,
    viewInsets: EdgeInsets.zero,
    viewPadding: EdgeInsets.zero,
  );
  final wrapped = InheritedTheme.captureAll(
    context,
    MediaQuery(
      data: media,
      child: Directionality(
        textDirection: Directionality.of(context),
        child: child,
      ),
    ),
  );

  final boundary = RenderRepaintBoundary();
  final renderView = RenderView(
    view: view,
    child: RenderPositionedBox(
      alignment: Alignment.topCenter,
      child: RenderConstrainedBox(
        additionalConstraints: BoxConstraints.tightFor(width: width),
        child: boundary,
      ),
    ),
    configuration: ViewConfiguration(
      logicalConstraints: BoxConstraints.tight(Size(width, maxHeight)),
      physicalConstraints: BoxConstraints.tight(Size(width, maxHeight)),
      devicePixelRatio: 1,
    ),
  );
  final pipeline = PipelineOwner()..rootNode = renderView;
  renderView.prepareInitialFrame();
  final buildOwner = BuildOwner(focusManager: FocusManager());
  final root = RenderObjectToWidgetAdapter<RenderBox>(
    container: boundary,
    child: wrapped,
  ).attachToRenderTree(buildOwner);
  try {
    buildOwner
      ..buildScope(root)
      ..finalizeTree();
    pipeline
      ..flushLayout()
      ..flushCompositingBits()
      ..flushPaint();
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data?.buffer.asUint8List();
  } finally {
    // Unmounts the tree so nothing it holds (listeners, tickers) outlives it.
    RenderObjectToWidgetAdapter<RenderBox>(container: boundary)
        .attachToRenderTree(buildOwner, root);
    buildOwner.finalizeTree();
  }
}
