/// A canonical grocery item surfaced as a typed-entry autocomplete suggestion.
class GrocerySuggestion {
  final String canonicalItemId;
  final String name;
  final String category;
  final String unit;

  const GrocerySuggestion({
    required this.canonicalItemId,
    required this.name,
    required this.category,
    required this.unit,
    this.household = false,
    this.matched = '',
    this.taught = false,
  });

  /// Its name in another language, when that is what the words begin: "milch"
  /// finds Milk in an English app.
  final String matched;

  /// The name that was begun, in whatever language that is.
  String get inTheirWords =>
      matched.isEmpty ? name : matched[0].toUpperCase() + matched.substring(1);

  /// The household has bought it.
  final bool household;

  /// The household said the typed words mean this.
  final bool taught;
}
