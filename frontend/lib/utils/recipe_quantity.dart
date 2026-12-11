import 'cook_mode.dart';

/// [quantity] of [unit], scaled by [scale], as the recipe screens show it.
String formatAmount(
  double quantity,
  String unit, {
  double scale = 1,
  required String locale,
}) {
  if (quantity <= 0)
    return scale == 1.0 || unit.isEmpty ? unit : '$unit (unscaled)';
  final qty = formatScaledQuantity(quantity, scale);
  return unit.isEmpty ? qty : '$qty $unit';
}
