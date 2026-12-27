/// What the app can work out from a chore's name, on the device: its room,
/// how often it usually comes round, an icon, its rough effort and the
/// supplies it uses up. One table, five languages; nothing leaves the phone.
///
/// A guess only prefills what the person has not chosen yet and is shown as
/// a suggestion, so a wrong one costs a tap to change. A change is kept per
/// household ([ChoreGuessMemory]) and wins over the table next time.
library;

enum ChoreRoom {
  kitchen,
  bathroom,
  living,
  bedroom,
  laundry,
  outside,
  entrance,
  pets,
  general,
}

/// How often a chore comes round: the API's frequency and interval.
class ChoreCadence {
  final String frequency;
  final int interval;
  const ChoreCadence(this.frequency, [this.interval = 1]);

  static const daily = ChoreCadence('daily');
  static const weekly = ChoreCadence('weekly');
  static const fortnightly = ChoreCadence('weekly', 2);
  static const monthly = ChoreCadence('monthly');

  @override
  bool operator ==(Object other) =>
      other is ChoreCadence &&
      other.frequency == frequency &&
      other.interval == interval;

  @override
  int get hashCode => Object.hash(frequency, interval);

  @override
  String toString() => '$frequency:$interval';
}

/// One kind of chore the app recognises.
class ChoreKind {
  final String id;
  final ChoreRoom room;
  final ChoreCadence cadence;

  /// An [AppIcons] name.
  final String icon;

  /// 1 quick, 2 a proper job, 3 a big one.
  final int effort;

  /// Words that name it, in any of the app's languages, lower case.
  /// Up to four letters a word must be the whole word (or its plural);
  /// longer ones also match inside a compound ("Küchenboden").
  final List<String> words;

  /// The chore's name per language, used by the starter set.
  final Map<String, String> names;

  /// What it uses up, per language: offered as supplies, never added unasked.
  final Map<String, List<String>> supplies;

  /// A whole room's clean ("Clean the kitchen"): recognised only when no
  /// more specific chore is named.
  final bool roomClean;

  const ChoreKind({
    required this.id,
    required this.room,
    required this.cadence,
    required this.icon,
    required this.effort,
    required this.words,
    this.names = const {},
    this.supplies = const {},
    this.roomClean = false,
  });

  String nameIn(String lang) => names[lang] ?? names['en'] ?? id;

  List<String> suppliesIn(String lang) =>
      supplies[lang] ?? supplies['en'] ?? const [];
}

/// What [ChoreCatalog.guess] worked out from a name. [kind] is null when
/// only a room word was recognised.
class ChoreGuess {
  final ChoreKind? kind;
  final ChoreRoom room;

  /// True when the name itself says the room ("Vacuum bedroom").
  final bool roomNamed;

  const ChoreGuess({this.kind, required this.room, this.roomNamed = false});

  ChoreCadence? get cadence => kind?.cadence;
  String get icon => kind?.icon ?? ChoreCatalog.roomIcon(room);
}

class ChoreCatalog {
  const ChoreCatalog._();

  static const languages = ['en', 'de', 'nl', 'fr', 'es'];

  static String roomIcon(ChoreRoom room) => switch (room) {
        ChoreRoom.kitchen => 'roomKitchen',
        ChoreRoom.bathroom => 'roomBathroom',
        ChoreRoom.living => 'roomLiving',
        ChoreRoom.bedroom => 'roomBedroom',
        ChoreRoom.laundry => 'choreLaundry',
        ChoreRoom.outside => 'roomOutside',
        ChoreRoom.entrance => 'roomEntrance',
        ChoreRoom.pets => 'chorePets',
        ChoreRoom.general => 'roomGeneral',
      };

