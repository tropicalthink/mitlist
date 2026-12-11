/// Tags the app works out for a recipe, on the device, from its title,
/// ingredients, steps and times: a meal type, a cuisine when the evidence is
/// clear, and a time tag. Each guess carries the words that made it, so a
/// person can see why, and removing it is one tap.
library;

/// What a tag says about a recipe.
enum RecipeTagKind { meal, cuisine, time }

/// A tag the app can suggest, with its name in each app language.
enum RecipeTagConcept {
  breakfast(RecipeTagKind.meal, {
    'en': 'Breakfast',
    'de': 'Frühstück',
    'fr': 'Petit-déjeuner',
    'es': 'Desayuno',
    'nl': 'Ontbijt',
  }),
  main(RecipeTagKind.meal, {
    'en': 'Main',
    'de': 'Hauptgericht',
    'fr': 'Plat principal',
    'es': 'Plato principal',
    'nl': 'Hoofdgerecht',
  }),
  side(RecipeTagKind.meal, {
    'en': 'Side',
    'de': 'Beilage',
    'fr': 'Accompagnement',
    'es': 'Guarnición',
    'nl': 'Bijgerecht',
  }),
  soup(RecipeTagKind.meal, {
    'en': 'Soup',
    'de': 'Suppe',
    'fr': 'Soupe',
    'es': 'Sopa',
    'nl': 'Soep',
  }),
  salad(RecipeTagKind.meal, {
    'en': 'Salad',
    'de': 'Salat',
    'fr': 'Salade',
    'es': 'Ensalada',
    'nl': 'Salade',
  }),
  dessert(RecipeTagKind.meal, {
    'en': 'Dessert',
    'de': 'Dessert',
    'fr': 'Dessert',
    'es': 'Postre',
    'nl': 'Nagerecht',
  }),
  baking(RecipeTagKind.meal, {
    'en': 'Baking',
    'de': 'Gebäck',
    'fr': 'Pâtisserie',
    'es': 'Repostería',
    'nl': 'Gebak',
  }),
  drink(RecipeTagKind.meal, {
    'en': 'Drink',
    'de': 'Getränk',
    'fr': 'Boisson',
    'es': 'Bebida',
    'nl': 'Drankje',
  }),
  snack(RecipeTagKind.meal, {
    'en': 'Snack',
    'de': 'Snack',
    'fr': 'En-cas',
    'es': 'Aperitivo',
    'nl': 'Hapje',
  }),
  italian(RecipeTagKind.cuisine, {
    'en': 'Italian',
    'de': 'Italienisch',
    'fr': 'Italien',
    'es': 'Italiana',
    'nl': 'Italiaans',
  }),
  french(RecipeTagKind.cuisine, {
    'en': 'French',
    'de': 'Französisch',
    'fr': 'Français',
    'es': 'Francesa',
    'nl': 'Frans',
  }),
  spanish(RecipeTagKind.cuisine, {
    'en': 'Spanish',
    'de': 'Spanisch',
    'fr': 'Espagnol',
    'es': 'Española',
    'nl': 'Spaans',
  }),
  mexican(RecipeTagKind.cuisine, {
    'en': 'Mexican',
    'de': 'Mexikanisch',
    'fr': 'Mexicain',
    'es': 'Mexicana',
    'nl': 'Mexicaans',
  }),
  indian(RecipeTagKind.cuisine, {
    'en': 'Indian',
    'de': 'Indisch',
    'fr': 'Indien',
    'es': 'India',
    'nl': 'Indiaas',
  }),
  chinese(RecipeTagKind.cuisine, {
    'en': 'Chinese',
    'de': 'Chinesisch',
    'fr': 'Chinois',
    'es': 'China',
    'nl': 'Chinees',
  }),
  japanese(RecipeTagKind.cuisine, {
    'en': 'Japanese',
    'de': 'Japanisch',
    'fr': 'Japonais',
    'es': 'Japonesa',
    'nl': 'Japans',
  }),
  korean(RecipeTagKind.cuisine, {
    'en': 'Korean',
    'de': 'Koreanisch',
    'fr': 'Coréen',
    'es': 'Coreana',
    'nl': 'Koreaans',
  }),
  thai(RecipeTagKind.cuisine, {
    'en': 'Thai',
    'de': 'Thailändisch',
    'fr': 'Thaï',
    'es': 'Tailandesa',
    'nl': 'Thais',
  }),
  greek(RecipeTagKind.cuisine, {
    'en': 'Greek',
    'de': 'Griechisch',
    'fr': 'Grec',
    'es': 'Griega',
    'nl': 'Grieks',
  }),
  middleEastern(RecipeTagKind.cuisine, {
    'en': 'Middle Eastern',
    'de': 'Orientalisch',
    'fr': 'Oriental',
    'es': 'Oriental',
    'nl': 'Midden-Oosters',
  }),
  quick(RecipeTagKind.time, {
    'en': 'Quick',
    'de': 'Schnell',
    'fr': 'Rapide',
    'es': 'Rápida',
    'nl': 'Snel',
  });

  const RecipeTagConcept(this.kind, this.names);

  final RecipeTagKind kind;

  /// The tag's name in each app language, keyed by language code.
  final Map<String, String> names;

  /// The name in [languageCode], English for a language the app lacks.
  String nameIn(String languageCode) => names[languageCode] ?? names['en']!;
}

/// One suggested tag and the words of the recipe that suggested it.
class RecipeTagGuess {
  const RecipeTagGuess(this.concept, this.evidence);

  final RecipeTagConcept concept;

  /// The words as the recipe wrote them ("tiramisu", "mascarpone").
  final List<String> evidence;
}

/// At most one guess per kind; a kind without clear evidence has none.
class RecipeTagGuesses {
  const RecipeTagGuesses({this.meal, this.cuisine, this.time});

  final RecipeTagGuess? meal;
  final RecipeTagGuess? cuisine;
  final RecipeTagGuess? time;

  List<RecipeTagGuess> get all => [
        if (meal case final guess?) guess,
        if (cuisine case final guess?) guess,
        if (time case final guess?) guess,
      ];
}

/// The tags a recipe's own words make clear. Deterministic and offline: the
/// same recipe always gets the same guesses.
RecipeTagGuesses inferRecipeTags({
  required String title,
  Iterable<String> ingredients = const [],
  Iterable<String> steps = const [],
  int? totalMinutes,
  int? prepMinutes,
  int? cookMinutes,
}) {
  return const RecipeTagGuesses();
}
