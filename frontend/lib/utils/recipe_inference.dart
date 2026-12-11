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
///
/// The meal type comes from the dish the title names ("Easy chicken curry",
/// "Soupe à l'oignon"): the head of the name, before "with", "mit", "de" and
/// the like, read from the end in English, German and Dutch and from the
/// start in French and Spanish. A title naming no dish falls back on the
/// ingredients: a meat or fish makes a main, flour with sugar or a raising
/// agent baked in the oven makes baking. A sauce, glaze or marinade gets no
/// meal type. The cuisine comes from a dish that belongs to one ("tiramisu",
/// "enchiladas"), a named country ("Thai", "italienisch"), or two signature
/// ingredients of one cuisine. Quick means 30 minutes or less in all.
RecipeTagGuesses inferRecipeTags({
  required String title,
  Iterable<String> ingredients = const [],
  Iterable<String> steps = const [],
  int? totalMinutes,
  int? prepMinutes,
  int? cookMinutes,
}) {
  final stepList = steps.toList();
  final ingredientList = ingredients.toList();
  final headFirst = _readsHeadFirst([title, ...ingredientList, ...stepList]);

  final titleTokens = _tokens(_beforeAside(title));
  final dropped = _leadingFiller(titleTokens);
  final named = titleTokens.sublist(dropped);
  final fullTokens = _tokens(title);
  final matches = _matchDishes(named);
  final headEnd = _headEnd(named);

  final inHead = [
    for (final m in matches)
      if (m.start < headEnd) m
  ];
  _DishMatch? head;
  if (inHead.isNotEmpty) {
    head = headFirst ? inHead.first : inHead.last;
  } else {
    // Nothing in the head ("Filet de porc", "Pavé de saumon"): a meat or
    // fish later in the name still says main.
    for (final m in matches) {
      if (m.dish.protein) head = m;
      if (head != null && headFirst) break;
    }
  }
  if (head == null) {
    // A dish the title names anywhere else, in a remark in brackets or a
    // subtitle, still outweighs the ingredients: "Borscht (beet soup)" is
    // a soup whatever meat its stock has.
    final elsewhere = [
      for (final m
          in _matchDishes(fullTokens.sublist(_leadingFiller(fullTokens))))
        if (m.dish.meal != null) m,
    ];
    if (elsewhere.isNotEmpty) {
      head = headFirst ? elsewhere.first : elsewhere.last;
    }
  }

  RecipeTagGuess? meal;
  RecipeTagConcept? dishCuisine;
  List<String> dishWords = const [];
  final notADish = head != null && head.dish.meal == null;
  if (head != null && !notADish) {
    meal = RecipeTagGuess(head.dish.meal!, [head.words]);
    dishCuisine = head.dish.cuisine;
    dishWords = [head.words];
  } else if (head == null) {
    meal = _mealFromIngredients(ingredientList, stepList);
  }

  // The cuisine: from the dish, a country named anywhere in the title (not
  // inside "French toast"), or the ingredients. Two that disagree make none.
  final covered = <int>{
    for (final m in _matchDishes(fullTokens))
      if (m.length > 1)
        for (var i = m.start; i < m.start + m.length; i++) i,
  };
  final byCuisine = <RecipeTagConcept, List<String>>{};
  if (dishCuisine != null && !notADish) {
    byCuisine.putIfAbsent(dishCuisine, () => []).addAll(dishWords);
  }
  for (var i = 0; i < fullTokens.length; i++) {
    if (covered.contains(i)) continue;
    final cuisine = _cuisineOfWord(fullTokens[i].folded);
    if (cuisine != null) {
      byCuisine.putIfAbsent(cuisine, () => []).add(fullTokens[i].text);
    }
  }
  RecipeTagGuess? cuisine;
  if (byCuisine.length == 1) {
    final entry = byCuisine.entries.single;
    cuisine = RecipeTagGuess(entry.key, entry.value);
  } else if (byCuisine.isEmpty && !notADish) {
    final savoury = meal == null ||
        const {
          RecipeTagConcept.main,
          RecipeTagConcept.side,
          RecipeTagConcept.soup,
          RecipeTagConcept.salad,
          RecipeTagConcept.snack,
        }.contains(meal.concept);
    if (savoury) cuisine = _cuisineFromIngredients(ingredientList);
  }

  RecipeTagGuess? time;
  final minutes = _minutes(totalMinutes, prepMinutes, cookMinutes, stepList);
  if (minutes != null &&
      minutes <= 30 &&
      !notADish &&
      meal?.concept != RecipeTagConcept.drink) {
    time = RecipeTagGuess(RecipeTagConcept.quick, ['$minutes min']);
  }

  return RecipeTagGuesses(meal: meal, cuisine: cuisine, time: time);
}

/// The tag to save for [concept]: the household's own spelling when one of
/// its tags already names it ("Desserts", "Nachtisch"), else its name in
/// [languageCode].
String recipeTagText(
  RecipeTagConcept concept, {
  required String languageCode,
  Iterable<String> householdTags = const [],
}) {
  final spellings = {
    for (final name in [
      ...concept.names.values,
      concept.name,
      ...?_synonyms[concept],
    ])
      _singular(foldRecipeText(name)),
  };
  for (final tag in householdTags) {
    if (spellings.contains(_singular(foldRecipeText(tag)))) return tag.trim();
  }
  return concept.nameIn(languageCode);
}

/// Whether two links open the same recipe page, whatever their scheme,
/// "www.", trailing slash, fragment or tracking parameters.
bool sameRecipeLink(String a, String b) {
  final key = _linkKey(a);
  return key.isNotEmpty && key == _linkKey(b);
}

/// What to search a library for to find [link] however a saved copy wrote
/// it: its host and path, without scheme, "www." or parameters. Empty for
/// something that is not a link.
String recipeLinkSearch(String link) {
  final uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return '';
  return _hostAndPath(uri);
}

String _hostAndPath(Uri uri) =>
    uri.host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '') +
    uri.path.replaceFirst(RegExp(r'/+$'), '');

String _linkKey(String link) {
  final uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return '';
  final query = [
    for (final MapEntry(:key, :value) in uri.queryParameters.entries)
      if (!key.startsWith('utm_') && key != 'fbclid' && key != 'gclid')
        '$key=$value',
  ]..sort();
  final page = _hostAndPath(uri);
  return query.isEmpty ? page : '$page?${query.join('&')}';
}

/// Whether two ingredient lists are mostly the same: at least three in five
/// lines of the shorter one share a word with a line of the other. An empty
/// list cannot tell two recipes apart, so it counts as the same.
bool mostlySameIngredients(Iterable<String> a, Iterable<String> b) {
  List<Set<String>> words(Iterable<String> lines) => [
        for (final line in lines)
          {
            for (final word in foldRecipeText(line).split(' '))
              if (word.length >= 3 && !RegExp(r'^\d').hasMatch(word)) word,
          },
      ]..removeWhere((line) => line.isEmpty);
  final left = words(a);
  final right = words(b);
  if (left.isEmpty || right.isEmpty) return true;
  final (shorter, longer) =
      left.length <= right.length ? (left, right) : (right, left);
  final shared = shorter
      .where((line) => longer.any((other) => other.any(line.contains)))
      .length;
  return shared * 5 >= shorter.length * 3;
}