  /// A room's name per language: what the starter set files chores under,
  /// and how a household's own zone is read back as a room.
  static const roomNames = <ChoreRoom, Map<String, String>>{
    ChoreRoom.kitchen: {
      'en': 'Kitchen',
      'de': 'Küche',
      'nl': 'Keuken',
      'fr': 'Cuisine',
      'es': 'Cocina',
    },
    ChoreRoom.bathroom: {
      'en': 'Bathroom',
      'de': 'Bad',
      'nl': 'Badkamer',
      'fr': 'Salle de bain',
      'es': 'Baño',
    },
    ChoreRoom.living: {
      'en': 'Living room',
      'de': 'Wohnzimmer',
      'nl': 'Woonkamer',
      'fr': 'Salon',
      'es': 'Salón',
    },
    ChoreRoom.bedroom: {
      'en': 'Bedrooms',
      'de': 'Schlafzimmer',
      'nl': 'Slaapkamers',
      'fr': 'Chambres',
      'es': 'Dormitorios',
    },
    ChoreRoom.laundry: {
      'en': 'Laundry',
      'de': 'Wäsche',
      'nl': 'Was',
      'fr': 'Linge',
      'es': 'Colada',
    },
    ChoreRoom.outside: {
      'en': 'Outside',
      'de': 'Draußen',
      'nl': 'Buiten',
      'fr': 'Extérieur',
      'es': 'Exterior',
    },
    ChoreRoom.entrance: {
      'en': 'Hallway',
      'de': 'Flur',
      'nl': 'Gang',
      'fr': 'Entrée',
      'es': 'Entrada',
    },
    ChoreRoom.pets: {
      'en': 'Pets',
      'de': 'Haustiere',
      'nl': 'Huisdieren',
      'fr': 'Animaux',
      'es': 'Mascotas',
    },
  };

  static String? roomName(ChoreRoom room, String lang) =>
      roomNames[room]?[lang] ?? roomNames[room]?['en'];

  /// Words that place a chore in a room, whatever the chore is.
  static const roomWords = <ChoreRoom, List<String>>{
    // Before the kitchen, whose name some of them end in.
    ChoreRoom.laundry: [
      'laundry room',
      'utility room',
      'waschküche',
      'waschraum',
      'wasruimte',
      'washok',
      'bijkeuken',
      'buanderie',
      'lavadero',
      'lavandería',
    ],
    ChoreRoom.kitchen: ['kitchen', 'küche', 'keuken', 'cuisine', 'cocina'],
    ChoreRoom.bathroom: [
      'bathroom',
      'badezimmer',
      'bad',
      'badkamer',
      'salle de bain',
      'salle de bains',
      'baño',
      'aseo',
    ],
    ChoreRoom.living: [
      'living room',
      'lounge',
      'wohnzimmer',
      'woonkamer',
      'salon',
      'salón',
      'sala de estar',
    ],
    ChoreRoom.bedroom: [
      'bedroom',
      'schlafzimmer',
      'kinderzimmer',
      'slaapkamer',
      'chambre',
      'dormitorio',
      'habitación',
    ],
    ChoreRoom.outside: [
      'garden',
      'yard',
      'balcony',
      'patio',
      'garten',
      'balkon',
      'terrasse',
      'tuin',
      'terras',
      'jardin',
      'jardín',
      'balcon',
      'balcón',
      'terraza',
    ],
    ChoreRoom.entrance: [
      'hallway',
      'hall',
      'stairs',
      'staircase',
      'flur',
      'treppe',
      'treppenhaus',
      'gang',
      'hal',
      'trap',
      'entrée',
      'escalier',
      'pasillo',
      'escalera',
    ],
  };

