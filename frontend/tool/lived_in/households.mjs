// The households of tool/lived_in/live.mjs: who lives there and the words they
// use. Everything is made up. Days count from today: -425 is fourteen months
// ago. A person is [first name, language, day they moved in, day they left].

const de = {
  groceries: ['Milch 3,5 % die große Packung von Alnatura nicht die andere', 'Hafermilch', 'Butter', 'Eier', 'Vollkornbrot', 'Brötchen', 'Tomaten', 'Gurke', 'Paprika rot', 'Zwiebeln', 'Knoblauch', 'Kartoffeln festkochend', 'Karotten', 'Zucchini', 'Spinat TK', 'Brokkoli', 'Bananen', 'Äpfel', 'Zitronen', 'Avocado', 'Joghurt', 'Quark', 'Gouda am Stück', 'Parmesan', 'Feta', 'Mozzarella', 'Tofu', 'Hackfleisch', 'Hähnchenbrust', 'Lachs', 'Reis', 'Spaghetti', 'Penne', 'Linsen rot', 'Kichererbsen', 'Kidneybohnen', 'Tomaten passiert', 'Kokosmilch', 'Mehl', 'Zucker', 'Olivenöl', 'Sonnenblumenöl', 'Salz', 'Haferflocken', 'Müsli ohne Rosinen!!', 'Marmelade', 'Erdnussbutter', 'Kaffee ganze Bohne', 'Tee', 'Mineralwasser', 'Apfelsaft', 'Bier 🍺', 'Chips', 'Schokolade', 'Gummibärchen für Maxi', 'Toilettenpapier', 'Küchenrolle', 'Spülmittel', 'Spülmaschinentabs', 'Waschmittel', 'Müllbeutel 35 l', 'Zahnpasta', 'Duschgel', 'Schwämme', 'Backpapier', 'Alufolie', 'Batterien AA', 'Katzenstreu', 'Ingwer', 'Basilikum', 'Petersilie', 'Salat', 'Pilze', 'Lauch', 'Süßkartoffeln', 'Mais', 'Thunfisch', 'Senf', 'Ketchup', 'Sojasauce'],
  shops: ['Rewe', 'Edeka', 'Lidl', 'Aldi', 'dm', 'Getränkemarkt', 'Wochenmarkt', 'Rewe', 'Penny', 'Bäcker'],
  expenses: ['Klopapier', 'Pizza', 'Katzenfutter', 'Briefmarken', 'Glühbirnen', 'Kino', 'Taxi vom Bahnhof', 'Geburtstagsgeschenk Oma', 'Döner', 'Schlüssel nachmachen', 'Blumenerde', 'Grillkohle', 'Kaugummi', 'Handwerker Spüle', 'Bohrmaschine geliehen', 'Drogerie', 'Späti', 'Brettspiel', 'Duschvorhang', 'Pfanne', 'Kuchen für die Nachbarn', 'Spülmaschinensalz', 'Flohmarkt Regal', 'Eis'],
  notes: ['Paket für Jo liegt bei Frau Wischnewski im 2. Stock', 'Wer hat den Fahrradkellerschlüssel?', 'Heizungsableser kommt Dienstag zwischen 8 und 12, jemand muss da sein', 'WLAN neu: Gast-Netz heißt jetzt Donau2', 'Bitte das Fenster im Bad kippen, es schimmelt schon wieder in der Ecke über der Dusche', '🎂', 'Danke fürs Putzen!!', 'Restmüll geht jetzt immer donnerstags raus', 'Ich hab am Samstag Besuch, 6 Leute, wir kochen, ihr seid eingeladen', 'Vermieter anrufen wegen der Klingel', 'Wasser läuft beim Spülen nach, bitte Hahn ganz zudrehen', 'Suppe im Kühlschrank, bedient euch', 'Die Pflanze im Flur braucht nur alle 2 Wochen Wasser', 'Kellerabteil aufräumen im Frühling?', 'Neue Nachbarin heißt Aylin', 'Wer kommt mit zum Flohmarkt am Sonntag', 'Zählerstand Strom 48213', 'Katze war heute schon dran', 'Ab 22 Uhr leise bitte, ich hab Frühschicht', 'Der blaue Topf ist angebrannt, sorry'],
  recipes: ['Rote-Linsen-Suppe', 'Lasagne', 'Grünes Thai-Curry', 'Pfannkuchen', 'Shakshuka', 'Apfelkuchen vom Blech', 'Ramen mit Ei', 'Griechischer Salat', 'Pizza Margherita', 'Pilzrisotto', 'Sauerteigbrot', 'Tacos mit Bohnen', 'Brathähnchen', 'Kartoffelsuppe', 'Spaghetti Carbonara', 'Ofengemüse mit Feta', 'Chili sin Carne', 'Käsespätzle', 'Couscoussalat', 'Lachs aus dem Ofen', 'Bananenbrot', 'Gemüsequiche', 'Flammkuchen', 'Kürbissuppe', 'Falafel', 'Gnocchi mit Salbeibutter', 'Bibimbap', 'Tomatensuppe', 'Wraps', 'Milchreis', 'Zwiebelkuchen', 'Dal', 'Pad Thai', 'Kaiserschmarrn', 'Nudelauflauf mit allem, was weg muss (Brokkoli, Käsereste, Sahne)'],
  tags: ['schnell', 'vegetarisch', 'Ofen', 'Suppe', 'Gäste', 'Resteverwertung'],
  chores: ['Müll rausbringen', 'Bad putzen', 'Küche wischen', 'Staubsaugen', 'Altglas wegbringen', 'Treppenhaus', 'Pflanzen gießen', 'Kühlschrank ausmisten'],
  out: ['Bei Luigi', 'Döner'],
  step: ['Zwiebeln und Knoblauch fein hacken und in Öl 5 Minuten glasig dünsten.', 'Alles andere dazugeben, mit Wasser aufgießen und 20 Minuten köcheln lassen.', 'Abschmecken, mit Petersilie bestreuen und heiß servieren.'],
};

