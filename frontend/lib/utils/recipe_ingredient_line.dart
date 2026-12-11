import '../models/recipe_models.dart';
import 'list_composer_parser.dart';

/// The ingredient a typed recipe line describes: "2 kg flour" is 2 kg of
/// flour, "salt" is salt with no amount.
CreateIngredientRequest ingredientFromLine(String line) {
  final parsed = parseComposerItem(line);
  // The parser answers 1 both for "1 egg" and for "egg"; only a line it took
  // a number off has an amount.
  final typedAmount = parsed.name != line.trim();
  return CreateIngredientRequest(
    name: parsed.name,
    quantity: !typedAmount
        ? ''
        : parsed.quantity
            .toStringAsFixed(2)
            .replaceAll(RegExp(r'0+$'), '')
            .replaceAll(RegExp(r'\.$'), ''),
    unit: parsed.unit,
    rawText: line,
  );
}