/// Lowercase with accents folded ("Crème brûlée" is "creme brulee"), every
/// run of anything but letters and digits one space.
String foldRecipeText(String text) =>
    _tokens(text).map((token) => token.folded).join(' ');

String _singular(String folded) => folded.length > 3 && folded.endsWith('s')
    ? folded.substring(0, folded.length - 1)
    : folded;

/// Other words households tag with for the same thing.
const _synonyms = <RecipeTagConcept, List<String>>{
  RecipeTagConcept.main: [
    'dinner',
    'mains',
    'main course',
    'main dish',
    'hauptspeise',
    'abendessen',
    'diner',
    'plat',
    'cena',
    'segundo',
    'avondeten',
    'hoofdgerechten',
  ],
  RecipeTagConcept.dessert: ['nachtisch', 'nachspeise', 'toetje', 'postres'],
  RecipeTagConcept.baking: [
    'backen',
    'bakery',
    'bakken',
    'reposteria',
    'boulangerie',
    'baked',
  ],
  RecipeTagConcept.snack: [
    'appetizer',
    'starter',
    'vorspeise',
    'apero',
    'aperitif',
    'tapas',
    'borrelhapje',
    'entrante',
    'entree',
  ],
  RecipeTagConcept.drink: ['drinks', 'getranke', 'bebidas', 'cocktails'],
  RecipeTagConcept.side: ['side dish', 'beilagen', 'acompanamiento'],
  RecipeTagConcept.quick: [
    'fast',
    'quick and easy',
    'under 30 minutes',
    '30 minutes',
    'rapido',
  ],
  RecipeTagConcept.middleEastern: ['middle east', 'levantine', 'arabic'],
};

// ---------------------------------------------------------------------------
// Words
// ---------------------------------------------------------------------------

class _Token {
  const _Token(this.text, this.folded);
  final String text;
  final String folded;
}

final _word = RegExp(r'[\p{L}\p{N}]+', unicode: true);

const _accents = {
  'à': 'a',
  'á': 'a',
  'â': 'a',
  'ã': 'a',
  'ä': 'a',
  'å': 'a',
  'ç': 'c',
  'è': 'e',
  'é': 'e',
  'ê': 'e',
  'ë': 'e',
  'ì': 'i',
  'í': 'i',
  'î': 'i',
  'ï': 'i',
  'ñ': 'n',
  'ò': 'o',
  'ó': 'o',
  'ô': 'o',
  'õ': 'o',
  'ö': 'o',
  'ù': 'u',
  'ú': 'u',
  'û': 'u',
  'ü': 'u',
  'ý': 'y',
  'ÿ': 'y',
  'ß': 'ss',
  'œ': 'oe',
  'æ': 'ae',
  'ø': 'o',
};

List<_Token> _tokens(String text) => [
      for (final match in _word.allMatches(text))
        _Token(
          match[0]!,
          match[0]!
              .toLowerCase()
              .split('')
              .map((char) => _accents[char] ?? char)
              .join(),
        ),
    ];

/// The title without what follows its name: a subtitle after a colon or
/// dash, a list after a comma; and without a remark in brackets, wherever it
/// sits ("La (vraie) salade niçoise").
String _beforeAside(String title) {
  title = title.replaceAll(RegExp(r'\([^()]*\)'), ' ');
  var end = title.length;
  for (final mark in [':', '|', '(', ',', '!', '?', ' – ', ' — ', ' - ']) {
    final at = title.indexOf(mark);
    if (at > 0 && at < end) end = at;
  }
  return title.substring(0, end);
}

/// How many leading words only say "recipe" ("Receta de", "Recette").
int _leadingFiller(List<_Token> tokens) {
  const filler = {'receta', 'recette', 'recipe', 'rezept', 'recept', 'recetas'};
  if (tokens.isEmpty || !filler.contains(tokens.first.folded)) return 0;
  return tokens.length > 1 &&
          const {'de', 'del', 'du'}.contains(tokens[1].folded)
      ? 2
      : 1;
}

/// Where the dish's own name ends: at the first word joining on what it is
/// made with or served with.
int _headEnd(List<_Token> tokens) {
  const joins = {
    'with',
    'mit',
    'met',
    'avec',
    'aux',
    'au',
    'a',
    'de',
    'd',
    'del',
    'con',
    'en',
    'van',
    'uit',
    'in',
    'im',
    'auf',
    'sur',
    'al',
    'for',
    'fur',
    'voor',
    'para',
    'pour',
    'sans',
    'sin',
    'zonder',
    'ohne',
    'without',
    'facon',
  };
  for (var i = 1; i < tokens.length; i++) {
    if (joins.contains(tokens[i].folded)) return i;
  }
  return tokens.length;
}

/// Whether the recipe is written in French or Spanish, where a dish's name
/// comes first ("Tiramisu spéculoos"); English, German and Dutch put it last
/// ("Speculoos tiramisu").
bool _readsHeadFirst(Iterable<String> texts) {
  const words = {
    'fr': {
      'et',
      'le',
      'les',
      'des',
      'du',
      'avec',
      'dans',
      'pendant',
      'puis',
      'ajouter',
      'ajoutez',
      'faire',
      'une'
    },
    'es': {
      'y',
      'el',
      'los',
      'las',
      'con',
      'hasta',
      'para',
      'minutos',
      'anadir',
      'anadimos',
      'durante',
      'una'
    },
    'en': {'the', 'and', 'with', 'until', 'into', 'add', 'stir', 'heat', 'of'},
    'de': {
      'und',
      'die',
      'der',
      'das',
      'den',
      'mit',
      'bis',
      'auf',
      'minuten',
      'geben',
      'eine'
    },
    'nl': {
      'en',
      'het',
      'met',
      'een',
      'tot',
      'voor',
      'minuten',
      'toe',
      'voeg',
      'ongeveer'
    },
  };
  final counts = {for (final lang in words.keys) lang: 0};
  final number = RegExp(r'^\p{N}+$', unicode: true);
  for (final text in texts) {
    var afterNumber = false;
    for (final token in _tokens(text)) {
      // The word after an amount is its unit: Dutch "2 el" is an eetlepel,
      // not the Spanish article.
      if (!afterNumber) {
        for (final MapEntry(key: lang, value: set) in words.entries) {
          if (set.contains(token.folded)) counts[lang] = counts[lang]! + 1;
        }
      }
      afterNumber = number.hasMatch(token.text);
    }
  }
  final best = counts.entries.reduce((a, b) => b.value > a.value ? b : a);
  return best.value > 0 && (best.key == 'fr' || best.key == 'es');
}

