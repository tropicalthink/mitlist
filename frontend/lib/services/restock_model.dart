import 'dart:math' as math;

/// One time the household bought an item: the day and how much.
typedef Bought = ({DateTime at, double quantity, String unit});

/// What the numbers in [RestockModel] rest on. Tuned on simulated households
/// (test/intelligence), checked on others.
class RestockTuning {
  const RestockTuning({
    this.paceWeight = 0.25,
    this.memory = 6.6,
    this.spread = 0.77,
    this.spreadWeight = 2.6,
    this.quitAlpha = 0.6,
    this.quitBeta = 0.2,
    this.unseen = 0.19,
    this.amountPower = 0.8,
    this.leftover = 0.3,
    this.reach = 1.1,
    this.rest = 0.4,
    this.offerFrom = 0.5,
    this.nextFrom = 0.45,
  });

  /// How many gaps the household's and the shelf's pace count for.
  final double paceWeight;

  /// Gaps after which an old one counts half.
  final double memory;

  /// The usual spread of the gaps (of their logarithm), and how many gaps
  /// that guess counts for.
  final double spread, spreadWeight;

  /// How likely a thing just bought is not bought again: one in
  /// (alpha + beta) / alpha after the first time, less with every repeat.
  final double quitAlpha, quitBeta;

  /// Purchases nobody ticks.
  final double unseen;

  /// Twice the amount lasts 2^this as long.
  final double amountPower;

  /// How much of what was still in the house at the last purchase counts:
  /// bought again after half its usual time, the next lot lasts longer.
  final double leftover;

  /// How far ahead of today a shop buys, in usual gaps between shops.
  final double reach;

  /// The share of its usual time a thing is left alone for once it is bought.
  /// A weekly shop needs milk again next week, but nobody wants to be told so
  /// on the way home.
  final double rest;

  /// The chance from which a thing is offered as running low, and as a next
  /// line while a list is written. Higher is hardly more often right (on the
  /// simulated households 68% at 0.5, 69% at 0.6) and says nothing on a third
  /// of the shops.
  final double offerFrom, nextFrom;
}

/// How an item stands today.
class RestockOutlook {
  const RestockOutlook({
    required this.chance,
    required this.everyDays,
    required this.daysSince,
    required this.times,
    this.lastYear = false,
  });

  /// That the household wants it on its next shop.
  final double chance;

  /// How long what it bought last usually lasts, in days.
  final double everyDays;
  final int daysSince;

  /// How often it was bought, as far as the model looked.
  final int times;

  /// Offered because it was bought around this time last year.
  final bool lastYear;
}

/// When a household will want each thing it buys again.
///
/// Every item has a rhythm: the gaps between its purchases, read as a
/// log-normal whose middle and spread start from what is usual for its shelf
/// in this household and move to the item's own as gaps come in. Twice the
/// amount counts as nearly twice the gap, and a stretch in which the household
/// bought nothing at all (a holiday) does not count as time. Two questions
/// then make the chance: is it due by the next shop, given that it was not
/// bought until now; and does the household still buy it, which fades once it
/// is long overdue, faster for things bought once or twice.
///
/// Pure arithmetic over dates: no clock, no storage.
class RestockModel {
  RestockModel({
    required this.now,
    required Map<String, List<Bought>> history,
    Map<String, String> shelfOf = const {},
    DateTime? since,
    this.tuning = const RestockTuning(),
  }) {
    if (since != null) _since = _day(since);
    _readShops([
      for (final bought in history.values)
        for (final b in bought) b.at,
    ]);
    _readRhythms(history, shelfOf);
  }

  final DateTime now;
  final RestockTuning tuning;

  /// Usual days between two shops.
  double shopGap = 7;

  /// The first day anything is known of.
  double _since = 0;

  /// Times nothing at all was bought, beyond what is usual between shops.
  final _quiet = <({double from, double to})>[];

  final outlooks = <String, RestockOutlook>{};

  double _day(DateTime at) =>
      at.difference(now).inMicroseconds / Duration.microsecondsPerDay;

