import '../models/recipe_models.dart';
import 'list_composer_parser.dart';

/// The ingredient a typed recipe line describes: "2 kg flour" is 2 kg of
/// flour, "salt" is salt with no amount.
CreateIngredientRequest ingredientFromLine(String line) {
  final parsed = parseComposerItem(line);
  return CreateIngredientRequest(
    name: parsed.name,
    quantity: parsed.quantity == 1
        ? ''
        : parsed.quantity
            .toStringAsFixed(2)
            .replaceAll(RegExp(r'0+$'), '')
            .replaceAll(RegExp(r'\.$'), ''),
    unit: parsed.unit,
    rawText: line,
  );
}