int? _minutes(int? total, int? prep, int? cook, List<String> steps) {
  if (total != null && total > 0) return total;
  if (prep == null || cook == null || prep <= 0 || cook <= 0) return null;
  // Prep and cook leave out rising, chilling and marinating: a step that
  // waits hours or overnight is not quick whatever they add up to.
  const waits = {
    'overnight',
    'hours',
    'hour',
    'nacht',
    'stunden',
    'stunde',
    'nuit',
    'heures',
    'heure',
    'noche',
    'horas',
    'hora',
    'uur',
    'uren',
    'nachts',
  };
  for (final step in steps) {
    if (_tokens(step).any((token) => waits.contains(token.folded))) {
      return null;
    }
  }
  return prep + cook;
}

// ---------------------------------------------------------------------------
// Dishes
// ---------------------------------------------------------------------------

class _Dish {
  const _Dish(this.meal, {this.cuisine, this.protein = false});

  /// Null for things that are not a dish to tag: a sauce, a glaze.
  final RecipeTagConcept? meal;
  final RecipeTagConcept? cuisine;

  /// A meat or fish: a main when the title names nothing else.
  final bool protein;
}

/// A word pattern: words to match in order; one word may start or end with
/// "*" to match the end of a compound ("*suppe" in "Grießsuppe") or the
/// start of a word ("pancake*").
class _Pattern {
  _Pattern(String key) : words = key.split(' ');
  final List<String> words;

  bool get exact => !words.any((word) => word.contains('*'));

  /// Matches a compound by its end ("*soep").
  bool get end => words.any((word) => word.startsWith('*'));
  int get letters => words.fold(0, (sum, word) => sum + word.length);

  int matchAt(List<_Token> tokens, int start) {
    if (start + words.length > tokens.length) return 0;
    for (var i = 0; i < words.length; i++) {
      final word = words[i];
      final token = tokens[start + i].folded;
      final ok = word.startsWith('*')
          ? token.endsWith(word.substring(1))
          : word.endsWith('*')
              ? token.startsWith(word.substring(0, word.length - 1))
              : token == word;
      if (!ok) return 0;
    }
    return words.length;
  }
}

class _DishMatch {
  const _DishMatch(this.dish, this.start, this.length, this.words);
  final _Dish dish;
  final int start;
  final int length;
  final String words;
}

final List<(_Pattern, _Dish)> _dishPatterns = () {
  final byKey = <String, _Dish>{};
  for (final MapEntry(key: meal, value: words) in _mealWords.entries) {
    for (final word in words) {
      byKey[word] = _Dish(meal);
    }
  }
  for (final word in _proteins) {
    byKey[word] = const _Dish(RecipeTagConcept.main, protein: true);
  }
  for (final word in _notDishes) {
    byKey[word] = const _Dish(null);
  }
  for (final MapEntry(key: word, value: (meal, cuisine))
      in _cuisineDishes.entries) {
    byKey[word] = _Dish(meal, cuisine: cuisine);
  }
  return [
    for (final MapEntry(:key, :value) in byKey.entries) (_Pattern(key), value),
  ];
}();

/// Whether [a] matches a compound by its end ("*soep") and names a dish,
/// where [b] matches it by its start: a German or Dutch compound is the dish
/// its end names, so "Kippensoep" is a soup, not chicken ("kippen*"). A
/// dough or a sauce at the end does not win: "Waffelteig" is for waffles.
bool _endWins((_Pattern, _Dish) a, (_Pattern, _Dish) b) =>
    a.$1.end && !b.$1.end && a.$2.meal != null;

/// Every dish word in [tokens], left to right, the longest match first.
List<_DishMatch> _matchDishes(List<_Token> tokens) {
  final out = <_DishMatch>[];
  var i = 0;
  while (i < tokens.length) {
    (_Pattern, _Dish)? best;
    var bestLength = 0;
    for (final entry in _dishPatterns) {
      final length = entry.$1.matchAt(tokens, i);
      if (length == 0) continue;
      final better = best == null ||
          length > bestLength ||
          (length == bestLength &&
              (entry.$1.exact && !best.$1.exact ||
                  entry.$1.exact == best.$1.exact &&
                      (_endWins(entry, best) ||
                          !_endWins(best, entry) &&
                              entry.$1.letters > best.$1.letters)));
      if (better) {
        best = entry;
        bestLength = length;
      }
    }
    if (best == null) {
      i++;
      continue;
    }
    out.add(_DishMatch(
      best.$2,
      i,
      bestLength,
      tokens.sublist(i, i + bestLength).map((token) => token.text).join(' '),
    ));
    i += bestLength;
  }
  return out;
}

RecipeTagConcept? _cuisineOfWord(String folded) {
  for (final MapEntry(key: cuisine, value: words) in _cuisineWords.entries) {
    for (final word in words) {
      if (_Pattern(word).matchAt([_Token(folded, folded)], 0) == 1) {
        return cuisine;
      }
    }
  }
  return null;
}

// ---------------------------------------------------------------------------
// Ingredients
// ---------------------------------------------------------------------------

/// Whether [patterns] name something in [text].
bool _mentions(String text, List<String> patterns) {
  final tokens = _tokens(text);
  for (final pattern in patterns) {
    final words = _Pattern(pattern);
    for (var i = 0; i < tokens.length; i++) {
      if (words.matchAt(tokens, i) > 0) return true;
    }
  }
  return false;
}

String? _firstWith(List<String> ingredients, List<String> phrases,
    {List<String> unless = const []}) {
  for (final ingredient in ingredients) {
    if (_mentions(ingredient, unless)) continue;
    if (_mentions(ingredient, phrases)) return ingredient;
  }
  return null;
}

RecipeTagGuess? _mealFromIngredients(
  List<String> ingredients,
  List<String> steps,
) {
  final protein = _firstWith(ingredients, _proteins, unless: _notTheMeat);
  final flour = _firstWith(ingredients, _flours);
  final sweetOrRisen = _firstWith(ingredients, _sweetOrRisen);
  if (protein == null && flour != null && sweetOrRisen != null) {
    for (final step in steps) {
      for (final token in _tokens(step)) {
        if (_ovenWords.contains(token.folded)) {
          return RecipeTagGuess(
            RecipeTagConcept.baking,
            [flour, sweetOrRisen, token.text],
          );
        }
      }
    }
  }
  if (protein != null && (flour == null || sweetOrRisen == null)) {
    return RecipeTagGuess(RecipeTagConcept.main, [protein]);
  }
  return null;
}

RecipeTagGuess? _cuisineFromIngredients(List<String> ingredients) {
  final found = <RecipeTagConcept, List<String>>{};
  for (final ingredient in ingredients) {
    for (final MapEntry(key: cuisine, value: phrases)
        in _signatureIngredients.entries) {
      if (_mentions(ingredient, phrases)) {
        found.putIfAbsent(cuisine, () => []).add(ingredient);
      }
    }
  }
  final clear = [
    for (final MapEntry(:key, :value) in found.entries)
      if (value.length >= 2) (key, value),
  ];
  if (clear.length != 1 || found.length > 1) return null;
  return RecipeTagGuess(clear.single.$1, clear.single.$2);
}

