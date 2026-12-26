import 'chore_catalog.dart';

/// What the commonest chores are made of, offered while their subtasks are
/// written: the parts a room has, or the steps a job has, in their order.
/// Only an offer, so it stays short; what a household writes itself is its
/// own.
List<String> choreSubtaskIdeas(ChoreKind? kind, String lang) {
  final ideas = _ideas[kind?.id];
  if (ideas == null) return const [];
  return (ideas[lang] ?? ideas['en']!).split(', ');
}

/// The kinds there are ideas for (for tests).
Iterable<String> get choreKindsWithIdeas => _ideas.keys;

const _ideas = <String, Map<String, String>>{
  'bathroom': {
    'en': 'Sink, Toilet, Shower, Mirror, Floor',
    'de': 'Waschbecken, Toilette, Dusche, Spiegel, Boden',
    'nl': 'Wastafel, Toilet, Douche, Spiegel, Vloer',
    'fr': 'Lavabo, Toilettes, Douche, Miroir, Sol',
    'es': 'Lavabo, Inodoro, Ducha, Espejo, Suelo',
  },
  'kitchen': {
    'en': 'Worktops, Stove, Sink, Floor',
    'de': 'Arbeitsflächen, Herd, Spüle, Boden',
    'nl': 'Aanrecht, Fornuis, Gootsteen, Vloer',
    'fr': 'Plan de travail, Plaques, Évier, Sol',
    'es': 'Encimera, Placa, Fregadero, Suelo',
  },
  'living': {
    'en': 'Table, Sofa, Shelves, Floor',
    'de': 'Tisch, Sofa, Regale, Boden',
    'nl': 'Tafel, Bank, Planken, Vloer',
    'fr': 'Table, Canapé, Étagères, Sol',
    'es': 'Mesa, Sofá, Estanterías, Suelo',
  },
  'hallway': {
    'en': 'Floor, Shoes, Coats, Doormat',
    'de': 'Boden, Schuhe, Garderobe, Fußmatte',
    'nl': 'Vloer, Schoenen, Kapstok, Deurmat',
    'fr': 'Sol, Chaussures, Manteaux, Paillasson',
    'es': 'Suelo, Zapatos, Abrigos, Felpudo',
  },
  'vacuum': {
    'en': 'Living room, Bedrooms, Hallway, Stairs',
    'de': 'Wohnzimmer, Schlafzimmer, Flur, Treppe',
    'nl': 'Woonkamer, Slaapkamers, Gang, Trap',
    'fr': 'Salon, Chambres, Couloir, Escalier',
    'es': 'Salón, Dormitorios, Pasillo, Escaleras',
  },
  'mop': {
    'en': 'Kitchen, Bathroom, Hallway',
    'de': 'Küche, Bad, Flur',
    'nl': 'Keuken, Badkamer, Gang',
    'fr': 'Cuisine, Salle de bain, Couloir',
    'es': 'Cocina, Baño, Pasillo',
  },
  'sweep': {
    'en': 'Kitchen, Hallway, Stairs',
    'de': 'Küche, Flur, Treppe',
    'nl': 'Keuken, Gang, Trap',
    'fr': 'Cuisine, Couloir, Escalier',
    'es': 'Cocina, Pasillo, Escaleras',
  },
  'dust': {
    'en': 'Shelves, Furniture, Lamps, Skirting boards',
    'de': 'Regale, Möbel, Lampen, Fußleisten',
    'nl': 'Planken, Meubels, Lampen, Plinten',
    'fr': 'Étagères, Meubles, Lampes, Plinthes',
    'es': 'Estanterías, Muebles, Lámparas, Rodapiés',
  },
  'windows': {
    'en': 'Living room, Kitchen, Bedrooms, Frames',
    'de': 'Wohnzimmer, Küche, Schlafzimmer, Rahmen',
    'nl': 'Woonkamer, Keuken, Slaapkamers, Kozijnen',
    'fr': 'Salon, Cuisine, Chambres, Encadrements',
    'es': 'Salón, Cocina, Dormitorios, Marcos',
  },
  'tidy': {
    'en': 'Table, Sofa, Toys, Hallway',
    'de': 'Tisch, Sofa, Spielzeug, Flur',
    'nl': 'Tafel, Bank, Speelgoed, Gang',
    'fr': 'Table, Canapé, Jouets, Couloir',
    'es': 'Mesa, Sofá, Juguetes, Pasillo',
  },
  'dishes': {
    'en': 'Wash, Dry, Put away, Wipe the sink',
    'de': 'Spülen, Abtrocknen, Einräumen, Spüle auswischen',
    'nl': 'Afwassen, Afdrogen, Opruimen, Gootsteen schoonmaken',
    'fr': 'Laver, Essuyer, Ranger, Nettoyer l’évier',
    'es': 'Fregar, Secar, Guardar, Limpiar el fregadero',
  },
  'laundry': {
    'en': 'Wash, Hang up, Fold, Put away',
    'de': 'Waschen, Aufhängen, Zusammenlegen, Einräumen',
    'nl': 'Wassen, Ophangen, Opvouwen, Opruimen',
    'fr': 'Laver, Étendre, Plier, Ranger',
    'es': 'Lavar, Tender, Doblar, Guardar',
  },
  'sheets': {
    'en': 'Strip the beds, Wash, Make the beds',
    'de': 'Betten abziehen, Waschen, Betten beziehen',
    'nl': 'Bedden afhalen, Wassen, Bedden opmaken',
    'fr': 'Défaire les lits, Laver, Refaire les lits',
    'es': 'Quitar las sábanas, Lavar, Hacer las camas',
  },
  'bins': {
    'en':
        'Empty the small bins, Take the bins out, Put in new bags, Bring the bins back in',
    'de':
        'Kleine Eimer leeren, Tonnen rausstellen, Neue Beutel einsetzen, Tonnen wieder reinholen',
    'nl':
        'Kleine bakken legen, Containers buiten zetten, Nieuwe zakken erin, Containers weer binnenzetten',
    'fr':
        'Vider les petites poubelles, Sortir les poubelles, Mettre de nouveaux sacs, Rentrer les poubelles',
    'es':
        'Vaciar las papeleras, Sacar los cubos, Poner bolsas nuevas, Volver a meter los cubos',
  },
  'recycling': {
    'en': 'Paper, Glass, Plastic',
    'de': 'Papier, Glas, Plastik',
    'nl': 'Papier, Glas, Plastic',
    'fr': 'Papier, Verre, Plastique',
    'es': 'Papel, Vidrio, Plástico',
  },
  'fridge': {
    'en': 'Throw out old food, Shelves, Drawers, Door',
    'de': 'Altes aussortieren, Fächer, Schubladen, Tür',
    'nl': 'Oud eten weggooien, Planken, Lades, Deur',
    'fr': 'Jeter ce qui est périmé, Clayettes, Bacs, Porte',
    'es': 'Tirar lo caducado, Baldas, Cajones, Puerta',
  },
  'oven': {
    'en': 'Racks, Inside, Door',
    'de': 'Bleche, Innenraum, Tür',
    'nl': 'Roosters, Binnenkant, Deur',
    'fr': 'Grilles, Intérieur, Porte',
    'es': 'Rejillas, Interior, Puerta',
  },
  'shower': {
    'en': 'Tiles, Glass, Drain, Tap',
    'de': 'Fliesen, Duschwand, Abfluss, Armaturen',
    'nl': 'Tegels, Douchewand, Afvoer, Kraan',
    'fr': 'Carrelage, Paroi, Bonde, Robinet',
    'es': 'Azulejos, Mampara, Desagüe, Grifo',
  },
  'toilet': {
    'en': 'Bowl, Seat, Floor',
    'de': 'Schüssel, Brille, Boden',
    'nl': 'Pot, Bril, Vloer',
    'fr': 'Cuvette, Lunette, Sol',
    'es': 'Taza, Asiento, Suelo',
  },
  'plants': {
    'en': 'Living room, Kitchen, Balcony',
    'de': 'Wohnzimmer, Küche, Balkon',
    'nl': 'Woonkamer, Keuken, Balkon',
    'fr': 'Salon, Cuisine, Balcon',
    'es': 'Salón, Cocina, Balcón',
  },
  'garden': {
    'en': 'Weeds, Watering, Hedge, Leaves',
    'de': 'Unkraut, Gießen, Hecke, Laub',
    'nl': 'Onkruid, Water geven, Heg, Bladeren',
    'fr': 'Mauvaises herbes, Arrosage, Haie, Feuilles',
    'es': 'Malas hierbas, Riego, Seto, Hojas',
  },
  'pets': {
    'en': 'Food, Water, Walk',
    'de': 'Futter, Wasser, Gassi gehen',
    'nl': 'Eten, Water, Uitlaten',
    'fr': 'Gamelle, Eau, Promenade',
    'es': 'Comida, Agua, Paseo',
  },
  'car': {
    'en': 'Outside, Inside, Windows, Tyre pressure',
    'de': 'Außen, Innen, Scheiben, Reifendruck',
    'nl': 'Buitenkant, Binnenkant, Ruiten, Bandenspanning',
    'fr': 'Extérieur, Intérieur, Vitres, Pression des pneus',
    'es': 'Exterior, Interior, Cristales, Presión de las ruedas',
  },
};
