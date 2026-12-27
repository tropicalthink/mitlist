import 'chore_catalog.dart';

/// A part of a home as a cleaning plan has it: what it is called, what is
/// cleaned there, and what else could be. Only what a new plan starts from;
/// what a household writes itself is its own.
class CleaningRoom {
  const CleaningRoom._(this.id, this._names, this._parts, this._more);

  final String id;

  /// In the order of [_languages]; the lists are [_words].
  final List<String> _names;
  final List<String> _parts;
  final List<String> _more;

  String nameIn(String lang) => _names[_at(lang)];

  /// What it has from the start, and what can be added with a press.
  List<String> partsIn(String lang) => _in(_parts, lang);
  List<String> moreIn(String lang) => _in(_more, lang);

  static List<String> _in(List<String> words, String lang) =>
      [for (final word in words) _words[word]![_at(lang)]];

  static int _at(String lang) {
    final at = _languages.indexOf(lang);
    return at < 0 ? 0 : at;
  }

  static CleaningRoom? byId(String? id) {
    for (final room in all) {
      if (room.id == id) return room;
    }
    return null;
  }

  /// The one a household means with [name], in any language ("Bad oben");
  /// null for one of its own ("Keller").
  static CleaningRoom? of(String name) {
    final text = _plain(name);
    if (text.isEmpty) return null;
    for (final room in all) {
      if (room._names.any((n) => _plain(n) == text)) return room;
    }
    final known = ChoreCatalog.roomOfZone(name);
    final words = text.split(RegExp(r'[^\p{L}\p{N}]+', unicode: true));
    bool says(Set<String> any) => words.any(any.contains);
    if (known == ChoreRoom.kitchen) return byId('kitchen');
    if (known == ChoreRoom.bathroom) return byId('bath');
    if (says(_toilet)) return byId('toilet');
    if (says(_stairs)) return byId('stairs');
    return byId(switch (known) {
      ChoreRoom.living => 'living',
      ChoreRoom.entrance => 'hall',
      ChoreRoom.outside => 'garden',
      _ => null,
    });
  }

  /// Where the chore called [name] says the same as an area of a plan,
  /// the best first: "Clean the kitchen", "Vacuum".
  static List<String> ofChore(String name) {
    final kind = ChoreCatalog.guess(name)?.kind?.id;
    final there = of(name)?.id;
    return switch (kind) {
      'kitchen' => [there ?? 'kitchen'],
      'bathroom' => [there ?? 'bath'],
      'living' => [there ?? 'living'],
      'hallway' => [there ?? 'hall'],
      'toilet' => ['toilet', 'bath'],
      'shower' => const ['bath'],
      'dust' when there == null || there == 'living' => const ['living'],
      // Of the whole home; of one room it is something else.
      'vacuum' || 'mop' || 'sweep' => [
          if (there == null) 'floors' else if (there == 'stairs') 'stairs',
        ],
      'lawn' || 'garden' => const ['garden'],
      null when there != null => [there],
      _ => const [],
    };
  }

  static String _plain(String text) => text.trim().toLowerCase();

  static const _toilet = {
    'toilet', 'toilette', 'toilettes', 'wc', 'loo', 'aseo', 'gästeklo', //
  };
  static const _stairs = {
    'stairs', 'staircase', 'stairwell', 'treppe', 'treppen', 'treppenhaus', //
    'escalier', 'escaliers', 'escalera', 'escaleras', 'trap', 'trappen',
    'trappenhuis',
  };

  static const _languages = ['en', 'de', 'fr', 'es', 'nl'];