// ---------------------------------------------------------------------------
// Evidence tables, folded (lowercase, no accents), in English, German,
// French, Spanish and Dutch. "*" marks a compound's end or a word's start.
// ---------------------------------------------------------------------------

/// Dish words naming a meal type and no cuisine.
const _mealWords = <RecipeTagConcept, List<String>>{
  RecipeTagConcept.breakfast: [
    'breakfast',
    'brunch',
    'fruhstuck*',
    'ontbijt',
    'desayuno*',
    'petit dejeuner',
    'pancake*',
    'pannenkoek*',
    'pannekoek*',
    'pfannkuchen',
    'tortitas',
    'hotcakes',
    'porridge',
    'oatmeal',
    'oats',
    'overnight oats',
    'havermout*',
    'haferbrei',
    'granola',
    'muesli',
    'musli',
    'french toast',
    'pain perdu',
    'pain dore',
    'brioche perdue',
    'arme ritter',
    'wentelteef*',
    'torrijas',
    'tostadas francesas',
    'tostada francesa',
    'waffle*',
    'waffel*',
    'wafel*',
    'gaufre*',
    'gofre*',
    'scrambled eggs',
    'ruhrei',
    'roerei',
    'smoothie bowl',
    'bagel*',
  ],
  RecipeTagConcept.main: [
    'curry',
    'stew',
    'casserole',
    'pasta',
    'spaghetti',
    'tagliatelle',
    'penne',
    'fusilli',
    'linguine',
    'macaroni',
    'mac and cheese',
    'noodles',
    'nudeln',
    'noedels',
    'fideos',
    'stir fry',
    'stirfry',
    'roerbak*',
    'wok',
    'burger*',
    'hamburger*',
    'chili',
    'chilli',
    'chili con carne',
    'quiche',
    'couscous',
    'sandwich*',
    'broodje*',
    'wrap',
    'wraps',
    '*bowl',
    'bowl',
    'ragout',
    'goulash',
    'gulasch',
    'goulasch',
    'eintopf',
    '*eintopf',
    'auflauf',
    '*auflauf',
    '*braten',
    'braten',
    'schnitzel',
    'roulade*',
    'stamppot',
    '*stamppot',
    'stoofpot',
    '*stoofpot',
    'stoofvlees',
    '*stoofvlees',
    '*stoof',
    'stoverij',
    'hutspot',
    'ovenschotel',
    '*ovenschotel',
    'guiso',
    'estofado',
    'potaje',
    'cocido',
    'roast',
    'meatloaf',
    'hackbraten',
    'gehaktbrood',
    'pastel de carne',
    'shepherd s pie',
    'shepherds pie',
    'cottage pie',
    'wellington',
    'gratin',
    'hachis parmentier',
    'tajine',
    'tagine',
    'pot pie',
    'fajita*',
    'stroganoff',
    'risotto',
    'pilau',
    'plat',
    'traybake',
    'sheet pan',
    'one pot',
    'eenpansgerecht',
    'pfanne',
    '*pfanne',
    'poelee',
    'mijote',
    'cazuela',
  ],
  RecipeTagConcept.side: [
    'side',
    'side dish',
    'beilage',
    'bijgerecht',
    'accompagnement',
    'guarnicion',
    'fries',
    'frites',
    'pommes frites',
    'patat',
    'chips',
    'mashed potatoes',
    'mash',
    'kartoffelpuree',
    'kartoffelbrei',
    'aardappelpuree',
    'puree de pommes de terre',
    'pure de patatas',
    'pellkartoffeln',
    'salzkartoffeln',
    'bratkartoffeln',
    'roast potatoes',
    'rosti',
    'kartoffelpuffer',
    'reibekuchen',
    'reiberdatschi',
    'gratin dauphinois',
    'pilaf',
    'latkes',
    'garlic bread',
    'knoblauchbrot',
    'knoflookbrood',
    'polenta',
    'coleslaw',
    'stuffing',
    'krieltjes',
    'patatas bravas',
  ],
  RecipeTagConcept.soup: [
    'soup',
    'soups',
    'soupe',
    'soupes',
    'sopa',
    'sopas',
    'soep',
    '*soep',
    'suppe',
    '*suppe',
    'velouté',
    'veloute',
    'potage',
    'bisque',
    'chowder',
    'crema de',
    'creme de legumes',
    'consomme',
    'bouillabaisse',
    'borscht',
    'borsch',
    'bortsch',
    'borsjt',
    'barszcz',
    'pho',
    'ramen soup',
    'broth bowl',
  ],
  RecipeTagConcept.salad: [
    'salad',
    'salads',
    'salat',
    '*salat',
    'salade',
    'salades',
    '*salade',
    'ensalada*',
    'sla',
    'slaatje',
    'insalata',
    'slaw',
  ],
  RecipeTagConcept.dessert: [
    'dessert',
    'desserts',
    'nachtisch',
    'nachspeise',
    'nagerecht',
    'toetje',
    'postre',
    'mousse',
    'pudding',
    '*pudding',
    'budino',
    'flan',
    'natillas',
    'ice cream',
    'eis',
    'ijs',
    'helado',
    'sorbet',
    'parfait',
    'trifle',
    'crumble',
    'compote',
    'kompott',
    'fruit salad',
    'obstsalat',
    'fruitsalade',
    'pavlova',
    'creme caramel',
    'profiteroles',
    'buche',
    'kaiserschmarrn',
    'rote grutze',
    'vla',
    'griesbrei',
    'milchreis',
    'rijstpap',
    'riz au lait',
    'bavarois',
    'eton mess',
    'quarkspeise',
    'vlaflip',
    'ijstaart',
    'sorbete',
    'bunuelos',
    'cheesecake',
    'kasekuchen',
    'fondue au chocolat',
  ],
  RecipeTagConcept.baking: [
    'cake',
    'cakes',
    'kuchen',
    '*kuchen',
    'torte',
    '*torte',
    'taart',
    '*taart',
    'gateau*',
    'tarta',
    'pastel',
    'bizcocho',
    'cookie*',
    '*cookies',
    'koekje*',
    '*koekjes',
    'keks',
    'kekse',
    '*kekse',
    'platzchen',
    '*platzchen',
    'biscuit*',
    'galleta*',
    'sable',
    'sables',
    'brownie*',
    'blondie*',
    'muffin*',
    'cupcake*',
    'scone*',
    'bread',
    'loaf',
    'brood',
    '*brood',
    'brot',
    '*brot',
    'brotchen',
    '*brotchen',
    'pain',
    'pan',
    'stollen',
    'lebkuchen',
    'spekulatius',
    'speculoos',
    'speculaas',
    'gingerbread',
    'kipferl',
    '*kipferl',
    'hornchen',
    '*hornchen',
    'croissant*',
    'brioche*',
    'strudel',
    '*strudel',
    'cinnamon roll*',
    'zimtschnecke*',
    'kanelbullar',
    'babka',
    'bundt',
    'shortbread',
    'macaron*',
    'madeleine*',
    'financier*',
    'moelleux',
    'fondant',
    'cannele*',
    'mantecado*',
    'polvoron*',
    'magdalena*',
    'roscon',
    'ensaimada*',
    'pretzel*',
    'brezel*',
    '*brezel',
    'bun',
    'buns',
    'rolls',
    'bagels',
    'focaccia',
    'ciabatta',
    'flatbread',
    'naan',
    'challah',
    'banana bread',
    'bananenbrot',
    'bananenbrood',
    'plaatcake',
    'bolo',
    'krapfen',
    'donut*',
    'doughnut*',
    'beignet*',
    'oliebol*',
    'churros',
    'tartelette*',
    'baklava',
    'galette des rois',
    'kringle',
    'rugelach',
    'hamantaschen',
    'zopf',
    'hefezopf',
    'bars',
  ],
  RecipeTagConcept.drink: [
    'drink',
    'drinks',
    'getrank*',
    'boisson*',
    'bebida*',
    'drankje*',
    'smoothie*',
    'cocktail*',
    'mocktail*',
    'punch',
    'punsch',
    '*punsch',
    'ponche',
    'granizado',
    'lemonade',
    'limonade',
    'limonada',
    'margarita*',
    'mojito*',
    'spritz',
    'mule',
    'martini',
    'negroni',
    'gluhwein',
    'vin chaud',
    'gluhwein',
    'chocolat chaud',
    'hot chocolate',
    'heisse schokolade',
    'chocolademelk',
    'warme chocolademelk',
    'latte',
    'chai',
    'eggnog',
    'eierpunsch',
    'eierlikor',
    'milkshake*',
    'shake',
    'juice',
    'saft',
    '*saft',
    'zumo',
    'jus',
    'iced tea',
    'eistee',
    'tea',
    'tee',
    'the glace',
    'horchata',
    'lassi',
    'kombucha',
    'sirup',
    'siroop',
  ],
  RecipeTagConcept.snack: [
    'snack*',
    'appetizer*',
    'appetiser*',
    'starter*',
    'vorspeise*',
    'aperitivo*',
    'aperitif*',
    'apero',
    'hapje*',
    '*hapjes',
    'borrelhapje*',
    'tapas',
    'tapa',
    'bites',
    'bite',
    'dip',
    'dips',
    'blini*',
    'canape*',
    'amuse*',
    'finger food',
    'fingerfood',
    'nuggets',
    '*nuggets',
    'popcorn',
    'energy balls',
    'bliss balls',
    'taschen',
    '*taschen',
    'turnover*',
    'chausson*',
    'feuillete*',
    'carpaccio',
    'ceviche',
    'tartare',
    'terrine',
    'pate',
    'rillettes',
    'foie gras',
    'sausage roll*',
    'saucijzenbroodje*',
    'deviled eggs',
    'devilled eggs',
    'oeufs mimosa',
    'gefullte eier',
    'kroket*',
    'bitterbal*',
    'croquette*',
    'empanada*',
    'spring roll*',
    'loempia*',
    'crackers',
    'crisps',
    'chips and dip',
    'puffs',
    'pinchos',
    'pintxos',
    'montadito*',
    'toast',
    'toasts',
    'tostadas',
    'crostini',
    'bruschette',
    'gougere*',
    'cheese straws',
    'kaasstengels',
    'flammkuchen',
    'tarte flambee',
  ],
};

