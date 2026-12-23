import 'dart:math' as math;

import 'package:mitlist/services/scan/everyday_groceries.dart';

/// A year of made-up households that shop: what they truly run out of, and
/// the messy trail their shopping leaves in the app.
///
/// It is built on assumptions, not on data: how long a pack lasts
/// ([_paceDays], a couple's use, from everyday judgement), how much use
/// varies from day to day, how often a line is forgotten or never ticked. A
/// score here says how the app copes with *these* households. It can rank two
/// predictors and catch one that got worse; it cannot promise the same number
/// in a real kitchen. In particular nobody here changes what they buy because
/// of what the app offers, and nobody has a habit the tables below do not
/// describe.
///
/// The truth ([SimTrip.needed]) comes from the cupboard: each thing has a
/// stock that use draws down, and a thing is needed on a trip when it would
/// not last until the trip after. The app never sees any of it.
///
/// Everything follows from the seed.

/// Days a pack lasts a couple, by catalog id. Unlisted everyday words are only
/// ever bought on a whim.
const _paceDays = <String, double>{
  'milk': 5, 'bread': 4, 'eggs': 10, 'butter': 14, 'cheese': 9, //
  'banana': 6, 'apple': 8, 'tomato': 7, 'potato': 14, 'onion': 16,
  'coffee': 18, 'yogurt': 6, 'toilet_paper': 24, 'chicken_breast': 9,
  'pasta': 15, 'rice': 32, 'garlic': 24, 'carrot': 12, 'cucumber': 8,
  'bell_pepper': 9, 'mineral_water': 7, 'orange_juice': 8, 'lemon': 15,
  'head_lettuce': 8, 'ground_beef': 11, 'olive_oil': 48, 'sugar': 75,
  'flour': 55, 'salt': 160, 'pepper': 200, 'breakfast_cereal': 13,
  'muesli': 14, 'oatmeal': 20, 'avocado': 9, 'mushrooms': 11, 'ham': 8,
  'pork_bacon': 14, 'salmon': 14, 'tuna': 21, 'cream': 14,
  'potato_chips': 12, 'chocolate': 9, 'cookies': 12, 'tea': 40, 'beer': 10,
  'wine': 13, 'kitchen_roll': 28, 'dish_soap': 45, 'laundry_detergent': 42,
  'trash_bags': 38, 'dishwasher_tablets': 40, 'shampoo': 50,
  'toothpaste': 38,
};

/// What only sells in its season: first and last month, and its pace then.
const _seasonal = <String, (int, int, double)>{
  'strawberry': (5, 7, 6),
  'asparagus': (4, 6, 8),
  'watermelon': (6, 8, 9),
  'ice_cream': (5, 9, 10),
  'pumpkin': (9, 11, 13),
  'mandarin': (11, 1, 7),
};

const _seasonalNames = <String, List<String>>{
  'strawberry': ['Strawberries', 'Erdbeeren', 'Fraises', 'Fresas', 'Aardbeien'],
  'asparagus': ['Asparagus', 'Spargel', 'Asperges', 'Espárragos', 'Asperges'],
  'watermelon': [
    'Watermelon',
    'Wassermelone',
    'Pastèque',
    'Sandía',
    'Watermeloen'
  ],
  'ice_cream': ['Ice cream', 'Eis', 'Glace', 'Helado', 'IJs'],
  'pumpkin': ['Pumpkin', 'Kürbis', 'Citrouille', 'Calabaza', 'Pompoen'],
  'mandarin': [
    'Mandarins',
    'Mandarinen',
    'Mandarines',
    'Mandarinas',
    'Mandarijnen'
  ],
};

/// A baby's things, by catalog id, with a pack's days.
const _baby = <String, double>{'diapers': 8, 'baby_wipes': 11};
const _babyNames = <String, List<String>>{
  'diapers': ['Diapers', 'Windeln', 'Couches', 'Pañales', 'Luiers'],
  'baby_wipes': [
    'Baby wipes',
    'Feuchttücher',
    'Lingettes bébé',
    'Toallitas húmedas',
    'Billendoekjes'
  ],
};