  void _readShops(Iterable<DateTime> times) {
    final perDay = <int, int>{};
    for (final at in times) {
      final day = _day(at).floor();
      if (day < _since) _since = day.toDouble();
      if (day >= -400) perDay[day] = (perDay[day] ?? 0) + 1;
    }
    if (perDay.length < 2) return;
    // A line ticked a day late is not another shop.
    final sizes = perDay.values.toList()..sort();
    final small = sizes[sizes.length ~/ 2] / 4;
    final days = [
      for (final e in perDay.entries)
        if (e.value >= small) e.key,
    ]..sort();
    if (days.length < 2) return;
    final gaps = [
      for (var i = 1; i < days.length; i++) (days[i] - days[i - 1]).toDouble(),
    ];
    final recent = gaps.length > 16 ? gaps.sublist(gaps.length - 16) : gaps;
    shopGap = _middle(recent).clamp(1, 21).toDouble();
    final sorted = [...gaps]..sort();
    final long =
        sorted[(sorted.length * 0.85).floor().clamp(0, sorted.length - 1)];
    final usual = math.max(shopGap, long);
    final limit = math.max(9.0, usual * 1.8);
    for (var i = 1; i < days.length; i++) {
      if (gaps[i - 1] > limit) {
        _quiet.add((from: days[i - 1] + usual, to: days[i].toDouble()));
      }
    }
    if (-days.last > limit) _quiet.add((from: days.last + usual, to: 0));
  }

  /// Days from [a] to [b] the household was around.
  double _lived(double a, double b) {
    var days = b - a;
    for (final q in _quiet) {
      final from = math.max(a, q.from), to = math.min(b, q.to);
      if (to > from) days -= to - from;
    }
    return math.max(days, 0.5);
  }

  void _readRhythms(
      Map<String, List<Bought>> history, Map<String, String> shelfOf) {
    final rhythms = <String, _Rhythm>{};
    for (final e in history.entries) {
      final rhythm = _Rhythm.read(this, e.value);
      if (rhythm != null) rhythms[e.key] = rhythm;
    }
    // What is usual: per shelf in this household, leaning on the household
    // and, while that is thin, on what such things usually do.
    final perShelf = <String, List<double>>{};
    for (final e in rhythms.entries) {
      if (e.value.logGaps.length < 2) continue;
      (perShelf[shelfOf[e.key] ?? ''] ??= []).add(e.value.ownMiddle);
    }
    double usualFor(String shelf) {
      final known = math.log(_shelfDays[shelf] ?? 18);
      final own = perShelf[shelf] ?? const <double>[];
      final sum = own.fold<double>(0, (a, b) => a + b);
      return (known * 2 + sum) / (2 + own.length);
    }

    for (final e in rhythms.entries) {
      outlooks[e.key] = e.value.outlook(this, usualFor(shelfOf[e.key] ?? ''));
    }
  }

  static double _middle(List<double> values) {
    final sorted = [...values]..sort();
    final m = sorted.length ~/ 2;
    return sorted.length.isOdd ? sorted[m] : (sorted[m - 1] + sorted[m]) / 2;
  }

  /// Days things on a catalog shelf usually last.
  static const _shelfDays = <String, double>{
    'bakery': 6, 'produce': 9, 'dairy': 9, 'baby': 9, 'meat': 11, //
    'fish': 14, 'beverages': 11, 'snacks': 12, 'pet': 14, 'frozen': 18,
    'pantry': 25, 'spreads': 25, 'international': 28, 'household': 35,
    'personal care': 42, 'health': 45, 'flowers': 21,
  };

  /// The share of a normal curve below [z].
  static double _below(double z) {
    // Abramowitz and Stegun 26.2.17: right to 7e-8.
    final t = 1 / (1 + 0.2316419 * z.abs());
    final tail = 0.3989422804 *
        math.exp(-z * z / 2) *
        t *
        (0.319381530 +
            t *
                (-0.356563782 +
                    t * (1.781477937 + t * (-1.821255978 + t * 1.330274429))));
    return z >= 0 ? 1 - tail : tail;
  }
}

class _Rhythm {
  _Rhythm(this.days, this.sizes, this.logGaps, this.weights, this.lastYear);

  /// When it was bought, oldest first, in days before now (negative), and
  /// each time's amount against the usual one.
  final List<double> days, sizes;

  /// The gaps for a usual amount, as logarithms, newest counting most.
  final List<double> logGaps, weights;

  /// Came back into the house around this time last year, after months
  /// without it.
  final bool lastYear;