/// Dishes that belong to a cuisine, with their meal type.
const _cuisineDishes = <String, (RecipeTagConcept?, RecipeTagConcept)>{
  // Italian
  'tiramisu': (RecipeTagConcept.dessert, RecipeTagConcept.italian),
  'panna cotta': (RecipeTagConcept.dessert, RecipeTagConcept.italian),
  'cannoli': (RecipeTagConcept.dessert, RecipeTagConcept.italian),
  'semifreddo': (RecipeTagConcept.dessert, RecipeTagConcept.italian),
  'panettone': (RecipeTagConcept.baking, RecipeTagConcept.italian),
  'biscotti': (RecipeTagConcept.baking, RecipeTagConcept.italian),
  'lasagne': (RecipeTagConcept.main, RecipeTagConcept.italian),
  'lasagna': (RecipeTagConcept.main, RecipeTagConcept.italian),
  'bolognese': (RecipeTagConcept.main, RecipeTagConcept.italian),
  'carbonara': (RecipeTagConcept.main, RecipeTagConcept.italian),
  'cannelloni': (RecipeTagConcept.main, RecipeTagConcept.italian),
  'ravioli': (RecipeTagConcept.main, RecipeTagConcept.italian),
  'tortellini': (RecipeTagConcept.main, RecipeTagConcept.italian),
  'tortelloni': (RecipeTagConcept.main, RecipeTagConcept.italian),
  'gnocchi': (RecipeTagConcept.main, RecipeTagConcept.italian),
  'pizza': (RecipeTagConcept.main, RecipeTagConcept.italian),
  'pizzas': (RecipeTagConcept.main, RecipeTagConcept.italian),
  'calzone': (RecipeTagConcept.main, RecipeTagConcept.italian),
  'ossobuco': (RecipeTagConcept.main, RecipeTagConcept.italian),
  'saltimbocca': (RecipeTagConcept.main, RecipeTagConcept.italian),
  'parmigiana': (RecipeTagConcept.main, RecipeTagConcept.italian),
  'arancini': (RecipeTagConcept.snack, RecipeTagConcept.italian),
  'bruschetta': (RecipeTagConcept.snack, RecipeTagConcept.italian),
  'minestrone': (RecipeTagConcept.soup, RecipeTagConcept.italian),
  'caprese': (RecipeTagConcept.salad, RecipeTagConcept.italian),
  'focaccia': (RecipeTagConcept.baking, RecipeTagConcept.italian),
  // French
  'tartiflette': (RecipeTagConcept.main, RecipeTagConcept.french),
  'ratatouille': (RecipeTagConcept.main, RecipeTagConcept.french),
  'blanquette': (RecipeTagConcept.main, RecipeTagConcept.french),
  'bourguignon': (RecipeTagConcept.main, RecipeTagConcept.french),
  'coq au vin': (RecipeTagConcept.main, RecipeTagConcept.french),
  'cassoulet': (RecipeTagConcept.main, RecipeTagConcept.french),
  'pot au feu': (RecipeTagConcept.main, RecipeTagConcept.french),
  'quiche lorraine': (RecipeTagConcept.main, RecipeTagConcept.french),
  'croque monsieur': (RecipeTagConcept.main, RecipeTagConcept.french),
  'soupe a l oignon': (RecipeTagConcept.soup, RecipeTagConcept.french),
  'french onion soup': (RecipeTagConcept.soup, RecipeTagConcept.french),
  'creme brulee': (RecipeTagConcept.dessert, RecipeTagConcept.french),
  'clafoutis': (RecipeTagConcept.dessert, RecipeTagConcept.french),
  'bouillabaisse': (RecipeTagConcept.soup, RecipeTagConcept.french),
  'croissant': (RecipeTagConcept.baking, RecipeTagConcept.french),
  'croissants': (RecipeTagConcept.baking, RecipeTagConcept.french),
  'gratin dauphinois': (RecipeTagConcept.side, RecipeTagConcept.french),
  'salade nicoise': (RecipeTagConcept.salad, RecipeTagConcept.french),
  'carottes rapees': (RecipeTagConcept.salad, RecipeTagConcept.french),
  'crepe': (RecipeTagConcept.dessert, RecipeTagConcept.french),
  'crepes': (RecipeTagConcept.dessert, RecipeTagConcept.french),
  'tarte tatin': (RecipeTagConcept.dessert, RecipeTagConcept.french),
  'oeufs a la neige': (RecipeTagConcept.dessert, RecipeTagConcept.french),
  'ile flottante': (RecipeTagConcept.dessert, RecipeTagConcept.french),
  'iles flottantes': (RecipeTagConcept.dessert, RecipeTagConcept.french),
  // Spanish
  'paella': (RecipeTagConcept.main, RecipeTagConcept.spanish),
  'gazpacho': (RecipeTagConcept.soup, RecipeTagConcept.spanish),
  'salmorejo': (RecipeTagConcept.soup, RecipeTagConcept.spanish),
  'fabada': (RecipeTagConcept.main, RecipeTagConcept.spanish),
  'tortilla espanola': (RecipeTagConcept.main, RecipeTagConcept.spanish),
  'tortilla de patatas': (RecipeTagConcept.main, RecipeTagConcept.spanish),
  'tortilla de patata': (RecipeTagConcept.main, RecipeTagConcept.spanish),
  'huevos rotos': (RecipeTagConcept.main, RecipeTagConcept.spanish),
  'croquetas': (RecipeTagConcept.snack, RecipeTagConcept.spanish),
  'croqueta': (RecipeTagConcept.snack, RecipeTagConcept.spanish),
  'sangria': (RecipeTagConcept.drink, RecipeTagConcept.spanish),
  'tinto de verano': (RecipeTagConcept.drink, RecipeTagConcept.spanish),
  'calimocho': (RecipeTagConcept.drink, RecipeTagConcept.spanish),
  'kalimotxo': (RecipeTagConcept.drink, RecipeTagConcept.spanish),
  'leche frita': (RecipeTagConcept.dessert, RecipeTagConcept.spanish),
  'tocino de cielo': (RecipeTagConcept.dessert, RecipeTagConcept.spanish),
  'patatas bravas': (RecipeTagConcept.snack, RecipeTagConcept.spanish),
  'crema catalana': (RecipeTagConcept.dessert, RecipeTagConcept.spanish),
  'arroz con leche': (RecipeTagConcept.dessert, RecipeTagConcept.spanish),
  'churros': (RecipeTagConcept.dessert, RecipeTagConcept.spanish),
  'pisto': (RecipeTagConcept.main, RecipeTagConcept.spanish),
  // Mexican
  'taco': (RecipeTagConcept.main, RecipeTagConcept.mexican),
  'tacos': (RecipeTagConcept.main, RecipeTagConcept.mexican),
  'burrito*': (RecipeTagConcept.main, RecipeTagConcept.mexican),
  'enchilada*': (RecipeTagConcept.main, RecipeTagConcept.mexican),
  'fajita*': (RecipeTagConcept.main, RecipeTagConcept.mexican),
  'quesadilla*': (RecipeTagConcept.main, RecipeTagConcept.mexican),
  'chilaquiles': (RecipeTagConcept.main, RecipeTagConcept.mexican),
  'tamales': (RecipeTagConcept.main, RecipeTagConcept.mexican),
  'pozole': (RecipeTagConcept.soup, RecipeTagConcept.mexican),
  'guacamole': (RecipeTagConcept.snack, RecipeTagConcept.mexican),
  'nachos': (RecipeTagConcept.snack, RecipeTagConcept.mexican),
  'huevos rancheros': (RecipeTagConcept.breakfast, RecipeTagConcept.mexican),
  // Indian
  'tikka masala': (RecipeTagConcept.main, RecipeTagConcept.indian),
  'korma': (RecipeTagConcept.main, RecipeTagConcept.indian),
  'biryani': (RecipeTagConcept.main, RecipeTagConcept.indian),
  'vindaloo': (RecipeTagConcept.main, RecipeTagConcept.indian),
  'tandoori': (RecipeTagConcept.main, RecipeTagConcept.indian),
  'dal': (RecipeTagConcept.main, RecipeTagConcept.indian),
  'dhal': (RecipeTagConcept.main, RecipeTagConcept.indian),
  'daal': (RecipeTagConcept.main, RecipeTagConcept.indian),
  'chana masala': (RecipeTagConcept.main, RecipeTagConcept.indian),
  'palak paneer': (RecipeTagConcept.main, RecipeTagConcept.indian),
  'butter chicken': (RecipeTagConcept.main, RecipeTagConcept.indian),
  'samosa*': (RecipeTagConcept.snack, RecipeTagConcept.indian),
  'pakora*': (RecipeTagConcept.snack, RecipeTagConcept.indian),
  'raita': (RecipeTagConcept.side, RecipeTagConcept.indian),
  // Chinese
  'kung pao': (RecipeTagConcept.main, RecipeTagConcept.chinese),
  'lo mein': (RecipeTagConcept.main, RecipeTagConcept.chinese),
  'chow mein': (RecipeTagConcept.main, RecipeTagConcept.chinese),
  'mapo tofu': (RecipeTagConcept.main, RecipeTagConcept.chinese),
  'char siu': (RecipeTagConcept.main, RecipeTagConcept.chinese),
  'sweet and sour': (RecipeTagConcept.main, RecipeTagConcept.chinese),
  'dim sum': (RecipeTagConcept.snack, RecipeTagConcept.chinese),
  'wonton*': (RecipeTagConcept.snack, RecipeTagConcept.chinese),
  'bao': (RecipeTagConcept.snack, RecipeTagConcept.chinese),
  'jiaozi': (RecipeTagConcept.snack, RecipeTagConcept.chinese),
  'fried rice': (RecipeTagConcept.main, RecipeTagConcept.chinese),
  // Japanese
  'sushi': (RecipeTagConcept.main, RecipeTagConcept.japanese),
  'ramen': (RecipeTagConcept.soup, RecipeTagConcept.japanese),
  'udon': (RecipeTagConcept.main, RecipeTagConcept.japanese),
  'teriyaki': (RecipeTagConcept.main, RecipeTagConcept.japanese),
  'katsu': (RecipeTagConcept.main, RecipeTagConcept.japanese),
  'tempura': (RecipeTagConcept.main, RecipeTagConcept.japanese),
  'yakitori': (RecipeTagConcept.main, RecipeTagConcept.japanese),
  'donburi': (RecipeTagConcept.main, RecipeTagConcept.japanese),
  'okonomiyaki': (RecipeTagConcept.main, RecipeTagConcept.japanese),
  'gyoza': (RecipeTagConcept.snack, RecipeTagConcept.japanese),
  'onigiri': (RecipeTagConcept.snack, RecipeTagConcept.japanese),
  'miso soup': (RecipeTagConcept.soup, RecipeTagConcept.japanese),
  'misosuppe': (RecipeTagConcept.soup, RecipeTagConcept.japanese),
  'misosoep': (RecipeTagConcept.soup, RecipeTagConcept.japanese),
  'mochi': (RecipeTagConcept.dessert, RecipeTagConcept.japanese),
  // Korean
  'bibimbap': (RecipeTagConcept.main, RecipeTagConcept.korean),
  'bulgogi': (RecipeTagConcept.main, RecipeTagConcept.korean),
  'tteokbokki': (RecipeTagConcept.main, RecipeTagConcept.korean),
  'japchae': (RecipeTagConcept.main, RecipeTagConcept.korean),
  'kimchi jjigae': (RecipeTagConcept.soup, RecipeTagConcept.korean),
  'kimbap': (RecipeTagConcept.snack, RecipeTagConcept.korean),
  // Thai
  'pad thai': (RecipeTagConcept.main, RecipeTagConcept.thai),
  'green curry': (RecipeTagConcept.main, RecipeTagConcept.thai),
  'red curry': (RecipeTagConcept.main, RecipeTagConcept.thai),
  'massaman': (RecipeTagConcept.main, RecipeTagConcept.thai),
  'tom yum': (RecipeTagConcept.soup, RecipeTagConcept.thai),
  'tom kha': (RecipeTagConcept.soup, RecipeTagConcept.thai),
  'som tam': (RecipeTagConcept.salad, RecipeTagConcept.thai),
  'larb': (RecipeTagConcept.salad, RecipeTagConcept.thai),
  // Greek
  'moussaka': (RecipeTagConcept.main, RecipeTagConcept.greek),
  'souvlaki': (RecipeTagConcept.main, RecipeTagConcept.greek),
  'gyros': (RecipeTagConcept.main, RecipeTagConcept.greek),
  'stifado': (RecipeTagConcept.main, RecipeTagConcept.greek),
  'spanakopita': (RecipeTagConcept.snack, RecipeTagConcept.greek),
  'tzatziki': (RecipeTagConcept.snack, RecipeTagConcept.greek),
  'greek salad': (RecipeTagConcept.salad, RecipeTagConcept.greek),
  'horiatiki': (RecipeTagConcept.salad, RecipeTagConcept.greek),
  // Middle Eastern
  'hummus': (RecipeTagConcept.snack, RecipeTagConcept.middleEastern),
  'houmous': (RecipeTagConcept.snack, RecipeTagConcept.middleEastern),
  'falafel': (RecipeTagConcept.main, RecipeTagConcept.middleEastern),
  'shakshuka': (RecipeTagConcept.breakfast, RecipeTagConcept.middleEastern),
  'shakshouka': (RecipeTagConcept.breakfast, RecipeTagConcept.middleEastern),
  'tabbouleh': (RecipeTagConcept.salad, RecipeTagConcept.middleEastern),
  'taboule': (RecipeTagConcept.salad, RecipeTagConcept.middleEastern),
  'fattoush': (RecipeTagConcept.salad, RecipeTagConcept.middleEastern),
  'shawarma': (RecipeTagConcept.main, RecipeTagConcept.middleEastern),
  'baba ganoush': (RecipeTagConcept.snack, RecipeTagConcept.middleEastern),
  'baklava': (RecipeTagConcept.dessert, RecipeTagConcept.middleEastern),
  'kofta': (RecipeTagConcept.main, RecipeTagConcept.middleEastern),
  'kofte': (RecipeTagConcept.main, RecipeTagConcept.middleEastern),
  'labneh': (RecipeTagConcept.snack, RecipeTagConcept.middleEastern),
};