  /// What most homes have, the most needed first.
  static const all = [
    CleaningRoom._(
      'kitchen',
      ['Kitchen', 'Küche', 'Cuisine', 'Cocina', 'Keuken'],
      ['worktops', 'stove', 'sink', 'bin'],
      ['fridge', 'oven', 'floor'],
    ),
    CleaningRoom._(
      'bath',
      ['Bathroom', 'Bad', 'Salle de bain', 'Baño', 'Badkamer'],
      ['basin', 'shower', 'toilet'],
      ['mirror', 'floor', 'towels'],
    ),
    CleaningRoom._(
      'floors',
      ['Floors', 'Böden', 'Sols', 'Suelos', 'Vloeren'],
      ['vac', 'mop'],
      ['rugs'],
    ),
    CleaningRoom._(
      'living',
      ['Living room', 'Wohnzimmer', 'Salon', 'Salón', 'Woonkamer'],
      ['tidy', 'dust'],
      ['cushions', 'plants', 'vac'],
    ),
    CleaningRoom._(
      'hall',
      ['Hallway', 'Flur', 'Couloir', 'Pasillo', 'Gang'],
      ['sweep', 'mirror'],
      ['shoes', 'mop'],
    ),
    CleaningRoom._(
      'toilet',
      ['Guest toilet', 'Gäste-WC', 'Toilettes', 'Aseo', 'Toilet'],
      ['toilet', 'basin'],
      ['floor', 'mirror'],
    ),
    CleaningRoom._(
      'stairs',
      ['Stairs', 'Treppenhaus', 'Escalier', 'Escalera', 'Trappenhuis'],
      ['sweep', 'mop'],
      ['rail'],
    ),
    CleaningRoom._(
      'garden',
      ['Garden', 'Garten', 'Jardin', 'Jardín', 'Tuin'],
      ['mow', 'weeds'],
      ['water'],
    ),
  ];

  static const _words = {
    'worktops': [
      'Worktops',
      'Arbeitsflächen',
      'Plan de travail',
      'Encimera',
      'Aanrecht'
    ],
    'stove': ['Stove', 'Herd', 'Plaques', 'Placa', 'Fornuis'],
    'sink': ['Sink', 'Spüle', 'Évier', 'Fregadero', 'Gootsteen'],
    'bin': ['Bin', 'Mülleimer', 'Poubelle', 'Cubo de basura', 'Prullenbak'],
    'fridge': ['Fridge', 'Kühlschrank', 'Frigo', 'Nevera', 'Koelkast'],
    'oven': ['Oven', 'Backofen', 'Four', 'Horno', 'Oven'],
    'floor': ['Floor', 'Boden', 'Sol', 'Suelo', 'Vloer'],
    'basin': ['Washbasin', 'Waschbecken', 'Lavabo', 'Lavabo', 'Wastafel'],
    'shower': ['Shower', 'Dusche', 'Douche', 'Ducha', 'Douche'],
    'toilet': ['Toilet', 'Toilette', 'Toilettes', 'Inodoro', 'Toilet'],
    'mirror': ['Mirror', 'Spiegel', 'Miroir', 'Espejo', 'Spiegel'],
    'towels': ['Towels', 'Handtücher', 'Serviettes', 'Toallas', 'Handdoeken'],
    'vac': ['Vacuum', 'Staubsaugen', 'Aspirateur', 'Aspirar', 'Stofzuigen'],
    'mop': ['Mop', 'Wischen', 'Serpillière', 'Fregar', 'Dweilen'],
    'rugs': ['Rugs', 'Teppiche', 'Tapis', 'Alfombras', 'Vloerkleden'],
    'tidy': ['Tidy up', 'Aufräumen', 'Ranger', 'Ordenar', 'Opruimen'],
    'dust': [
      'Dust',
      'Staub wischen',
      'Poussière',
      'Quitar el polvo',
      'Afstoffen'
    ],
    'cushions': ['Cushions', 'Kissen', 'Coussins', 'Cojines', 'Kussens'],
    'plants': ['Plants', 'Pflanzen', 'Plantes', 'Plantas', 'Planten'],
    'sweep': ['Sweep', 'Fegen', 'Balayer', 'Barrer', 'Vegen'],
    'shoes': ['Shoes', 'Schuhe', 'Chaussures', 'Zapatos', 'Schoenen'],
    'rail': ['Handrail', 'Geländer', 'Rampe', 'Barandilla', 'Leuning'],
    'mow': ['Mow', 'Rasen mähen', 'Tondre', 'Cortar el césped', 'Gras maaien'],
    'weeds': [
      'Weeds',
      'Unkraut',
      'Mauvaises herbes',
      'Malas hierbas',
      'Onkruid'
    ],
    'water': ['Water', 'Gießen', 'Arroser', 'Regar', 'Water geven'],
  };
}