  /// More specific kinds first: equal matches go to the earlier one.
  static const kinds = <ChoreKind>[
    ChoreKind(
      id: 'dishwasher',
      room: ChoreRoom.kitchen,
      cadence: ChoreCadence.daily,
      icon: 'choreDishes',
      effort: 1,
      words: [
        'dishwasher',
        'spülmaschine',
        'geschirrspüler',
        'vaatwasser',
        'vaatwas',
        'lave-vaisselle',
        'lavavajillas',
      ],
      names: {
        'en': 'Empty the dishwasher',
        'de': 'Spülmaschine ausräumen',
        'nl': 'Vaatwasser uitruimen',
        'fr': 'Vider le lave-vaisselle',
        'es': 'Vaciar el lavavajillas',
      },
      supplies: {
        'en': ['Dishwasher tablets'],
        'de': ['Spülmaschinentabs'],
        'nl': ['Vaatwastabletten'],
        'fr': ['Tablettes lave-vaisselle'],
        'es': ['Pastillas lavavajillas'],
      },
    ),
    ChoreKind(
      id: 'dishes',
      room: ChoreRoom.kitchen,
      cadence: ChoreCadence.daily,
      icon: 'choreDishes',
      effort: 2,
      words: [
        'dishes',
        'washing up',
        'wash up',
        'abwasch',
        'abwaschen',
        'geschirr',
        'abspülen',
        'afwas',
        'afwassen',
        'vaisselle',
        'platos',
        'vajilla',
        'loza',
      ],
      names: {
        'en': 'Do the dishes',
        'de': 'Abwasch',
        'nl': 'Afwassen',
        'fr': 'Faire la vaisselle',
        'es': 'Fregar los platos',
      },
      supplies: {
        'en': ['Washing-up liquid'],
        'de': ['Spülmittel'],
        'nl': ['Afwasmiddel'],
        'fr': ['Liquide vaisselle'],
        'es': ['Lavavajillas a mano'],
      },
    ),
    ChoreKind(
      id: 'recycling',
      room: ChoreRoom.kitchen,
      cadence: ChoreCadence.weekly,
      icon: 'choreRecycling',
      effort: 1,
      words: [
        'recycling',
        'recycle',
        'altpapier',
        'altglas',
        'gelber sack',
        'gelbe tonne',
        'pfand',
        'oud papier',
        'glasbak',
        'recyclage',
        'tri',
        'reciclaje',
        'reciclar',
      ],
      names: {
        'en': 'Recycling out',
        'de': 'Altpapier und Gelber Sack',
        'nl': 'Oud papier en plastic wegbrengen',
        'fr': 'Sortir le tri',
        'es': 'Sacar el reciclaje',
      },
    ),
    ChoreKind(
      id: 'bins',
      room: ChoreRoom.kitchen,
      cadence: ChoreCadence.weekly,
      icon: 'choreBins',
      effort: 1,
      words: [
        'bin',
        'bins',
        'trash',
        'garbage',
        'rubbish',
        'müll',
        'abfall',
        'mülltonne',
        'mülleimer',
        'biomüll',
        'restmüll',
        'hausmüll',
        'biotonne',
        'tonne',
        'compost',
        'kompost',
        'wheelie',
        'gft',
        'vuilnis',
        'afval',
        'kliko',
        'poubelle',
        'poubelles',
        'ordures',
        'basura',
      ],
      names: {
        'en': 'Take out the bins',
        'de': 'Müll rausbringen',
        'nl': 'Vuilnis buiten zetten',
        'fr': 'Sortir les poubelles',
        'es': 'Sacar la basura',
      },
      supplies: {
        'en': ['Bin bags'],
        'de': ['Müllbeutel'],
        'nl': ['Vuilniszakken'],
        'fr': ['Sacs poubelle'],
        'es': ['Bolsas de basura'],
      },
    ),
    ChoreKind(
      id: 'oven',
      room: ChoreRoom.kitchen,
      cadence: ChoreCadence.monthly,
      icon: 'choreOven',
      effort: 3,
      words: [
        'oven',
        'stove',
        'hob',
        'backofen',
        'ofen',
        'herd',
        'kookplaat',
        'fornuis',
        'four',
        'plaques',
        'horno',
        'vitro',
        'vitrocerámica',
      ],
      names: {
        'en': 'Clean the oven',
        'de': 'Backofen putzen',
        'nl': 'Oven schoonmaken',
        'fr': 'Nettoyer le four',
        'es': 'Limpiar el horno',
      },
      supplies: {
        'en': ['Oven cleaner'],
        'de': ['Backofenreiniger'],
        'nl': ['Ovenreiniger'],
        'fr': ['Nettoyant four'],
        'es': ['Limpiahornos'],
      },
    ),
    ChoreKind(
      id: 'fridge',
      room: ChoreRoom.kitchen,
      cadence: ChoreCadence.monthly,
      icon: 'choreFridge',
      effort: 2,
      words: [
        'fridge',
        'refrigerator',
        'freezer',
        'kühlschrank',
        'gefrierschrank',
        'tiefkühler',
        'koelkast',
        'vriezer',
        'frigo',
        'réfrigérateur',
        'congélateur',
        'nevera',
        'frigorífico',
        'congelador',
      ],
      names: {
        'en': 'Clean out the fridge',
        'de': 'Kühlschrank ausräumen',
        'nl': 'Koelkast schoonmaken',
        'fr': 'Nettoyer le frigo',
        'es': 'Limpiar la nevera',
      },
    ),
    ChoreKind(
      id: 'microwave',
      room: ChoreRoom.kitchen,
      cadence: ChoreCadence.weekly,
      icon: 'choreMicrowave',
      effort: 1,
      words: [
        'microwave',
        'mikrowelle',
        'magnetron',
        'micro-ondes',
        'microondes',
        'microondas',
      ],
    ),
    ChoreKind(
      id: 'descale',
      room: ChoreRoom.kitchen,
      cadence: ChoreCadence.monthly,
      icon: 'choreCoffee',
      effort: 1,
      words: [
        'descale',
        'kettle',
        'coffee machine',
        'entkalken',
        'wasserkocher',
        'kaffeemaschine',
        'ontkalken',
        'waterkoker',
        'koffiezetapparaat',
        'détartrer',
        'bouilloire',
        'cafetière',
        'descalcificar',
        'hervidor',
        'cafetera',
      ],
      supplies: {
        'en': ['Descaler'],
        'de': ['Entkalker'],
        'nl': ['Ontkalker'],
        'fr': ['Détartrant'],
        'es': ['Descalcificador'],
      },
    ),
    ChoreKind(
      id: 'counters',
      room: ChoreRoom.kitchen,
      cadence: ChoreCadence.daily,
      icon: 'choreCounter',
      effort: 1,
      words: [
        'counter',
        'counters',
        'worktop',
        'worktops',
        'countertop',
        'arbeitsfläche',
        'arbeitsflächen',
        'anrichte',
        'aanrecht',
        'plan de travail',
        'encimera',
      ],
    ),
    ChoreKind(
      id: 'toilet',
      room: ChoreRoom.bathroom,
      cadence: ChoreCadence.weekly,
      icon: 'choreToilet',
      effort: 2,
      words: [
        'toilet',
        'toilets',
        'loo',
        'wc',
        'klo',
        'toilette',
        'toiletten',
        'toilettes',
        'váter',
        'inodoro',
      ],
      names: {
        'en': 'Clean the toilet',
        'de': 'Klo putzen',
        'nl': 'Wc schoonmaken',
        'fr': 'Nettoyer les toilettes',
        'es': 'Limpiar el váter',
      },
      supplies: {
        'en': ['Toilet cleaner'],
        'de': ['WC-Reiniger'],
        'nl': ['Wc-reiniger'],
        'fr': ['Nettoyant WC'],
        'es': ['Limpiador de WC'],
      },
    ),
    ChoreKind(
      id: 'shower',
      room: ChoreRoom.bathroom,
      cadence: ChoreCadence.weekly,
      icon: 'choreShower',
      effort: 2,
      words: [
        'shower',
        'bathtub',
        'bath tub',
        'tub',
        'dusche',
        'badewanne',
        'douche',
        'ligbad',
        'baignoire',
        'ducha',
        'bañera',
      ],
    ),
    ChoreKind(
      id: 'towels',
      room: ChoreRoom.bathroom,
      cadence: ChoreCadence.weekly,
      icon: 'choreTowels',
      effort: 1,
      words: [
        'towel',
        'towels',
        'handtuch',
        'handtücher',
        'handdoek',
        'handdoeken',
        'serviettes',
        'toalla',
        'toallas',
      ],
      names: {
        'en': 'Change the towels',
        'de': 'Handtücher wechseln',
        'nl': 'Handdoeken verschonen',
        'fr': 'Changer les serviettes',
        'es': 'Cambiar las toallas',
      },
    ),
    ChoreKind(
      id: 'sheets',
      room: ChoreRoom.bedroom,
      cadence: ChoreCadence.fortnightly,
      icon: 'choreBed',
      effort: 2,
      words: [
        'sheets',
        'bedding',
        'bed linen',
        'change the bed',
        'bettwäsche',
        'bett beziehen',
        'betten beziehen',
        'beddengoed',
        'bedden verschonen',
        'bed verschonen',
        'bed opmaken',
        'draps',
        'sábanas',
      ],
      names: {
        'en': 'Change the bed sheets',
        'de': 'Bettwäsche wechseln',
        'nl': 'Bedden verschonen',
        'fr': 'Changer les draps',
        'es': 'Cambiar las sábanas',
      },
    ),
    ChoreKind(
      id: 'ironing',
      room: ChoreRoom.laundry,
      cadence: ChoreCadence.weekly,
      icon: 'choreIron',
      effort: 2,
      words: [
        'iron',
        'ironing',
        'bügeln',
        'strijken',
        'repasser',
        'repassage',
        'planchar',
      ],
    ),
    ChoreKind(
      id: 'car',
      room: ChoreRoom.outside,
      cadence: ChoreCadence.monthly,
      icon: 'choreCar',
      effort: 2,
      words: ['car', 'auto', 'voiture', 'coche'],
    ),
    ChoreKind(
      id: 'laundry',
      room: ChoreRoom.laundry,
      cadence: ChoreCadence.weekly,
      icon: 'choreLaundry',
      effort: 2,
      words: [
        'laundry',
        'washing',
        'wash clothes',
        'a wash',
        'the wash',
        'wash on',
        'wash load',
        'tumble dry',
        'dryer',
        'trockner',
        'buntwäsche',
        'droger',
        'machine à laver',
        'lancer une machine',
        'sèche-linge',
        'poner una lavadora',
        'secadora',
        'wäsche',
        'waschmaschine',
        'was',
        'wasmachine',
        'lessive',
        'linge',
        'colada',
        'lavadora',
        'ropa',
      ],
      names: {
        'en': 'Laundry',
        'de': 'Wäsche waschen',
        'nl': 'Was doen',
        'fr': 'Faire la lessive',
        'es': 'Poner la lavadora',
      },
      supplies: {
        'en': ['Laundry detergent'],
        'de': ['Waschmittel'],
        'nl': ['Wasmiddel'],
        'fr': ['Lessive'],
        'es': ['Detergente'],
      },
    ),
    ChoreKind(
      id: 'vacuum',
      room: ChoreRoom.living,
      cadence: ChoreCadence.weekly,
      icon: 'choreVacuum',
      effort: 2,
      words: [
        'vacuum',
        'vacuuming',
        'hoover',
        'hoovering',
        'staubsaugen',
        'saugen',
        'stofzuigen',
        'aspirateur',
        'aspiradora',
        'aspirar',
      ],
      names: {
        'en': 'Vacuum',
        'de': 'Staubsaugen',
        'nl': 'Stofzuigen',
        'fr': 'Passer l’aspirateur',
        'es': 'Pasar la aspiradora',
      },
    ),
    ChoreKind(
      id: 'mop',
      room: ChoreRoom.living,
      cadence: ChoreCadence.weekly,
      icon: 'choreMop',
      effort: 2,
      words: [
        'mop',
        'mopping',
        'floor',
        'floors',
        'boden',
        'böden',
        'nass wischen',
        'dweilen',
        'vloer',
        'vloeren',
        'sol',
        'serpillière',
        'suelo',
        'fregona',
      ],
      names: {
        'en': 'Mop the floors',
        'de': 'Boden wischen',
        'nl': 'Dweilen',
        'fr': 'Laver le sol',
        'es': 'Fregar el suelo',
      },
      supplies: {
        'en': ['Floor cleaner'],
        'de': ['Bodenreiniger'],
        'nl': ['Vloerreiniger'],
        'fr': ['Nettoyant sol'],
        'es': ['Friegasuelos'],
      },
    ),
    ChoreKind(
      id: 'sweep',
      room: ChoreRoom.living,
      cadence: ChoreCadence.weekly,
      icon: 'choreSweep',
      effort: 1,
      words: [
        'sweep',
        'fegen',
        'kehren',
        'vegen',
        'balayer',
        'barrer',
      ],
    ),
    ChoreKind(
      id: 'dust',
      room: ChoreRoom.living,
      cadence: ChoreCadence.weekly,
      icon: 'choreDust',
      effort: 1,
      words: [
        'dust',
        'dusting',
        'staub',
        'abstauben',
        'stof afnemen',
        'afstoffen',
        'poussière',
        'polvo',
      ],
      names: {
        'en': 'Dust',
        'de': 'Staub wischen',
        'nl': 'Afstoffen',
        'fr': 'Faire la poussière',
        'es': 'Quitar el polvo',
      },
    ),
    ChoreKind(
      id: 'windows',
      room: ChoreRoom.living,
      cadence: ChoreCadence.monthly,
      icon: 'choreWindow',
      effort: 3,
      words: [
        'window',
        'windows',
        'fenster',
        'raam',
        'ramen',
        'vitres',
        'fenêtres',
        'ventanas',
        'cristales',
      ],
      names: {
        'en': 'Clean the windows',
        'de': 'Fenster putzen',
        'nl': 'Ramen lappen',
        'fr': 'Faire les vitres',
        'es': 'Limpiar las ventanas',
      },
      supplies: {
        'en': ['Glass cleaner'],
        'de': ['Glasreiniger'],
        'nl': ['Glasreiniger'],
        'fr': ['Nettoyant vitres'],
        'es': ['Limpiacristales'],
      },
    ),
    ChoreKind(
      id: 'tidy',
      room: ChoreRoom.living,
      cadence: ChoreCadence.weekly,
      icon: 'choreTidy',
      effort: 1,
      words: [
        'tidy',
        'declutter',
        'aufräumen',
        'opruimen',
        'ranger',
        'rangement',
        'recoger',
        'ordenar',
      ],
    ),
    ChoreKind(
      id: 'plants',
      room: ChoreRoom.living,
      cadence: ChoreCadence.weekly,
      icon: 'chorePlants',
      effort: 1,
      words: [
        'plant',
        'plants',
        'pflanzen',
        'blumen gießen',
        'planten',
        'plantes',
        'arroser',
        'plantas',
        'regar',
      ],
      names: {
        'en': 'Water the plants',
        'de': 'Pflanzen gießen',
        'nl': 'Planten water geven',
        'fr': 'Arroser les plantes',
        'es': 'Regar las plantas',
      },
    ),
    ChoreKind(
      id: 'lawn',
      room: ChoreRoom.outside,
      cadence: ChoreCadence.fortnightly,
      icon: 'choreLawn',
      effort: 3,
      words: [
        'lawn',
        'mow',
        'mowing',
        'grass',
        'rasen',
        'mähen',
        'gras',
        'maaien',
        'pelouse',
        'tondre',
        'gazon',
        'césped',
      ],
      names: {
        'en': 'Mow the lawn',
        'de': 'Rasen mähen',
        'nl': 'Gras maaien',
        'fr': 'Tondre la pelouse',
        'es': 'Cortar el césped',
      },
    ),
    ChoreKind(
      id: 'garden',
      room: ChoreRoom.outside,
      cadence: ChoreCadence.monthly,
      icon: 'choreGarden',
      effort: 3,
      words: [
        'weed',
        'weeds',
        'weeding',
        'unkraut',
        'jäten',
        'onkruid',
        'wieden',
        'désherber',
        'mauvaises herbes',
        'malas hierbas',
        'garden',
        'garten',
        'tuin',
        'jardin',
        'jardín',
      ],
      names: {
        'en': 'Weed the garden',
        'de': 'Unkraut jäten',
        'nl': 'Tuin wieden',
        'fr': 'Désherber le jardin',
        'es': 'Quitar las malas hierbas',
      },
    ),
    ChoreKind(
      id: 'litter',
      room: ChoreRoom.pets,
      cadence: ChoreCadence.daily,
      icon: 'chorePets',
      effort: 1,
      words: [
        'litter',
        'katzenklo',
        'katzenstreu',
        'kattenbak',
        'litière',
        'arenero',
        'arena del gato',
      ],
      names: {
        'en': 'Clean the litter box',
        'de': 'Katzenklo sauber machen',
        'nl': 'Kattenbak verschonen',
        'fr': 'Changer la litière',
        'es': 'Limpiar el arenero',
      },
      supplies: {
        'en': ['Cat litter'],
        'de': ['Katzenstreu'],
        'nl': ['Kattenbakvulling'],
        'fr': ['Litière'],
        'es': ['Arena para gatos'],
      },
    ),
    ChoreKind(
      id: 'pets',
      room: ChoreRoom.pets,
      cadence: ChoreCadence.daily,
      icon: 'chorePets',
      effort: 1,
      words: [
        'cat',
        'cats',
        'dog',
        'dogs',
        'pet',
        'pets',
        'katze',
        'hund',
        'gassi',
        'füttern',
        'kat',
        'hond',
        'uitlaten',
        'voeren',
        'chat',
        'chien',
        'nourrir',
        'animaux',
        'gato',
        'perro',
        'mascota',
      ],
      names: {
        'en': 'Feed the pets',
        'de': 'Haustiere füttern',
        'nl': 'Huisdieren voeren',
        'fr': 'Nourrir les animaux',
        'es': 'Dar de comer a las mascotas',
      },
    ),
    ChoreKind(
      id: 'groceries',
      room: ChoreRoom.general,
      cadence: ChoreCadence.weekly,
      icon: 'choreShopping',
      effort: 2,
      words: [
        'groceries',
        'grocery',
        'food shop',
        'food shopping',
        'einkaufen',
        'einkauf',
        'wocheneinkauf',
        'boodschappen',
        'courses',
        'la compra',
      ],
    ),
    // Whole-room cleans: only when nothing more specific is named.
    ChoreKind(
      id: 'kitchen',
      room: ChoreRoom.kitchen,
      cadence: ChoreCadence.weekly,
      icon: 'roomKitchen',
      effort: 2,
      roomClean: true,
      words: ['kitchen', 'küche', 'keuken', 'cuisine', 'cocina'],
      names: {
        'en': 'Clean the kitchen',
        'de': 'Küche putzen',
        'nl': 'Keuken schoonmaken',
        'fr': 'Nettoyer la cuisine',
        'es': 'Limpiar la cocina',
      },
      supplies: {
        'en': ['All-purpose cleaner'],
        'de': ['Allzweckreiniger'],
        'nl': ['Allesreiniger'],
        'fr': ['Nettoyant multi-usage'],
        'es': ['Limpiador multiusos'],
      },
    ),
    ChoreKind(
      id: 'bathroom',
      room: ChoreRoom.bathroom,
      cadence: ChoreCadence.weekly,
      icon: 'roomBathroom',
      effort: 3,
      roomClean: true,
      words: [
        'bathroom',
        'badezimmer',
        'bad',
        'badkamer',
        'salle de bain',
        'salle de bains',
        'baño',
        'aseo',
      ],
      names: {
        'en': 'Clean the bathroom',
        'de': 'Bad putzen',
        'nl': 'Badkamer schoonmaken',
        'fr': 'Nettoyer la salle de bain',
        'es': 'Limpiar el baño',
      },
      supplies: {
        'en': ['Bathroom cleaner'],
        'de': ['Badreiniger'],
        'nl': ['Badkamerreiniger'],
        'fr': ['Nettoyant salle de bain'],
        'es': ['Limpiador de baño'],
      },
    ),
    ChoreKind(
      id: 'living',
      room: ChoreRoom.living,
      cadence: ChoreCadence.weekly,
      icon: 'roomLiving',
      effort: 2,
      roomClean: true,
      words: [
        'living room',
        'lounge',
        'wohnzimmer',
        'woonkamer',
        'salon',
        'salón',
        'sala de estar',
      ],
    ),
    ChoreKind(
      id: 'hallway',
      room: ChoreRoom.entrance,
      cadence: ChoreCadence.weekly,
      icon: 'roomEntrance',
      effort: 1,
      roomClean: true,
      words: [
        'hallway',
        'stairs',
        'staircase',
        'flur',
        'treppe',
        'treppenhaus',
        'gang',
        'trap',
        'entrée',
        'escalier',
        'pasillo',
        'escalera',
        'entrada',
      ],
      names: {
        'en': 'Clean the hallway',
        'de': 'Flur putzen',
        'nl': 'Gang schoonmaken',
        'fr': 'Nettoyer l’entrée',
        'es': 'Limpiar la entrada',
      },
    ),
  ];

