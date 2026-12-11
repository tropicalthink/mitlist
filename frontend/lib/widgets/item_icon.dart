import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../utils/item_glyph.dart';

/// An item's picture at the start of its line: what it is ("milk" shows a
/// glass of milk) the moment its words or catalog link say so, else its
/// kind, else a quiet dot. Decorative: the item's name is what is read out.
///
/// Phones draw it with their own emoji font. The web build would fetch that
/// font from a third-party server, so there it shows a plain icon of the
/// item's kind instead.
class ItemIcon extends StatelessWidget {
  const ItemIcon({
    super.key,
    this.canonicalItemId,
    this.name = '',
    this.category = '',
    this.size = 20,
    this.dimmed = false,
  });

  final String? canonicalItemId;
  final String name;
  final String category;
  final double size;

  /// A ticked line: the picture steps back with the words.
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final scaled =
        MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4).scale(size);
    final found = itemGlyphFor(
      canonicalItemId: canonicalItemId,
      name: name,
      category: category,
    );
    final Widget picture;
    if (found == null) {
      picture = Icon(Icons.circle, size: 6, color: scheme.outlineVariant);
    } else if (!kIsWeb) {
      picture = Text(
        found.glyph.emoji,
        key: const ValueKey('item-icon-emoji'),
        textScaler: TextScaler.noScaling,
        style: TextStyle(fontSize: scaled, height: 1),
      );
    } else {
      picture = Icon(
        _kindIcons[found.glyph.category] ?? Icons.shopping_basket_outlined,
        size: scaled,
        color: scheme.onSurfaceVariant,
      );
    }
    return ExcludeSemantics(
      child: SizedBox(
        width: scaled * 1.7,
        height: scaled * 1.2,
        child: Center(
          child: Opacity(opacity: dimmed ? 0.45 : 1, child: picture),
        ),
      ),
    );
  }
}

const _kindIcons = <String, IconData>{
  'produce': Icons.eco_outlined,
  'dairy': Icons.local_drink_outlined,
  'meat': Icons.kebab_dining_outlined,
  'fish': Icons.set_meal_outlined,
  'bakery': Icons.bakery_dining_outlined,
  'frozen': Icons.ac_unit,
  'beverages': Icons.local_cafe_outlined,
  'snacks': Icons.cookie_outlined,
  'pantry': Icons.kitchen_outlined,
  'spreads': Icons.breakfast_dining_outlined,
  'international': Icons.ramen_dining_outlined,
  'health': Icons.medication_outlined,
  'personal care': Icons.soap_outlined,
  'household': Icons.cleaning_services_outlined,
  'baby': Icons.child_care_outlined,
  'pet': Icons.pets_outlined,
  'flowers': Icons.local_florist_outlined,
};