const en = {
  groceries: ['Milk', 'Oat milk', 'Eggs', 'Sourdough', 'Butter', 'Cherry tomatoes', 'Cucumber', 'Red onions', 'Garlic', 'Potatoes', 'Carrots', 'Spinach', 'Broccoli', 'Bananas', 'Apples', 'Lemons', 'Greek yoghurt', 'Cheddar', 'Parmesan', 'Chicken thighs', 'Salmon', 'Basmati rice', 'Spaghetti', 'Red lentils', 'Chickpeas', 'Chopped tomatoes', 'Coconut milk', 'Flour', 'Olive oil', 'Porridge oats', 'Peanut butter', 'Coffee', 'Teabags', 'Crisps', 'Dark chocolate', 'Toilet roll', 'Washing-up liquid', 'Dishwasher tablets', 'Bin bags', 'Toothpaste', 'Nappies size 4', 'Cat food', 'Mushrooms', 'Coriander', 'Wine for Friday 🍷', 'Hummus', 'Tortillas', 'Limes', 'Frozen peas', 'Fish fingers'],
  shops: ['Tesco', 'Lidl', 'Sainsbury’s', 'Boots', 'Greengrocer', 'Tesco', 'Bakery'],
  expenses: ['Takeaway', 'Cinema', 'Train to Leeds', 'Birthday present for Mum', 'Light bulbs', 'Vet', 'Haircut', 'Plant pots', 'Parking', 'Coffee', 'Chewing gum', 'Picture frames', 'Paint for the hall', 'Dentist'],
  notes: ['Boiler man Thursday 8 to 12', 'Mum’s train gets in at 14:20', 'We’re out of stamps', 'Spare key is with Grace next door', 'Dinner at Tom’s on Saturday, bring wine', 'Cancel the gym before the 30th!', '❤️', 'Library books due Friday', 'Meter reading: 04821', 'Don’t forget the parking permit'],
  recipes: ['Red lentil soup', 'Lasagne', 'Thai green curry', 'Pancakes', 'Shakshuka', 'Apple crumble', 'Miso ramen', 'Greek salad', 'Pizza', 'Mushroom risotto', 'Roast chicken', 'Fish tacos', 'Shepherd’s pie', 'Carbonara'],
  tags: ['quick', 'veggie', 'weekend', 'soup'],
  chores: ['Bins out', 'Clean the bathroom', 'Hoover', 'Change the sheets', 'Water the plants'],
  out: ['Pizza place', 'At Tom’s'],
  step: ['Chop the onions and garlic and soften them in oil for 5 minutes.', 'Add everything else, cover with water and simmer for 20 minutes.', 'Season and serve.'],
};