/// Words no catalog knows, as families have them.
const _ownWords = ['Fassi', 'Omas Mischung', 'Zorbi'];

const _langs = ['en', 'de', 'fr', 'es', 'nl'];

/// Things that keep, so worth buying by the crate.
const _keeps = {
  'coffee', 'toilet_paper', 'pasta', 'rice', 'mineral_water', 'olive_oil', //
  'tuna', 'kitchen_roll', 'laundry_detergent', 'beer', 'wine', 'oatmeal',
  'trash_bags', 'dishwasher_tablets',
};

/// How a household shops and how carefully it keeps its list.
class SimProfile {
  const SimProfile(
    this.name, {
    required this.people,
    required this.lang,
    this.secondLang,
    required this.repertoire,
    this.mainDay,
    this.topUpChance = 0,
    this.gapDays = 7,
    this.gapSpread = 0.2,
    this.lists = 1,
    this.awayDays = const [],
    this.bulk = false,
    this.switchDay,
    this.babyDay,
    this.doubleBuy = 0.02,
    this.seasonalItems = 2,
    this.neverTicked = 0.05,
    this.tickedLate = 0.06,
    this.writesAmounts = 0.5,
    this.scansReceipts = 0,
    this.keepsRows = false,
    this.years = 1,
  });

  final String name;
  final int people;
  final String lang;

  /// Some lines are written in this one (a housemate's).
  final String? secondLang;

  /// How many things it buys again and again.
  final int repertoire;

  /// The weekday of the big shop (1 Monday); null shops when it shops, every
  /// [gapDays] or so.
  final int? mainDay;
  final double topUpChance;
  final double gapDays;
  final double gapSpread;
  final int lists;

  /// (first day, days) nobody is home.
  final List<(int, int)> awayDays;
  final bool bulk;

  /// The day it drops some things for others.
  final int? switchDay;
  final int? babyDay;

  /// How often two people buy the same thing around one trip.
  final double doubleBuy;
  final int seasonalItems;
  final double neverTicked, tickedLate, writesAmounts, scansReceipts;

  /// Unticks last week's lines instead of writing them again.
  final bool keepsRows;
  final int years;
}

const simProfiles = <SimProfile>[
  SimProfile('one person',
      people: 1, lang: 'en', repertoire: 18, gapDays: 5, gapSpread: 0.35),
  SimProfile('couple',
      people: 2,
      lang: 'de',
      repertoire: 28,
      mainDay: 6,
      topUpChance: 0.4,
      scansReceipts: 0.3),
  SimProfile('family',
      people: 4,
      lang: 'fr',
      repertoire: 40,
      mainDay: 6,
      topUpChance: 0.75,
      lists: 2,
      writesAmounts: 0.7,
      keepsRows: true),
  SimProfile('flat share of six',
      people: 6,
      lang: 'en',
      secondLang: 'de',
      repertoire: 34,
      gapDays: 2.6,
      gapSpread: 0.5,
      lists: 3,
      doubleBuy: 0.12,
      neverTicked: 0.12,
      tickedLate: 0.12),
  SimProfile('away for two weeks',
      people: 2,
      lang: 'nl',
      repertoire: 28,
      mainDay: 5,
      topUpChance: 0.3,
      awayDays: [(150, 15), (290, 14)]),
  SimProfile('seasonal cook',
      people: 2,
      lang: 'es',
      repertoire: 24,
      mainDay: 6,
      topUpChance: 0.5,
      seasonalItems: 6),
  SimProfile('bulk buyer',
      people: 3,
      lang: 'de',
      repertoire: 32,
      gapDays: 10,
      gapSpread: 0.25,
      bulk: true,
      writesAmounts: 0.8),
  SimProfile('changed habit',
      people: 2,
      lang: 'en',
      repertoire: 28,
      mainDay: 7,
      topUpChance: 0.4,
      switchDay: 170),
  SimProfile('new baby',
      people: 2,
      lang: 'fr',
      repertoire: 28,
      mainDay: 6,
      topUpChance: 0.5,
      babyDay: 130),
  SimProfile('two who both buy',
      people: 2,
      lang: 'nl',
      repertoire: 26,
      mainDay: 6,
      topUpChance: 0.6,
      lists: 2,
      doubleBuy: 0.25),
  SimProfile('irregular shopper',
      people: 1,
      lang: 'es',
      repertoire: 20,
      gapDays: 8,
      gapSpread: 0.8,
      neverTicked: 0.1,
      tickedLate: 0.15),
  SimProfile('receipt scanner',
      people: 3,
      lang: 'de',
      repertoire: 32,
      mainDay: 6,
      topUpChance: 0.4,
      scansReceipts: 0.95,
      neverTicked: 0.35),
];