  static _Rhythm? read(RestockModel model, List<Bought> bought) {
    if (bought.isEmpty) return null;
    final sorted = [...bought]..sort((a, b) => a.at.compareTo(b.at));
    final unit = sorted.last.unit;
    final amounts = [
      for (final b in sorted)
        if (b.unit == unit && b.quantity > 0) b.quantity,
    ];
    final usual = amounts.isEmpty ? 1.0 : RestockModel._middle(amounts);
    final days = <double>[], sizes = <double>[];
    var around = 0, justBefore = 0;
    for (final b in sorted) {
      final day = model._day(b.at);
      if (day > 0.5) continue; // another phone's clock
      if (day > -365 - 14 && day < -365 + 28) around++;
      if (day > -365 - 90 && day <= -365 - 14) justBefore++;
      final size = b.unit == unit && b.quantity > 0 ? b.quantity / usual : 1.0;
      if (days.isNotEmpty && day - days.last < 1.3) {
        // Two people, two lists, one restock.
        sizes.last = math.max(sizes.last, size);
        continue;
      }
      days.add(day);
      sizes.add(size);
    }
    if (days.isEmpty) return null;
    final keep = math.max(0, days.length - 14);
    final logGaps = <double>[], weights = <double>[];
    for (var i = keep; i + 1 < days.length; i++) {
      final lived = model._lived(days[i], days[i + 1]);
      // A gap of months is the season between, not a rhythm.
      if (lived > 120) continue;
      logGaps.add(math.log(lived / _lasts(model, sizes[i])));
      weights.add(math
          .pow(0.5, (days.length - 2 - i) / model.tuning.memory)
          .toDouble());
    }
    return _Rhythm(days, sizes, logGaps, weights,
        around >= 2 && justBefore == 0 && model._since < -365 - 90);
  }

  static double _lasts(RestockModel model, double size) =>
      math.pow(size.clamp(0.5, 6), model.tuning.amountPower).toDouble();

  double get ownMiddle => RestockModel._middle(logGaps);

  RestockOutlook outlook(RestockModel model, double usual) {
    final t = model.tuning;
    // One forgotten tick makes a double gap: pulled in before it counts.
    final middle = logGaps.isEmpty ? usual : ownMiddle;
    var weight = t.paceWeight, sum = t.paceWeight * usual;
    for (final (i, gap) in logGaps.indexed) {
      sum += weights[i] * gap.clamp(middle - 0.7, middle + 0.7);
      weight += weights[i];
    }
    final mean = sum / weight;
    var off = t.spreadWeight * t.spread * t.spread;
    var seen = t.spreadWeight;
    for (final (i, gap) in logGaps.indexed) {
      final d = (gap - mean).clamp(-1.0, 1.0);
      off += weights[i] * d * d;
      seen += weights[i];
    }
    final spread = math.sqrt(off / seen * (1 + 1 / weight));

    // What the last purchase found still in the house.
    final unit = math.exp(mean);
    var left = 0.0;
    for (var i = math.max(0, days.length - 6); i + 1 < days.length; i++) {
      left = (left +
              unit * _lasts(model, sizes[i]) -
              model._lived(days[i], days[i + 1]))
          .clamp(0, unit);
    }
    final pace = unit * _lasts(model, sizes.last) + t.leftover * left;
    final since = model._lived(days.last, 0);
    double before(double day) => day <= 0
        ? 0
        : RestockModel._below((math.log(day) - math.log(pace)) / spread);

    // Not bought until now; bought by the next shop?
    final reach = model.shopGap * t.reach;
    final open = 1 - before(since - reach);
    final due = open < 1e-6 ? 1.0 : (before(since + reach) - (1 - open)) / open;

    // Still bought at all? Silence says no, unless a purchase went unseen.
    final passed = before(since);
    final silent = 1 - passed + t.unseen * passed * (1 - before(since / 2));
    final quit = t.quitAlpha / (t.quitAlpha + t.quitBeta + days.length - 1);
    final still = (1 - quit) * silent / ((1 - quit) * silent + quit);

    final chance = since < t.rest * pace ? 0.0 : due * still;
    // Back in season: bought again and again this time last year, and not
    // since.
    final season = lastYear && -days.last > 90;
    return RestockOutlook(
      chance: season ? math.max(chance, 0.65) : chance,
      everyDays: pace,
      daysSince: math.max(0, (-days.last).floor()),
      times: days.length,
      lastYear: season && chance < 0.65,
    );
  }
}
