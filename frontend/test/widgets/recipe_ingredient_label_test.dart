import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/widgets/recipe_ingredient_rows.dart';

// English pages write ingredient names in lower case, German ones with a
// capital: on the recipe screen every name starts with a capital, so a
// recipe reads the same whatever language its source was in.
void main() {
  testWidgets('every ingredient name starts with a capital', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Column(children: [
          RecipeIngredientLabel('red onions', note: 'finely chopped'),
          RecipeIngredientLabel('Zwiebeln', note: 'fein gewürfelt'),
          RecipeIngredientLabel("huile d'olive"),
          RecipeIngredientLabel('éclairs'),
        ]),
      ),
    ));

    expect(find.text('Red onions, finely chopped', findRichText: true),
        findsOneWidget);
    expect(find.text('Zwiebeln, fein gewürfelt', findRichText: true),
        findsOneWidget);
    expect(find.text("Huile d'olive", findRichText: true), findsOneWidget);
    expect(find.text('Éclairs', findRichText: true), findsOneWidget);
  });
}