/// One line written for a trip.
class SimLine {
  SimLine(this.item, this.name, this.amount, {required this.whim});
  final String item;

  /// As written; [renamedTo] when it was then corrected.
  final String name;
  String? renamedTo;

  /// Packs bought; [written] is what the line says (1 when left out).
  final double amount;
  double written = 1;

  /// Not something the household keeps in the house.
  final bool whim;
  int list = 0;
  bool ticked = true;

  /// Days after the trip it was ticked.
  int lateDays = 0;

  /// Ticked, unticked and ticked again.
  bool reticked = false;

  /// Ticked by mistake and undone (never bought).
  bool slip = false;
}

class SimTrip {
  SimTrip(this.day);
  final int day;

  /// What truly would not have lasted until the trip after this one.
  final needed = <String>{};
  final lines = <SimLine>[];
  bool receipt = false;
}

class SimHousehold {
  SimHousehold._(this.profile, this.seed, this.start, this.days);

  final SimProfile profile;
  final int seed;
  final DateTime start;
  final int days;
  final trips = <SimTrip>[];

  /// Things it stopped buying, with the day it did; and each regular's pace.
  final dropped = <String, int>{};
  final paces = <String, double>{};

  String get groupId => 'sim-${profile.name.replaceAll(' ', '-')}-$seed';

  factory SimHousehold.make(SimProfile profile, int seed) {
    final random = math.Random(seed * 7919 + profile.name.hashCode37);
    final days = 365 * profile.years;
    // Any time of the year may be the first day.
    final start = DateTime.utc(2025, 1, 1)
        .add(Duration(days: random.nextInt(365), hours: 0));
    final h = SimHousehold._(profile, seed, start, days);
    _Cupboard(h, random).live();
    return h;
  }
}

extension on String {
  /// String.hashCode differs between runs of different platforms; this one
  /// never does.
  int get hashCode37 => codeUnits.fold(17, (h, c) => (h * 37 + c) & 0x3fffffff);
}

/// The simulated truth: stocks, use and trips.
class _Cupboard {
  _Cupboard(this.h, this.r);
  final SimHousehold h;
  final math.Random r;
  SimProfile get p => h.profile;

  final stock = <String, double>{}; // packs left
  final from = <String, int>{}; // first day wanted
  final until = <String, int>{}; // last day wanted
  final drift = <String, double>{};
  final wording = <String, String>{};

  double normal() {
    final u = 1 - r.nextDouble();
    return math.sqrt(-2 * math.log(u)) * math.cos(2 * math.pi * r.nextDouble());
  }

  double spread(double sigma) => math.exp(sigma * normal() - sigma * sigma / 2);

  /// A day's use: mean 1, lumpy.
  double lump() => -math.log(1 - r.nextDouble()) * 0.7 + 0.3;

