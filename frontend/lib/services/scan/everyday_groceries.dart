// The words people write on a shopping list most, in each of the app's
// languages, commonest first: what the add line offers before anything else.
//
// The catalog knows thousands of items and nothing about how common one is:
// "che" offered four cheddars and no cheese, "bro" a make-up brush to a German
// after bread. This table is the everyday half of every household's list, and
// it is code: it answers in the same frame as the keystroke, on the first
// screen of a first launch, before any catalog is installed or downloaded.
//
// A new row: put it where it is as common as its neighbours. "/" separates
// other words for the same thing, the usual one first. The id is the
// catalog's (test/services/everyday_groceries_test.dart checks it), empty
// where the catalog has no such item.
import '../../utils/item_glyph.dart' show foldItemWords;

/// One match of what was typed.
class EverydayGrocery {
  const EverydayGrocery({required this.canonicalItemId, required this.name});

  /// The catalog item, or null where the catalog has none.
  final String? canonicalItemId;

  /// The word as people write it, in the reader's language.
  final String name;
}

/// The everyday words [query] begins, in the reader's language: a word typed
/// in full first, then by how common they are; from three letters also words
/// inside a name ("juice" is orange juice). When nothing starts that way, the
/// words one slip away ("tomatos", "yoghu", "brocoli"). One line per item.
List<EverydayGrocery> everydayGroceries(
  String query, {
  required String lang,
  int limit = 8,
}) {
  final q = foldItemWords(query);
  if (q.isEmpty || limit <= 0) return const [];
  final words = _wordsFor(lang);
  final exact = <_Word>[], starts = <_Word>[], inside = <_Word>[];
  for (final word in words) {
    if (word.folded == q) {
      exact.add(word);
    } else if (word.folded.startsWith(q)) {
      starts.add(word);
    } else if (q.length >= 3 && word.folded.contains(' $q')) {
      inside.add(word);
    }
  }
  final nearly = <_Word>[];
  if (exact.isEmpty && starts.isEmpty && inside.isEmpty && q.length >= 4) {
    for (final word in words) {
      if (_oneSlipAway(q, word.folded)) nearly.add(word);
    }
  }
  final seen = <int>{};
  return [
    for (final word in [...exact, ...starts, ...inside, ...nearly])
      if (seen.add(word.row))
        EverydayGrocery(canonicalItemId: word.id, name: word.name),
  ].take(limit).toList(growable: false);
}

/// The everyday word for a catalog item in [lang], or null for a rarer one.
String? everydayName(String canonicalItemId, {required String lang}) {
  for (final word in _wordsFor(lang)) {
    if (word.id == canonicalItemId) return word.name;
  }
  return null;
}

/// Whether [typed] begins [word] but for one letter missing, extra, wrong or
/// swapped with its neighbour. The first letter has to be right: people know
/// how a word starts, and short words are all one letter from another.
bool _oneSlipAway(String typed, String word) {
  if (word.length < 4 || typed.codeUnitAt(0) != word.codeUnitAt(0)) {
    return false;
  }
  var i = 0;
  while (i < typed.length && i < word.length && typed[i] == word[i]) {
    i++;
  }
  // The word in full with letters after it ("milky") is another word, but
  // for a doubled or plural ending ("tomatos" stops inside "tomatoes").
  if (i == word.length) return false;
  final rest = typed.substring(i);
  bool goesOn(int typedFrom, int wordFrom) =>
      wordFrom <= word.length &&
      typedFrom <= rest.length &&
      word.substring(wordFrom).startsWith(rest.substring(typedFrom));
  return goesOn(0, i + 1) || // one missing
      goesOn(1, i) || // one extra
      goesOn(1, i + 1) || // one wrong
      (rest.length >= 2 &&
          i + 1 < word.length &&
          rest[0] == word[i + 1] &&
          rest[1] == word[i] &&
          goesOn(2, i + 2)); // two swapped
}

class _Word {
  const _Word(this.row, this.id, this.name, this.folded);
  final int row;
  final String? id;
  final String name;
  final String folded;
}

/// The words of one language, folded, commonest first; made on first use.
final _byLang = <String, List<_Word>>{};