const nl = {
  groceries: ['Halfvolle melk', 'Havermelk', 'Eieren', 'Volkorenbrood', 'Roomboter', 'Tomaten', 'Komkommer', 'Uien', 'Knoflook', 'Aardappelen', 'Wortels', 'Spinazie', 'Broccoli', 'Bananen', 'Appels', 'Yoghurt', 'Oude kaas', 'Kipfilet', 'Rijst', 'Pasta', 'Linzen', 'Kikkererwten', 'Kokosmelk', 'Bloem', 'Olijfolie', 'Havermout', 'Pindakaas', 'Hagelslag', 'Koffiebonen', 'Thee', 'Bier', 'Chips', 'Wc-papier', 'Afwasmiddel', 'Vaatwastabletten', 'Vuilniszakken', 'Wasmiddel', 'Tandpasta', 'Champignons', 'Prei'],
  shops: ['Albert Heijn', 'Jumbo', 'Lidl', 'Markt', 'Kruidvat', 'Albert Heijn'],
  expenses: ['Lampen', 'Schoonmaakspullen', 'Borrel vrijdag', 'Stofzuigerzakken', 'Verf voor de gang', 'Koffie', 'Huisfeest', 'Sleutels bijmaken', 'Planten', 'Gereedschap'],
  notes: ['Huisvergadering dinsdag 20:00', 'Wie heeft de boormachine?', 'Wasmachine boven is stuk, monteur komt vrijdag', 'Fietsen graag in het rek', 'Nieuwe wifi-code hangt in de keuken', 'Vuilnis nu op woensdag', 'Zaterdag borrel op het dak 🎉', 'Post voor nr. 14 ligt op de trap', 'Niet met schoenen op zolder', 'Verwarming op 19 graden aub'],
  recipes: ['Linzensoep', 'Lasagne', 'Boerenkool met worst', 'Pannenkoeken', 'Nasi', 'Appeltaart', 'Ramen', 'Pizza', 'Risotto', 'Chili'],
  tags: ['snel', 'vegetarisch', 'veel mensen'],
  chores: ['Vuilnis buiten zetten', 'Wc begane grond', 'Wc boven', 'Keuken schoonmaken', 'Trap stofzuigen', 'Glas wegbrengen', 'Douche zolder'],
  out: ['Snackbar'],
  step: ['Snijd alles klein en fruit het 5 minuten in olie.', 'Voeg de rest toe en laat 20 minuten pruttelen.', 'Serveer warm.'],
};