/// Meat and fish: a main when the title names no dish.
const _proteins = [
  'chicken',
  'kip',
  'kipfilet*',
  'kippen*',
  'hahnchen*',
  'huhn',
  'huhnchen*',
  'poulet',
  'pollo',
  'beef',
  'rind',
  'rinder*',
  'boeuf',
  'ternera',
  'carne',
  'pork',
  'schwein*',
  'porc',
  'cerdo',
  'varken*',
  'lamb',
  'lamm*',
  'agneau',
  'cordero',
  'lam',
  'turkey',
  'pute',
  'puten*',
  'dinde',
  'pavo',
  'kalkoen',
  'duck',
  'ente',
  'canard',
  'pato',
  'eend',
  'salmon',
  'lachs*',
  'saumon',
  'zalm*',
  'fish',
  'fisch',
  'poisson',
  'pescado',
  'vis',
  'cod',
  'kabeljauw',
  'cabillaud',
  'bacalao',
  'trout',
  'forelle*',
  'truite',
  'tuna',
  'thunfisch',
  'thon',
  'atun',
  'tonijn',
  'shrimp',
  'prawns',
  'garnalen',
  'crevettes',
  'gambas',
  'langostinos',
  'steak*',
  'ribs',
  'spareribs',
  'rabbit',
  'kaninchen',
  'lapin',
  'conejo',
  'konijn',
  'veal',
  'kalb*',
  'veau',
  'venison',
  'hirsch*',
  'hert*',
  'chapon',
  'pintade',
  'sausage*',
  'saucisse*',
  'salchicha*',
  'bratwurst',
  'chorizo',
  'mince',
  'hackfleisch',
  'gehakt',
  'meatballs',
  'frikadelle*',
  'gehaktbal*',
  'albondigas',
  'boulettes',
  'scampi',
  'mussels',
  'moules',
  'mejillones',
  'mosselen',
  'squid',
  'calamares',
  'inktvis',
  'seafood',
  'mariscos',
  'zeevruchten',
  'meeresfruchte',
  'fruits de mer',
  'lomo',
  'solomillo',
  'ossenhaas',
  'varkenshaas',
  'filet mignon',
  'goose',
  'gans',
  'oie',
  'quail',
];