List<_Word> _wordsFor(String lang) => _byLang.putIfAbsent(lang, () {
      return [
        for (final (i, row) in kEverydayGroceries.indexed)
          for (final name in switch (lang) {
            'de' => row.$3,
            'fr' => row.$4,
            'es' => row.$5,
            'nl' => row.$6,
            _ => row.$2,
          }
              .split('/'))
            _Word(i, row.$1.isEmpty ? null : row.$1, name, foldItemWords(name)),
      ];
    });

/// Catalog id, English, German, French, Spanish, Dutch.
const kEverydayGroceries = <(String, String, String, String, String, String)>[
  ('milk', 'Milk', 'Milch', 'Lait', 'Leche', 'Melk'),
  ('bread', 'Bread', 'Brot', 'Pain', 'Pan', 'Brood'),
  ('eggs', 'Eggs', 'Eier', 'Œufs', 'Huevos', 'Eieren'),
  ('butter', 'Butter', 'Butter', 'Beurre', 'Mantequilla', 'Boter'),
  ('cheese', 'Cheese', 'Käse', 'Fromage', 'Queso', 'Kaas'),
  ('banana', 'Bananas', 'Bananen', 'Bananes', 'Plátanos', 'Bananen'),
  ('apple', 'Apples', 'Äpfel', 'Pommes', 'Manzanas', 'Appels'),
  ('tomato', 'Tomatoes', 'Tomaten', 'Tomates', 'Tomates', 'Tomaten'),
  (
    'potato',
    'Potatoes',
    'Kartoffeln',
    'Pommes de terre',
    'Patatas/Papas',
    'Aardappelen'
  ),
  ('onion', 'Onions', 'Zwiebeln', 'Oignons', 'Cebollas', 'Uien'),
  ('coffee', 'Coffee', 'Kaffee', 'Café', 'Café', 'Koffie'),
  ('yogurt', 'Yogurt', 'Joghurt', 'Yaourt', 'Yogur', 'Yoghurt'),
  (
    'toilet_paper',
    'Toilet paper',
    'Toilettenpapier/Klopapier',
    'Papier toilette',
    'Papel higiénico',
    'Wc-papier/Toiletpapier'
  ),
  (
    'chicken_breast',
    'Chicken breast',
    'Hähnchenbrust',
    'Blanc de poulet',
    'Pechuga de pollo',
    'Kipfilet'
  ),
  ('chicken', 'Chicken', 'Hähnchen', 'Poulet', 'Pollo', 'Kip'),
  ('pasta', 'Pasta', 'Nudeln/Pasta', 'Pâtes', 'Pasta', 'Pasta'),
  ('rice', 'Rice', 'Reis', 'Riz', 'Arroz', 'Rijst'),
  ('garlic', 'Garlic', 'Knoblauch', 'Ail', 'Ajo', 'Knoflook'),
  ('carrot', 'Carrots', 'Karotten/Möhren', 'Carottes', 'Zanahorias', 'Wortels'),
  ('cucumber', 'Cucumber', 'Gurke', 'Concombre', 'Pepino', 'Komkommer'),
  (
    'bell_pepper',
    'Bell peppers/Peppers',
    'Paprika',
    'Poivrons',
    'Pimientos',
    'Paprika'
  ),
  (
    'mineral_water',
    'Water/Mineral water',
    'Wasser/Mineralwasser',
    'Eau/Eau minérale',
    'Agua/Agua mineral',
    'Water/Mineraalwater'
  ),
  (
    'orange_juice',
    'Orange juice',
    'Orangensaft',
    "Jus d'orange",
    'Zumo de naranja',
    'Sinaasappelsap'
  ),
  ('lemon', 'Lemons', 'Zitronen', 'Citrons', 'Limones', 'Citroenen'),
  (
    'head_lettuce',
    'Lettuce',
    'Salat/Kopfsalat',
    'Salade/Laitue',
    'Lechuga',
    'Sla'
  ),
  (
    'ground_beef',
    'Ground beef/Minced beef',
    'Hackfleisch',
    'Viande hachée/Steak haché',
    'Carne picada',
    'Gehakt'
  ),
  (
    'olive_oil',
    'Olive oil',
    'Olivenöl',
    "Huile d'olive",
    'Aceite de oliva',
    'Olijfolie'
  ),
  ('sugar', 'Sugar', 'Zucker', 'Sucre', 'Azúcar', 'Suiker'),
  ('flour', 'Flour', 'Mehl', 'Farine', 'Harina', 'Bloem/Meel'),
  ('salt', 'Salt', 'Salz', 'Sel', 'Sal', 'Zout'),
  ('pepper', 'Pepper/Black pepper', 'Pfeffer', 'Poivre', 'Pimienta', 'Peper'),
  (
    'breakfast_cereal',
    'Cereal/Breakfast cereal',
    'Cerealien/Frühstücksflocken',
    'Céréales',
    'Cereales',
    'Ontbijtgranen'
  ),
  ('muesli', 'Muesli', 'Müsli', 'Muesli', 'Muesli', 'Muesli'),
  (
    'oatmeal',
    'Oats',
    'Haferflocken',
    "Flocons d'avoine",
    'Copos de avena/Avena',
    'Havermout'
  ),
  ('avocado', 'Avocados', 'Avocados', 'Avocats', 'Aguacates', "Avocado's"),
  (
    'mushrooms',
    'Mushrooms',
    'Champignons/Pilze',
    'Champignons',
    'Champiñones',
    'Champignons'
  ),
  ('ham', 'Ham', 'Schinken', 'Jambon', 'Jamón', 'Ham'),
  (
    'pork_bacon',
    'Bacon',
    'Speck/Bacon',
    'Bacon/Lardons',
    'Beicon/Bacon',
    'Bacon/Spek'
  ),
  ('salmon', 'Salmon', 'Lachs', 'Saumon', 'Salmón', 'Zalm'),
  ('tuna', 'Tuna', 'Thunfisch', 'Thon', 'Atún', 'Tonijn'),
  ('cream', 'Cream', 'Sahne', 'Crème', 'Nata', 'Room/Slagroom'),
  (
    'potato_chips',
    'Chips/Crisps',
    'Chips/Kartoffelchips',
    'Chips',
    'Patatas fritas/Papas fritas',
    'Chips'
  ),
  (
    'chocolate',
    'Chocolate',
    'Schokolade',
    'Chocolat',
    'Chocolate',
    'Chocolade'
  ),
  (
    'cookies',
    'Cookies/Biscuits',
    'Kekse',
    'Biscuits/Gâteaux',
    'Galletas',
    'Koekjes'
  ),
  ('tea', 'Tea', 'Tee', 'Thé', 'Té', 'Thee'),
  ('beer', 'Beer', 'Bier', 'Bière', 'Cerveza', 'Bier'),
  ('wine', 'Wine', 'Wein', 'Vin', 'Vino', 'Wijn'),
  (
    'kitchen_roll',
    'Paper towels/Kitchen roll',
    'Küchenrolle/Küchenpapier',
    'Essuie-tout/Sopalin',
    'Papel de cocina',
    'Keukenpapier/Keukenrol'
  ),
  (
    'dish_soap',
    'Dish soap/Washing-up liquid',
    'Spülmittel/Spüli',
    'Liquide vaisselle',
    'Lavavajillas/Jabón de platos',
    'Afwasmiddel'
  ),
  (
    'laundry_detergent',
    'Laundry detergent/Detergent',
    'Waschmittel',
    'Lessive',
    'Detergente',
    'Wasmiddel'
  ),
  (
    'trash_bags',
    'Trash bags/Bin bags/Garbage bags',
    'Müllbeutel/Mülltüten',
    'Sacs poubelle',
    'Bolsas de basura',
    'Vuilniszakken'
  ),
  (
    'dishwasher_tablets',
    'Dishwasher tablets',
    'Spülmaschinentabs',
    'Pastilles lave-vaisselle',
    'Pastillas lavavajillas',
    'Vaatwastabletten'
  ),
  ('shampoo', 'Shampoo', 'Shampoo', 'Shampoing', 'Champú', 'Shampoo'),
  (
    'toothpaste',
    'Toothpaste',
    'Zahnpasta',
    'Dentifrice',
    'Pasta de dientes',
    'Tandpasta'
  ),
  (
    'hand_soap',
    'Soap/Hand soap',
    'Seife/Handseife',
    'Savon',
    'Jabón/Jabón de manos',
    'Zeep/Handzeep'
  ),
  (
    'shower_gel',
    'Shower gel',
    'Duschgel',
    'Gel douche',
    'Gel de ducha',
    'Douchegel'
  ),
  ('deodorant', 'Deodorant', 'Deo', 'Déodorant', 'Desodorante', 'Deodorant'),
  (
    'facial_tissue',
    'Tissues',
    'Taschentücher',
    'Mouchoirs',
    'Pañuelos',
    'Zakdoekjes'
  ),
  ('strawberry', 'Strawberries', 'Erdbeeren', 'Fraises', 'Fresas', 'Aardbeien'),
  ('orange', 'Oranges', 'Orangen', 'Oranges', 'Naranjas', 'Sinaasappels'),
  (
    'grape',
    'Grapes',
    'Trauben/Weintrauben',
    'Raisin/Raisins',
    'Uvas',
    'Druiven'
  ),
  (
    'blueberry',
    'Blueberries',
    'Blaubeeren/Heidelbeeren',
    'Myrtilles',
    'Arándanos',
    'Blauwe bessen'
  ),
  (
    'raspberry',
    'Raspberries',
    'Himbeeren',
    'Framboises',
    'Frambuesas',
    'Frambozen'
  ),
  ('pear', 'Pears', 'Birnen', 'Poires', 'Peras', 'Peren'),
  ('lime', 'Limes', 'Limetten', 'Citrons verts', 'Limas', 'Limoenen'),
  ('mango', 'Mango', 'Mango', 'Mangue', 'Mango', 'Mango'),
  ('pineapple', 'Pineapple', 'Ananas', 'Ananas', 'Piña', 'Ananas'),
  (
    'watermelon',
    'Watermelon',
    'Wassermelone',
    'Pastèque',
    'Sandía',
    'Watermeloen'
  ),
  ('peach', 'Peaches', 'Pfirsiche', 'Pêches', 'Melocotones', 'Perziken'),
  ('kiwi', 'Kiwis', 'Kiwis', 'Kiwis', 'Kiwis', "Kiwi's"),
  ('spinach', 'Spinach', 'Spinat', 'Épinards', 'Espinacas', 'Spinazie'),
  ('broccoli', 'Broccoli', 'Brokkoli', 'Brocoli', 'Brócoli', 'Broccoli'),
  (
    'zucchini',
    'Zucchini/Courgettes',
    'Zucchini',
    'Courgettes',
    'Calabacín',
    'Courgette'
  ),
  (
    'eggplant',
    'Eggplant/Aubergine',
    'Aubergine',
    'Aubergine',
    'Berenjena',
    'Aubergine'
  ),
  (
    'cauliflower',
    'Cauliflower',
    'Blumenkohl',
    'Chou-fleur',
    'Coliflor',
    'Bloemkool'
  ),
  ('leek', 'Leeks', 'Lauch/Porree', 'Poireaux', 'Puerro', 'Prei'),
  ('celery', 'Celery', 'Sellerie', 'Céleri', 'Apio', 'Selderij'),
  ('corn', 'Corn/Sweetcorn', 'Mais', 'Maïs', 'Maíz', 'Mais'),
  (
    'green_beans',
    'Green beans',
    'Grüne Bohnen',
    'Haricots verts',
    'Judías verdes',
    'Sperziebonen'
  ),
  ('peas', 'Peas', 'Erbsen', 'Petits pois', 'Guisantes', 'Erwten/Doperwten'),
  (
    'sweet_potato',
    'Sweet potatoes',
    'Süßkartoffeln',
    'Patates douces',
    'Batatas/Boniatos',
    'Zoete aardappelen'
  ),
  ('pumpkin', 'Pumpkin', 'Kürbis', 'Potiron/Citrouille', 'Calabaza', 'Pompoen'),
  ('ginger', 'Ginger', 'Ingwer', 'Gingembre', 'Jengibre', 'Gember'),
  ('parsley', 'Parsley', 'Petersilie', 'Persil', 'Perejil', 'Peterselie'),
  ('basil', 'Basil', 'Basilikum', 'Basilic', 'Albahaca', 'Basilicum'),
  (
    'cilantro',
    'Cilantro/Coriander',
    'Koriander',
    'Coriandre',
    'Cilantro',
    'Koriander'
  ),
  (
    'mozzarella',
    'Mozzarella',
    'Mozzarella',
    'Mozzarella',
    'Mozzarella',
    'Mozzarella'
  ),
  ('parmesan', 'Parmesan', 'Parmesan', 'Parmesan', 'Parmesano', 'Parmezaan'),
  ('feta', 'Feta', 'Feta', 'Feta', 'Feta', 'Feta'),
  (
    'cream_cheese',
    'Cream cheese',
    'Frischkäse',
    'Fromage frais',
    'Queso crema',
    'Roomkaas'
  ),
  ('cheddar', 'Cheddar', 'Cheddar', 'Cheddar', 'Cheddar', 'Cheddar'),
  (
    'sour_cream',
    'Sour cream',
    'Saure Sahne/Schmand',
    'Crème aigre',
    'Crema agria',
    'Zure room'
  ),
  (
    'creme_fraiche',
    'Crème fraîche',
    'Crème fraîche',
    'Crème fraîche',
    'Crème fraîche',
    'Crème fraîche'
  ),
  ('quark', 'Quark', 'Quark', 'Fromage blanc', 'Queso quark', 'Kwark'),
  (
    'oat_milk',
    'Oat milk',
    'Hafermilch',
    "Lait d'avoine",
    'Leche de avena/Bebida de avena',
    'Havermelk/Haverdrank'
  ),
  (
    'almond_milk',
    'Almond milk',
    'Mandelmilch',
    "Lait d'amande",
    'Leche de almendras',
    'Amandelmelk'
  ),
  ('tofu', 'Tofu', 'Tofu', 'Tofu', 'Tofu', 'Tofu'),
  ('hummus', 'Hummus', 'Hummus', 'Houmous', 'Hummus', 'Hummus'),
  (
    'sausages',
    'Sausages',
    'Würstchen/Wurst',
    'Saucisses',
    'Salchichas',
    'Worst/Worstjes'
  ),
  ('salami', 'Salami', 'Salami', 'Salami/Saucisson', 'Salami', 'Salami'),
  ('turkey_meat', 'Turkey', 'Pute', 'Dinde', 'Pavo', 'Kalkoen'),
  (
    'shrimp',
    'Shrimp/Prawns',
    'Garnelen',
    'Crevettes',
    'Gambas/Camarones',
    'Garnalen'
  ),
  (
    'fish_sticks',
    'Fish sticks/Fish fingers',
    'Fischstäbchen',
    'Bâtonnets de poisson',
    'Palitos de pescado',
    'Vissticks'
  ),
  (
    'bread_roll',
    'Rolls/Bread rolls',
    'Brötchen',
    'Petits pains',
    'Panecillos',
    'Broodjes'
  ),
  (
    'toast_bread',
    'Toast/Sliced bread',
    'Toast/Toastbrot',
    'Pain de mie',
    'Pan de molde',
    'Toastbrood'
  ),
  (
    'baguette',
    'Baguette',
    'Baguette',
    'Baguette',
    'Barra de pan/Baguette',
    'Stokbrood'
  ),
  (
    'croissant',
    'Croissants',
    'Croissants',
    'Croissants',
    'Cruasanes',
    'Croissants'
  ),
  (
    'flour_tortilla',
    'Tortillas/Wraps',
    'Tortillas/Wraps',
    'Tortillas/Wraps',
    'Tortillas',
    "Tortilla's/Wraps"
  ),
  (
    'spaghetti',
    'Spaghetti',
    'Spaghetti',
    'Spaghetti',
    'Espaguetis',
    'Spaghetti'
  ),
  ('', 'Noodles', 'Asianudeln', 'Nouilles', 'Fideos', 'Noedels'),
  (
    'pasta_sauce',
    'Tomato sauce/Pasta sauce',
    'Tomatensoße',
    'Sauce tomate',
    'Salsa de tomate',
    'Tomatensaus'
  ),
  (
    '',
    'Passata',
    'Passierte Tomaten',
    'Passata/Coulis de tomates',
    'Tomate triturado',
    'Passata'
  ),
  (
    'tomato_paste',
    'Tomato paste',
    'Tomatenmark',
    'Concentré de tomates',
    'Tomate concentrado',
    'Tomatenpuree'
  ),
  (
    'canned_tomatoes',
    'Canned tomatoes/Tinned tomatoes',
    'Dosentomaten',
    'Tomates en conserve',
    'Tomate en lata',
    'Tomatenblokjes'
  ),
  (
    'chickpeas',
    'Chickpeas',
    'Kichererbsen',
    'Pois chiches',
    'Garbanzos',
    'Kikkererwten'
  ),
  (
    'kidney_beans',
    'Kidney beans/Beans',
    'Kidneybohnen/Bohnen',
    'Haricots rouges',
    'Alubias rojas/Frijoles',
    'Kidneybonen/Bonen'
  ),
  ('lentils', 'Lentils', 'Linsen', 'Lentilles', 'Lentejas', 'Linzen'),
  ('couscous', 'Couscous', 'Couscous', 'Couscous', 'Cuscús', 'Couscous'),
  ('quinoa', 'Quinoa', 'Quinoa', 'Quinoa', 'Quinoa', 'Quinoa'),
  (
    'sunflower_oil',
    'Sunflower oil',
    'Sonnenblumenöl',
    'Huile de tournesol',
    'Aceite de girasol',
    'Zonnebloemolie'
  ),
  ('vinegar', 'Vinegar', 'Essig', 'Vinaigre', 'Vinagre', 'Azijn'),
  (
    'soy_sauce',
    'Soy sauce',
    'Sojasoße',
    'Sauce soja',
    'Salsa de soja',
    'Sojasaus'
  ),
  ('ketchup', 'Ketchup', 'Ketchup', 'Ketchup', 'Kétchup', 'Ketchup'),
  (
    'mayonnaise',
    'Mayonnaise/Mayo',
    'Mayonnaise/Mayo',
    'Mayonnaise',
    'Mayonesa',
    'Mayonaise'
  ),
  ('mustard', 'Mustard', 'Senf', 'Moutarde', 'Mostaza', 'Mosterd'),
  ('green_pesto', 'Pesto', 'Pesto', 'Pesto', 'Pesto', 'Pesto'),
  ('honey', 'Honey', 'Honig', 'Miel', 'Miel', 'Honing'),
  ('jam', 'Jam', 'Marmelade/Konfitüre', 'Confiture', 'Mermelada', 'Jam'),
  (
    'peanut_butter',
    'Peanut butter',
    'Erdnussbutter',
    'Beurre de cacahuète',
    'Mantequilla de cacahuete',
    'Pindakaas'
  ),
  (
    'chocolate_hazelnut_spread',
    'Chocolate spread',
    'Nuss-Nougat-Creme',
    'Pâte à tartiner',
    'Crema de cacao',
    'Chocoladepasta'
  ),
  (
    'maple_syrup',
    'Maple syrup',
    'Ahornsirup',
    "Sirop d'érable",
    'Sirope de arce',
    'Ahornsiroop'
  ),
  (
    'baking_powder',
    'Baking powder',
    'Backpulver',
    'Levure chimique',
    'Levadura química',
    'Bakpoeder'
  ),
  ('yeast', 'Yeast', 'Hefe', 'Levure', 'Levadura', 'Gist'),
  (
    'vanilla_sugar',
    'Vanilla sugar',
    'Vanillezucker',
    'Sucre vanillé',
    'Azúcar vainillado',
    'Vanillesuiker'
  ),
  ('cinnamon', 'Cinnamon', 'Zimt', 'Cannelle', 'Canela', 'Kaneel'),
  ('oregano', 'Oregano', 'Oregano', 'Origan', 'Orégano', 'Oregano'),
  ('', 'Almonds', 'Mandeln', 'Amandes', 'Almendras', 'Amandelen'),
  ('', 'Walnuts', 'Walnüsse', 'Noix', 'Nueces', 'Walnoten'),
  ('', 'Peanuts', 'Erdnüsse', 'Cacahuètes', 'Cacahuetes', "Pinda's"),
  ('', 'Raisins', 'Rosinen', 'Raisins secs', 'Pasas', 'Rozijnen'),
  ('popcorn', 'Popcorn', 'Popcorn', 'Pop-corn', 'Palomitas', 'Popcorn'),
  (
    'gummy_bears',
    'Gummy bears',
    'Gummibärchen',
    'Bonbons',
    'Gominolas',
    'Snoep'
  ),
  ('ice_cream', 'Ice cream', 'Eis', 'Glace', 'Helado', 'IJs'),
  (
    'frozen_pizza',
    'Pizza/Frozen pizza',
    'Pizza/Tiefkühlpizza',
    'Pizza',
    'Pizza',
    'Pizza'
  ),
  (
    'frozen_french_fries',
    'Fries/French fries',
    'Pommes',
    'Frites',
    'Patatas congeladas',
    'Friet/Patat'
  ),
  (
    'frozen_berries',
    'Frozen berries',
    'Tiefkühlbeeren',
    'Fruits rouges surgelés',
    'Frutos rojos congelados',
    'Diepvriesfruit'
  ),
  (
    'apple_juice',
    'Apple juice',
    'Apfelsaft',
    'Jus de pomme',
    'Zumo de manzana',
    'Appelsap'
  ),
  ('cola', 'Cola/Coke', 'Cola', 'Coca/Cola', 'Cola', 'Cola'),
  ('lemonade', 'Lemonade', 'Limonade', 'Limonade', 'Limonada', 'Limonade'),
  ('diapers', 'Diapers/Nappies', 'Windeln', 'Couches', 'Pañales', 'Luiers'),
  (
    'wet_wipes',
    'Wet wipes',
    'Feuchttücher',
    'Lingettes',
    'Toallitas',
    'Vochtige doekjes'
  ),
  (
    'sanitary_pad',
    'Pads/Sanitary pads',
    'Binden',
    'Serviettes hygiéniques',
    'Compresas',
    'Maandverband'
  ),
  ('tampon', 'Tampons', 'Tampons', 'Tampons', 'Tampones', 'Tampons'),
  (
    'cat_food',
    'Cat food',
    'Katzenfutter',
    'Nourriture pour chat',
    'Comida para gatos',
    'Kattenvoer'
  ),
  (
    'dog_food',
    'Dog food',
    'Hundefutter',
    'Nourriture pour chien',
    'Comida para perros',
    'Hondenvoer'
  ),
  (
    'cat_litter',
    'Cat litter',
    'Katzenstreu',
    'Litière',
    'Arena para gatos',
    'Kattenbakvulling'
  ),
  ('sponge', 'Sponges', 'Schwämme', 'Éponges', 'Esponjas', 'Sponzen'),
  (
    'aluminum_foil',
    'Foil/Aluminium foil',
    'Alufolie',
    'Papier aluminium',
    'Papel de aluminio',
    'Aluminiumfolie'
  ),
  (
    'baking_paper',
    'Baking paper/Parchment paper',
    'Backpapier',
    'Papier cuisson',
    'Papel de horno',
    'Bakpapier'
  ),
  (
    'cling_film',
    'Cling film/Plastic wrap',
    'Frischhaltefolie',
    'Film alimentaire',
    'Film transparente',
    'Vershoudfolie'
  ),
  ('batteries', 'Batteries', 'Batterien', 'Piles', 'Pilas', 'Batterijen'),
  ('', 'Light bulbs', 'Glühbirnen', 'Ampoules', 'Bombillas', 'Lampen'),
  (
    'all_purpose_cleaner',
    'Cleaner/All-purpose cleaner',
    'Allzweckreiniger',
    'Nettoyant multi-usage',
    'Limpiador multiusos',
    'Allesreiniger'
  ),
  (
    'fabric_softener',
    'Fabric softener',
    'Weichspüler',
    'Adoucissant',
    'Suavizante',
    'Wasverzachter'
  ),
];