  String nameOf(String id, String lang) {
    final at = _langs.indexOf(lang);
    if (_seasonalNames[id] ?? _babyNames[id] case final names?) {
      return names[at];
    }
    for (final row in kEverydayGroceries) {
      if (row.$1 != id) continue;
      final words = [row.$2, row.$3, row.$4, row.$5, row.$6][at].split('/');
      return words[r.nextInt(words.length)];
    }
    return id; // one of its own words
  }

  /// The household's usual word, mostly.
  String write(String id) {
    if (p.secondLang case final other? when r.nextDouble() < 0.35) {
      return wording.putIfAbsent('$other:$id', () => nameOf(id, other));
    }
    return wording.putIfAbsent(id, () => nameOf(id, p.lang));
  }

  void live() {
    // The common things are likelier to be in the repertoire.
    final pool = _paceDays.keys.toList();
    final chosen = <String>[];
    while (chosen.length < p.repertoire && pool.isNotEmpty) {
      final at = (r.nextDouble() * r.nextDouble() * pool.length).floor();
      chosen.add(pool.removeAt(at));
    }
    // A bigger household uses more, though not in proportion.
    final use = math.pow(p.people / 2, 0.7).toDouble();
    for (final id in chosen) {
      h.paces[id] = _paceDays[id]! * spread(0.35) / use;
      from[id] = 0;
    }
    for (final id in _ownWords.take(1 + r.nextInt(2))) {
      h.paces[id] = 12 * spread(0.3) / use;
      from[id] = 0;
    }
    final seasons = _seasonal.keys.toList()..shuffle(r);
    for (final id in seasons.take(p.seasonalItems)) {
      h.paces[id] = _seasonal[id]!.$3 * spread(0.2) / use;
      from[id] = 0;
    }
    if (p.switchDay case final day?) {
      // Six things out, six in.
      final frequent = [
        for (final id in chosen)
          if (h.paces[id]! < 25) id,
      ]..shuffle(r);
      for (final id in frequent.take(6)) {
        until[id] = day;
        h.dropped[id] = day;
      }
      for (final id in (pool..shuffle(r)).take(6)) {
        h.paces[id] = _paceDays[id]! * spread(0.35) / use;
        from[id] = day;
      }
    }
    if (p.babyDay case final day?) {
      for (final e in _baby.entries) {
        h.paces[e.key] = e.value * spread(0.2);
        from[e.key] = day;
      }
      for (final id in ['wine', 'beer', 'salmon']) {
        if (h.paces.containsKey(id)) {
          until[id] = day - 60;
          h.dropped[id] = day - 60;
        }
      }
    }
    for (final id in h.paces.keys) {
      stock[id] = r.nextDouble();
      drift[id] = 1;
    }

    final tripDays = _tripDays();
    var next = 0;
    for (var day = 0; day < h.days; day++) {
      if (next < tripDays.length && tripDays[next] == day) {
        final after = next + 1 < tripDays.length ? tripDays[next + 1] : day + 7;
        _shop(day, after - day);
        next++;
      }
      _use(day);
    }
  }

  List<int> _tripDays() {
    final out = <int>[];
    if (p.mainDay case final main?) {
      for (var d = 0; d < h.days; d++) {
        final weekday = h.start.add(Duration(days: d)).weekday;
        // The big shop is sometimes a day off, rarely skipped.
        if (weekday == main && r.nextDouble() > 0.05) {
          out.add(d + (r.nextDouble() < 0.15 ? 1 : 0));
        } else if (weekday == (main + 2) % 7 + 1 &&
            r.nextDouble() < p.topUpChance) {
          out.add(d);
        }
      }
    } else {
      var at = 1.0 + r.nextInt(3);
      while (at < h.days) {
        out.add(at.floor());
        at += math.max(1, p.gapDays * spread(p.gapSpread));
      }
    }
    final days = out.toSet().where((d) => d < h.days && !_away(d)).toList()
      ..sort();
    return days;
  }

