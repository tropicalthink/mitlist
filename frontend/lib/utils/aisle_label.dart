import '../l10n/app_localizations.dart';
import '../l10n/first/first_words_of_app.dart';
import 'grocery_category_label.dart';

/// The aisle names the shipped store layouts use
/// (`assets/grocery/store_aisles.json`), each with the key of its words.
///
/// A shipped layout names its aisles in the store's own language ("Fresh
/// Produce" at Tesco, "Obst & Gemüse" at REWE) and the rows carry no key of
/// their own, so this closed list is the key: every name in the asset must
/// be here (`test/utils/aisle_label_test.dart` reads the asset). Aisle
/// feedback copies a shipped name into the household's own rows, so a
/// household row with one of these names is still that aisle; any other
/// name is the household's and shows as written.
const kShippedAisleKeys = <String, String>{
  'Fresh Produce': 'produce',
  'Produce': 'produce',
  'Obst & Gemüse': 'produce',
  'Fruits & Légumes': 'produce',
  'Gemüse': 'vegetables',
  'Verdulería': 'vegetables',
  'Frutería': 'fruit',
  'Kräuter': 'herbs',
  'Fleisch & Wurst': 'meat',
  'Carnicería': 'meat',
  'Boucherie & Poissonnerie': 'meat and fish',
  'Pescadería': 'fish',
  'Molkereiprodukte': 'dairy',
  'Produits laitiers': 'dairy',
  'Lácteos': 'dairy',
  'Épicerie': 'pantry',
  'Despensa': 'pantry',
};

/// An aisle's name in the reader's language: a shipped store aisle or a
/// catalog category code (the coarse aisle a scan falls back to without a
/// store, "dairy") by its key; anything else as the household wrote it.
String aisleLabel(AppLocalizations l10n, String aisle) {
  final key = kShippedAisleKeys[aisle] ?? aisle;
  return switch (key) {
    'vegetables' => l10n.aisleVegetables,
    'fruit' => l10n.aisleFruit,
    'herbs' => l10n.aisleHerbs,
    'meat and fish' => l10n.aisleMeatAndFish,
    // Category codes are lower case; "Dairy" typed by a household is theirs.
    _ when key == key.toLowerCase() =>
      groceryCategoryLabel(FirstWordsOfApp(l10n), key) ?? aisle,
    _ => aisle,
  };
}