/// An ingredient naming meat that does not make the dish a main: a stock, a
/// cube, a sauce.
const _notTheMeat = [
  'stock',
  'broth',
  'bouillon*',
  'bruhe',
  '*bruhe',
  'fond',
  'fumet',
  'caldo',
  'cube',
  'cubes',
  'blokje*',
  '*blokje',
  'wurfel',
  'sauce',
  'saus',
  'salsa',
  'powder',
  'pulver',
  'poeder',
  'polvo',
  'fat',
  'schmalz',
  'gelatin*',
  'gelatine',
  'jus',
  // A rib of celery.
  'celery rib*',
  'rib* of celery',
];

/// Not a dish to tag a meal type on: a sauce, a glaze, a marinade, a jam.
const _notDishes = [
  'sauce',
  '*sauce',
  'sosse',
  '*sosse',
  'saus',
  '*saus',
  'dressing*',
  'marinade*',
  'marinada',
  'glaze',
  'glazing',
  'glacage',
  'glasur*',
  'frosting',
  'icing',
  'jam',
  'marmelade',
  'marmalade',
  'konfiture',
  'confiture',
  'mermelada',
  'gelee',
  'jelly',
  'pesto',
  'stock',
  'broth',
  'bruhe',
  '*bruhe',
  'fond',
  'vinaigrette',
  'mayonnaise',
  'mayo',
  'aioli',
  'chutney',
  'relish',
  'pickles',
  'pickled',
  'spice mix',
  'seasoning',
  'gewurzmischung',
  'rub',
  'gravy',
  'syrup',
  'sirop',
  'spread',
  'aufstrich',
  'smeersel',
  'teig',
  '*teig',
  'dough',
  'pate brisee',
  'masa',
  'deeg',
  'dog treats',
  'hundekekse',
  'hondenkoekjes',
  'friandises pour chien',
  'premios para perros',
  'caramel sauce',
  'coulis',
  'ganache',
  'curd',
  'butter',
  'buttercream',
  'creme patissiere',
  'salsa verde',
];