  bool _away(int day) =>
      p.awayDays.any((a) => day >= a.$1 && day < a.$1 + a.$2);

  bool _wanted(String id, int day) {
    if (day < from[id]! || day >= (until[id] ?? 1 << 30)) return false;
    if (_seasonal[id] case (final a, final b, _)?) {
      final month = h.start.add(Duration(days: day)).month;
      return a <= b ? month >= a && month <= b : month >= a || month <= b;
    }
    return true;
  }

  void _use(int day) {
    if (_away(day)) return;
    final guests = r.nextDouble() < 0.03 ? 2.0 : 1.0;
    for (final id in h.paces.keys) {
      if (!_wanted(id, day)) continue;
      // Appetites wander slowly around the usual.
      drift[id] = 1 + (drift[id]! - 1) * 0.97 + 0.05 * normal();
      stock[id] = math.max(
          0,
          stock[id]! -
              lump() * guests * drift[id]!.clamp(0.4, 1.9) / h.paces[id]!);
    }
  }

  void _shop(int day, int until) {
    final trip = SimTrip(day);
    // Nobody stocks up for the days they are gone.
    until = [
      for (var d = day; d < day + until; d++)
        if (!_away(d)) d,
    ].length;
    for (final id in h.paces.keys) {
      if (!_wanted(id, day)) continue;
      final lasts = stock[id]! * h.paces[id]!;
      final needed = lasts < until;
      if (needed) trip.needed.add(id);
      // Forgotten at the shelf now and then; bought early on an offer.
      final buys = needed
          ? r.nextDouble() > 0.06
          : lasts < until * 2.5 && r.nextDouble() < 0.05;
      if (!buys) continue;
      var packs = math.max(1, (until / h.paces[id]!).ceil()).toDouble();
      if (p.bulk && _keeps.contains(id) && r.nextDouble() < 0.5) {
        packs *= 3 + r.nextInt(3);
      }
      _write(trip, id, packs, whim: false);
      if (r.nextDouble() < p.doubleBuy) {
        // The other one bought it as well.
        _write(trip, id, 1, whim: false, list: 1);
      }
    }
    // On a whim: anything everyday, once.
    for (var n = 0; n < 4; n++) {
      if (r.nextDouble() > 0.45) continue;
      final row = kEverydayGroceries[r.nextInt(kEverydayGroceries.length)];
      if (row.$1.isEmpty || h.paces.containsKey(row.$1)) continue;
      _write(trip, row.$1, 1, whim: true);
    }
    trip.lines.shuffle(r);
    if (trip.lines.isEmpty) return;
    trip.receipt = r.nextDouble() < p.scansReceipts;
    h.trips.add(trip);
  }

  void _write(SimTrip trip, String id, double packs,
      {required bool whim, int? list}) {
    if (!whim) stock[id] = stock[id]! + packs;
    final line = SimLine(id, write(id), packs, whim: whim)
      ..list = list ?? (p.lists == 1 ? 0 : r.nextInt(p.lists));
    if (packs > 1 && r.nextDouble() < p.writesAmounts) line.written = packs;
    if (r.nextDouble() < p.neverTicked) {
      line.ticked = false;
    } else if (r.nextDouble() < p.tickedLate) {
      line.lateDays = 1 + r.nextInt(4);
    } else if (r.nextDouble() < 0.03) {
      line.reticked = true;
    }
    if (r.nextDouble() < 0.03) {
      // First written as something else, then put right.
      final other = kEverydayGroceries[r.nextInt(40)];
      trip.lines.add(SimLine(id, nameOf(other.$1, p.lang), packs, whim: whim)
        ..renamedTo = line.name
        ..list = line.list
        ..written = line.written
        ..ticked = line.ticked
        ..lateDays = line.lateDays);
      return;
    }
    trip.lines.add(line);
  }
}