  static ChoreKind? kindById(String id) {
    for (final k in kinds) {
      if (k.id == id) return k;
    }
    return null;
  }

  /// What the name says, or null when the table recognises nothing in it.
  static ChoreGuess? guess(String name) {
    final text = _fold(name);
    if (text.isEmpty) return null;
    final tokens = text.split(' ');

    ChoreKind? best;
    var bestLength = 0;
    ChoreKind? roomClean;
    for (final kind in kinds) {
      for (final word in kind.words) {
        if (!kind.roomClean && word.length <= bestLength) continue;
        if (!_matches(text, tokens, word)) continue;
        if (kind.roomClean) {
          roomClean ??= kind;
        } else {
          best = kind;
          bestLength = word.length;
        }
      }
    }

    ChoreRoom? named;
    var namedLength = 0;
    for (final entry in roomWords.entries) {
      for (final word in entry.value) {
        if (word.length > namedLength && _matches(text, tokens, word)) {
          named = entry.key;
          namedLength = word.length;
        }
      }
    }

    final kind = best ?? roomClean;
    if (kind == null && named == null) return null;
    return ChoreGuess(
      kind: kind,
      room: named ?? kind!.room,
      roomNamed: named != null,
    );
  }

  /// The icon for a chore: what its name says, else what its [zone] says,
  /// else null (no made-up icon for a chore the table cannot read).
  static String? iconFor(String name, {String? zone}) {
    final guessed = guess(name);
    if (guessed != null) return guessed.icon;
    final room = zone == null ? null : roomOfZone(zone);
    return room == null ? null : roomIcon(room);
  }