export const households = [
  {
    key: 'flat', name: 'WG Donaustraße 14', words: de, currency: 'EUR', zone: 'Europe/Berlin', viewer: 'Lena',
    people: [['Lena', 'de', -425], ['Wolfgang-Maximilian von Hohenstein', 'de', -425], ['Tobias', 'de', -425, -160], ['Jo', 'de', -420], ['Priya', 'en', -150]],
    guest: -6, away: ['Jo', 3, 9],
    lists: [
      ['Einkauf', 'shopping', -425, { shop: 1 }],
      ['Drogerie', 'shopping', -400, { few: 5 }],
      ['Großeinkauf Metro fürs Sommerfest', 'shopping', -20, { long: 160 }],
      ['Umzug Tobias', 'todo', -175, { words: ['Kaution klären', 'Zimmer streichen', 'Schlüssel zurückgeben', 'Nachsendeauftrag', 'Schrank bleibt', 'Namensschild Klingel'], open: 3 }],
      ['Silvester 2025 🎆', 'shopping', -368, { few: 14, open: 0 }],
      ['Mängel für den Vermieter', 'todo', -300, { words: ['Klingel geht nicht', 'Fenster Küche zieht', 'Rollladen Zimmer Jo', 'Fuge Dusche', 'Haustür schließt nicht', 'Licht im Keller'], open: 5 }],
      ['Filme', 'todo', -390, { words: ['Paris, Texas', 'Toni Erdmann', 'Perfect Days', 'Aftersun', 'Das Leben der Anderen', 'Past Lives'], open: 4 }],
      ['Baumarkt', 'shopping', -210, { words: ['Dübel 8 mm', 'Silikon weiß', 'Dichtungsring Spüle', 'Pinsel', 'Farbe Alpinaweiß 10 l'], open: 4 }],
      ['IKEA', 'shopping', -280, { words: ['Regal KALLAX', 'Teelichter', 'Bettlaken 140x200', 'Lampe Flur'], open: 2 }],
      ['Packliste Kopenhagen', 'todo', -140, { words: ['Pässe', 'Ladekabel', 'Regenjacken', 'Sonnencreme', 'Zelt'], open: 1 }],
      ['Weihnachtsessen', 'shopping', -9, { few: 9 }],
      ['Geschenkideen Priya', 'todo', -60, { words: ['Kochbuch', 'Konzertkarten'], open: 2 }],
      ['Putzmittel', 'shopping', -330, { few: 4 }],
      ['Grillen Samstag', 'shopping', -190, { few: 12, open: 0, archive: -180 }],
      ['Ostern', 'shopping', -265, { few: 8, open: 0, archive: -260 }],
      ['Fasching', 'shopping', -310, { few: 6, open: 0, archive: -300 }],
      ['Notizen', 'todo', -250, {}],
    ],
    bills: [['Miete', 196000, 1], ['Strom', 12800, 3], ['Internet', 4499, 5], ['Netflix', 1799, 11], ['Rundfunkbeitrag', 1836, 15]],
    once: [[-161, 'Kaution zurück an Tobias', 65000], [-120, 'Heizungstausch, Anteil der ganzen WG laut Abrechnung', 1248000], [-41, 'Neue Waschmaschine Bosch Serie 6 inkl. Lieferung und Altgerät', 74900], [-3, 'Kaugummi', 79], [-1, 'Weihnachtsbaum', 4500]],
    abroad: [[-138, 'Fähre nach Rødby', 42000, 'DKK', 0.134], [-137, 'Smørrebrød Nyhavn', 118500, 'DKK', 0.134], [-136, 'Campingplatz Charlottenlund', 96000, 'DKK', 0.134], [-60, 'Hostel Prag', 384000, 'CZK', 0.0398]],
    unread: 90, notes: 40,
    feast: { title: 'Omas Sauerbraten mit Rotkohl, Klößen und Lebkuchensoße', lines: 38 },
  },
  {
    key: 'couple', name: 'Home', words: en, currency: 'GBP', zone: 'Europe/London', viewer: 'Nora',
    people: [['Nora', 'en', -425], ['Ed', 'en', -424]],
    lists: [
      ['Groceries', 'shopping', -425, { shop: 1 }],
      ['Things for the house', 'todo', -330, { words: ['Fix the tap', 'Hang the mirror', 'Paint the hall', 'Curtains for the bedroom'], open: 3 }],
      ['Holiday', 'todo', -200, { words: ['Passports', 'Travel insurance', 'Cat sitter'], open: 0 }],
      ['Books', 'todo', -120, { words: ['Piranesi', 'Small Things Like These', 'Trust'], open: 2 }],
    ],
    bills: [['Rent', 145000, 1], ['Council tax', 16800, 4], ['Broadband', 3200, 12]],
    once: [[-90, 'New sofa', 89900], [-7, 'Christmas tree', 5500]],
    abroad: [[-196, 'Hotel in Lisbon', 31200, 'EUR', 0.86]],
    unread: 4, notes: 6,
  },
  {
    key: 'family', name: 'Familie Yıldırım-Østergaard', words: de, currency: 'EUR', zone: 'Europe/Berlin', viewer: 'Selin',
    people: [['Selin', 'de', -425], ['Anders', 'de', -425], ['Mathilda', 'de', -380], ['Emil', 'de', -200], ['Oma Hildegard', 'de', -300]],
    lists: [
      ['Wocheneinkauf', 'shopping', -425, { shop: 1 }],
      ['Schulsachen', 'shopping', -115, { words: ['Hefte DIN A4 liniert', 'Zirkel', 'Turnbeutel', 'Patronen'], open: 1 }],
      ['Oma braucht', 'shopping', -290, { few: 6 }],
      ['Geburtstag Emil', 'todo', -30, { words: ['Kuchen bestellen', 'Einladungen', 'Schatzsuche vorbereiten', 'Luftballons'], open: 2 }],
      ['Reparaturen', 'todo', -350, { words: ['Dachrinne', 'Gartentor', 'Lampe Flur'], open: 2 }],
    ],
    bills: [['Kredit Haus', 128000, 1], ['Kita', 21000, 2], ['Strom', 18400, 5], ['Musikschule', 7800, 10]],
    once: [[-70, 'Winterreifen', 48000], [-10, 'Schulausflug', 3500]],
    abroad: [],
    unread: 14, notes: 9,
    second: 'Ferienhaus Rügen',
  },
  {
    key: 'house', name: 'Woongroep De Eendracht', words: nl, currency: 'EUR', zone: 'Europe/Amsterdam', viewer: 'Femke',
    people: [['Femke', 'nl', -425], ['Bram', 'nl', -425], ['Sanne', 'nl', -425], ['Youssef', 'nl', -425], ['Anouk', 'nl', -424], ['Daan', 'nl', -424], ['Fatima', 'nl', -423], ['Thijs', 'nl', -400], ['Lotte', 'nl', -390], ['Jean-Baptiste', 'fr', -310], ['Inés', 'es', -200], ['Pim', 'nl', -120]],
    sections: [['Begane grond', [0, 1, 2, 3]], ['Eerste verdieping', [4, 5, 6, 7]], ['Zolder', [8, 9, 10, 11]]],
    lists: [
      ['Gezamenlijke boodschappen', 'shopping', -425, { shop: 1 }],
      ['Begane grond', 'shopping', -400, { few: 7, section: 0 }],
      ['Verdieping 1', 'shopping', -400, { few: 5, section: 1 }],
      ['Zolder', 'shopping', -390, { few: 6, section: 2 }],
      ['Klussen', 'todo', -350, { words: ['Lamp trap', 'Kraan keuken lekt', 'Fietsenrek vastzetten', 'Dakgoot'], open: 3 }],
      ['Huisfeest', 'shopping', -45, { few: 18, open: 2 }],
    ],
    bills: [['Huur', 684000, 1], ['Energie', 74500, 6], ['Internet', 5995, 9], ['Schoonmaker', 18000, 14]],
    once: [[-52, 'Nieuwe wasdroger', 62900], [-5, 'Kerstborrel', 13450]],
    abroad: [],
    unread: 30, notes: 14,
  },
];