/// Words that name a cuisine or its country.
const _cuisineWords = <RecipeTagConcept, List<String>>{
  RecipeTagConcept.italian: [
    'italian',
    'italienisch*',
    'italien',
    'italienne*',
    'italiano',
    'italiana',
    'italiaans*',
    'italy',
    'italia',
    'italie',
    'italienne',
  ],
  RecipeTagConcept.french: [
    'french',
    'franzosisch*',
    'francais*',
    'frances',
    'francesa',
    'frans*',
    'france',
    'frankreich',
    'francia',
    'frankrijk',
  ],
  RecipeTagConcept.spanish: [
    'spanish',
    'spanisch*',
    'espagnol*',
    'espanol',
    'espanola',
    'spaans*',
    'spain',
    'spanien',
    'espagne',
    'espana',
    'spanje',
  ],
  RecipeTagConcept.mexican: [
    'mexican',
    'mexikanisch*',
    'mexicain*',
    'mexicano',
    'mexicana',
    'mexicaans*',
    'mexico',
    'mexiko',
    'mexique',
  ],
  RecipeTagConcept.indian: [
    'indian',
    'indisch*',
    'indien',
    'indienne',
    'hindu',
    'indiaas*',
    'india',
  ],
  RecipeTagConcept.chinese: [
    'chinese',
    'chinesisch*',
    'chinois*',
    'chino',
    'china',
    'chinees',
  ],
  RecipeTagConcept.japanese: [
    'japanese',
    'japanisch*',
    'japonais*',
    'japones',
    'japonesa',
    'japans*',
    'japan',
    'japon',
  ],
  RecipeTagConcept.korean: [
    'korean',
    'koreanisch*',
    'coreen*',
    'coreano',
    'coreana',
    'koreaans*',
    'korea',
    'coree',
  ],
  RecipeTagConcept.thai: [
    'thai',
    'thailandisch*',
    'thailandais*',
    'tailandes',
    'tailandesa',
    'thais',
    'thaise',
    'thailand',
    'tailandia',
    'thailande',
  ],
  RecipeTagConcept.greek: [
    'greek',
    'griechisch*',
    'grec',
    'grecque',
    'griego',
    'griega',
    'grieks*',
    'greece',
    'griechenland',
    'grece',
    'grecia',
    'griekenland',
  ],
  RecipeTagConcept.middleEastern: [
    'middle eastern',
    'lebanese',
    'libanesisch*',
    'libanais*',
    'libanes',
    'libanesa',
    'libanees*',
    'levantine',
    'orientalisch*',
    'midden oosters*',
    'syrian',
    'syrisch*',
    'persian',
    'persisch*',
  ],
};

/// Ingredients hardly used outside one cuisine. Two different ones make it.
const _signatureIngredients = <RecipeTagConcept, List<String>>{
  RecipeTagConcept.indian: [
    'garam masala',
    'paneer',
    'ghee',
    'curry leaves',
    'curryblatter',
    'fenugreek',
    'bockshornklee',
    'fenugrec',
    'asafoetida',
    'kasuri methi',
    'chaat masala',
    'tandoori*',
    'amchur',
  ],
  RecipeTagConcept.thai: [
    'fish sauce',
    'fischsauce',
    'sauce poisson',
    'nuoc mam',
    'vissaus',
    'salsa de pescado',
    'lemongrass',
    'zitronengras',
    'citronnelle',
    'citroengras',
    'hierba limon',
    'galangal',
    'galgant',
    'kaffir*',
    'makrut',
    'thai basil',
    'thaibasilikum',
    'thai curry paste',
    'red curry paste',
    'green curry paste',
    'tom kha paste',
    'tom yum paste',
  ],
  RecipeTagConcept.korean: [
    'gochujang',
    'gochugaru',
    'kimchi',
    'doenjang',
    'tteok*',
  ],
  RecipeTagConcept.japanese: [
    'dashi',
    'mirin',
    'miso',
    'nori',
    'wasabi',
    'furikake',
    'shichimi',
    'bonito',
    'umeboshi',
    'sushi rice',
    'sushireis',
  ],
  RecipeTagConcept.chinese: [
    'shaoxing',
    'hoisin',
    'five spice',
    'funf gewurze pulver',
    'cinq epices',
    'oyster sauce',
    'austernsauce',
    'oestersaus',
    'black vinegar',
    'chinese black vinegar',
    'doubanjiang',
    'sichuan pepper',
    'szechuan pepper',
    'sichuanpfeffer',
    'bok choy',
    'pak choi',
    'paksoi',
    'chinkiang',
  ],
  RecipeTagConcept.mexican: [
    'chipotle*',
    'tortilla',
    'tortillas',
    'guajillo',
    'ancho',
    'poblano',
    'jalapeno*',
    'cotija',
    'queso fresco',
    'epazote',
    'masa harina',
    'tomatillo*',
    'pasilla',
    'adobo',
  ],
};

const _flours = [
  'flour',
  'mehl',
  '*mehl',
  'farine',
  'harina',
  'bloem',
  'meel',
  '*meel',
];

const _sweetOrRisen = [
  'sugar',
  '*sugar',
  'zucker',
  '*zucker',
  'sucre',
  'azucar',
  'suiker',
  '*suiker',
  'honey',
  'honig',
  'miel',
  'honing',
  'yeast',
  'hefe',
  '*hefe',
  'levure',
  'levadura',
  'gist',
  'baking powder',
  'backpulver',
  'backin',
  'bakpoeder',
  'polvo de hornear',
  'baking soda',
  'natron',
  'chocolate',
  'schokolade',
  'chocolat',
  'chocolade',
  'kuverture',
  'zartbitterkuverture',
  'puderzucker',
  'staubzucker',
];

/// The oven, not the pan: German "backen" and Dutch "bak" also fry.
const _ovenWords = {
  'oven',
  'ovens',
  'bake',
  'baked',
  'baking',
  'backofen',
  'ofen',
  'backblech',
  'four',
  'enfournez',
  'enfourner',
  'horno',
  'hornear',
  'hornea',
  'bakken',
  'bakplaat',
};