  /// The room a household's own zone name stands for, in any language.
  static ChoreRoom? roomOfZone(String zone) {
    final text = _fold(zone);
    if (text.isEmpty) return null;
    for (final entry in roomNames.entries) {
      for (final name in entry.value.values) {
        if (_fold(name) == text) return entry.key;
      }
    }
    final tokens = text.split(' ');
    for (final entry in roomWords.entries) {
      for (final word in entry.value) {
        if (_matches(text, tokens, word)) return entry.key;
      }
    }
    return null;
  }

  /// The household zone that is [room], if it has one.
  static String? zoneFor(ChoreRoom room, Iterable<String> zones) {
    for (final zone in zones) {
      if (roomOfZone(zone) == room) return zone;
    }
    return null;
  }

  static bool _matches(String text, List<String> tokens, String word) {
    if (word.contains(' ') || word.contains('-')) {
      final at = text.indexOf(word);
      if (at < 0) return false;
      return at == 0 || text[at - 1] == ' ';
    }
    for (final token in tokens) {
      if (word.length <= 4) {
        if (token == word || token == '${word}s' || token == '${word}en') {
          return true;
        }
      } else if (token.contains(word)) {
        return true;
      }
    }
    return false;
  }

  static final _separators = RegExp(r'[^\p{L}\p{N}\-]+', unicode: true);

  /// Lower case, apostrophes and punctuation to single spaces.
  static String fold(String s) => _fold(s);

  static String _fold(String s) => s
      .toLowerCase()
      .replaceAll('’', ' ')
      .replaceAll("'", ' ')
      .replaceAll(_separators, ' ')
      .trim();
}
