import 'package:flutter_test/flutter_test.dart';
import 'package:mitlist/models/list_models.dart';
import 'package:mitlist/services/restock_service.dart';
import 'package:mitlist/services/scan/everyday_groceries.dart';
import 'package:mitlist/services/scan/grocery_suggestion_service.dart';
import 'package:mitlist/services/scan/household_suggestion_engine.dart';

const _milk = GrocerySuggestion(
  canonicalItemId: 'milk',
  name: 'Milk',
  category: 'dairy',
  unit: 'l',
);

void main() {
  test('merges catalog and bundled results by canonical identity', () {
    final engine = HouseholdSuggestionEngine()..beginQuery('mil');

    engine.setGrocerySuggestions(
      HouseholdSuggestionSource.bundled,
      const [_milk],
    );
    engine.setGrocerySuggestions(
      HouseholdSuggestionSource.catalog,
      const [_milk],
    );

    expect(engine.suggestions, hasLength(1));
    expect(engine.suggestions.single.sources, {
      HouseholdSuggestionSource.catalog,
      HouseholdSuggestionSource.bundled,
    });
  });

  test('merges legacy product result into canonical candidate by name', () {
    final engine = HouseholdSuggestionEngine()..beginQuery('mil');
    engine.setGrocerySuggestions(
      HouseholdSuggestionSource.catalog,
      const [_milk],
    );
    engine.setProducts([
      Product(
        id: 'product-1',
        groupId: 'group-1',
        name: 'Milk',
        unit: 'l',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    ]);

    expect(engine.suggestions, hasLength(1));
    expect(engine.suggestions.single.canonicalItemId, 'milk');
    expect(
      engine.suggestions.single.sources,
      contains(HouseholdSuggestionSource.product),
    );
  });

  test('ranks due restock candidates first for an empty composer', () {
    final engine = HouseholdSuggestionEngine()..beginQuery('');
    engine.setGrocerySuggestions(
      HouseholdSuggestionSource.bundled,
      const [_milk],
    );
    engine.setRestockSuggestions(const [
      RestockSuggestion(
        canonicalItemId: 'eggs',
        name: 'Eggs',
        intervalDays: 7,
        daysSince: 9,
      ),
    ]);

    expect(engine.suggestions.first.canonicalItemId, 'eggs');
    expect(engine.suggestions.first.sources,
        contains(HouseholdSuggestionSource.restock));
  });

  test('preserves catalog ranking instead of re-sorting by prefix', () {
    const familiarFuzzy = GrocerySuggestion(
      canonicalItemId: 'familiar',
      name: 'Weekly staple',
      category: 'pantry',
      unit: '',
    );
    const weakPrefix = GrocerySuggestion(
      canonicalItemId: 'prefix',
      name: 'Milk substitute',
      category: 'dairy',
      unit: '',
    );
    final engine = HouseholdSuggestionEngine()..beginQuery('mil');
    engine.setGrocerySuggestions(
      HouseholdSuggestionSource.catalog,
      const [familiarFuzzy, weakPrefix],
    );

    expect(
      engine.suggestions.map((suggestion) => suggestion.canonicalItemId),
      ['familiar', 'prefix'],
    );
  });

  GrocerySuggestion thing(String name, {bool household = false}) =>
      GrocerySuggestion(
        canonicalItemId: name.toLowerCase(),
        name: name,
        category: '',
        unit: '',
        household: household,
      );
  List<String> names(HouseholdSuggestionEngine engine) =>
      [for (final s in engine.suggestions) s.name];

  test('the word in full, then what the household buys, then everyday words',
      () {
    final engine = HouseholdSuggestionEngine()
      ..beginQuery('che')
      ..setEveryday(const [
        EverydayGrocery(canonicalItemId: 'cheese', name: 'Cheese'),
        EverydayGrocery(canonicalItemId: null, name: 'Cherries'),
      ])
      ..setGrocerySuggestions(HouseholdSuggestionSource.catalog, [
        thing('Cheddar Sticks'),
        thing('Chestnuts', household: true),
        thing('Cheese'),
      ]);
    expect(
        names(engine), ['Chestnuts', 'Cheese', 'Cherries', 'Cheddar Sticks']);
    expect(engine.suggestions[2].canonicalItemId, isNull);

    engine
      ..beginQuery('cheese')
      ..setEveryday(const [
        EverydayGrocery(canonicalItemId: 'cheese', name: 'Cheese'),
      ])
      ..setGrocerySuggestions(HouseholdSuggestionSource.catalog, [
        thing('Cheese Crackers', household: true),
        thing('Cheese'),
      ]);
    expect(names(engine).first, 'Cheese');
  });

  test('the next letter narrows what is shown, it does not empty it', () {
    final engine = HouseholdSuggestionEngine()
      ..beginQuery('sa')
      ..setGrocerySuggestions(HouseholdSuggestionSource.catalog,
          [thing('Saffron'), thing('Sage'), thing('Wild Sage')]);
    engine.beginQuery('sag');
    expect(names(engine), ['Sage', 'Wild Sage']);
    engine.beginQuery('');
    expect(names(engine), isEmpty);
  });
}
