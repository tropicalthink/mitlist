import 'dart:math' as math;
import 'dart:typed_data';

/// Reads a line of a list from what the pen left and from what people write
/// on lists, both at once.
///
/// The reader model answers with a probability for every character at every
/// step across the line. Taking the likeliest one each time and looking for a
/// similar product afterwards loses the word whenever two letters go wrong.
/// Here a beam search walks the steps and scores every beginning by the
/// picture *and* by a prior: the household's own words, then the names of
/// things to buy, then a letter model as the way out for a word nobody has
/// written before. Amounts and units have a small grammar of their own.
///
/// Plain Dart: a phone's isolate and the browser's worker run the same code.

/// What the decoder weighs against the picture. Tuned on the tune lists of
/// test/fixtures/scan_bar (tool/scan_bar/lists.dart).
class DecoderWeights {
  const DecoderWeights({
    this.picture = 1.0,
    this.unknown = 0.04,
    this.letter = 1.0,
    this.length = 2,
    this.strange = 0.3,
    this.apart = 0.6,
    this.floor = 1e-4,
    this.tail = -5.0,
    this.goOn = -1.0,
    this.words = 0.15,
    this.looks = 1,
    this.beam = 200,
  });

  /// How much the picture counts against the prior. Under 1: the model is
  /// surer of its letters than it is right.
  final double picture;

  /// Share of words that no name covers.
  final double unknown;

  /// How much the letter model counts for a new word.
  final double letter;

  /// What every letter and digit gets back. The picture's own score already knows what writing looks like, so
  /// without it the prior would leave out every letter that is a little faint.
  final double length;

  /// How much of a new word's letters may be anything at all: names nobody
  /// has heard of are spelt like nothing on the list.
  final double strange;

  /// From how wide a gap, in line heights, two things side by side are two
  /// entries rather than one.
  final double apart;

  /// The least probability any letter keeps at any step.
  final double floor;

  /// What an ending costs after a name in full ("Tomaten" + "s").
  final double tail;

  /// What another word costs after one.
  final double goOn;

  /// The share of single words among all names ([NameTree.words]).
  final double words;

  /// Whether an unsure line's second looks count: 1, or 0 for the first alone.
  final double looks;
  final int beam;

  DecoderWeights copyWith(Map<String, double> v) => DecoderWeights(
        picture: v['picture'] ?? picture,
        unknown: v['unknown'] ?? unknown,
        letter: v['letter'] ?? letter,
        length: v['length'] ?? length,
        strange: v['strange'] ?? strange,
        apart: v['apart'] ?? apart,
        floor: v['floor'] ?? floor,
        tail: v['tail'] ?? tail,
        goOn: v['goOn'] ?? goOn,
        words: v['words'] ?? words,
        looks: v['looks'] ?? looks,
        beam: v['beam']?.round() ?? beam,
      );
}

/// Letters without case and accents: what a hand leaves out first. Index 0 is
/// the reader's "nothing here".
class Symbols {
  Symbols._();

  static const String all =
      "\x00 abcdefghijklmnopqrstuvwxyzßœæø0123456789.,-/+&'()%:;*!?€=\"\$#";
  static final Map<String, int> _index = {
    for (var i = 1; i < all.length; i++) all[i]: i,
  };
  static int get count => all.length + 2;

  /// Anything else that is printed: arrows, brackets, fractions.
  static int get other => all.length;

  /// Never printed: one entry ends and the next begins in the same row.
  static int get split => all.length + 1;
  static final int space = _index[' ']!;
  static final int hyphen = _index['-']!;

  static const Map<String, String> _plain = {
    'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', 'ā': 'a', //
    'ą': 'a', 'ç': 'c', 'ć': 'c', 'č': 'c', 'ď': 'd', 'è': 'e', 'é': 'e',
    'ê': 'e', 'ë': 'e', 'ē': 'e', 'ę': 'e', 'ě': 'e', 'ğ': 'g', 'ì': 'i',
    'í': 'i', 'î': 'i', 'ï': 'i', 'ī': 'i', 'ı': 'i', 'ł': 'l', 'ñ': 'n',
    'ń': 'n', 'ň': 'n', 'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o',
    'ō': 'o', 'ő': 'o', 'ř': 'r', 'ś': 's', 'š': 's', 'ş': 's', 'ť': 't',
    'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ū': 'u', 'ů': 'u', 'ű': 'u',
    'ý': 'y', 'ÿ': 'y', 'ź': 'z', 'ż': 'z', 'ž': 'z', '×': 'x', '•': '*',
    '·': '*', '‐': '-', '‑': '-', '–': '-', '—': '-', '’': "'", '‘': "'",
    '´': "'", '\x60': "'", '“': '"', '”': '"', '„': '"', '\xa0': ' ',
  };

  static int of(String character) {
    final lower = character.toLowerCase();
    return _index[_plain[lower] ?? lower] ?? other;
  }

  static List<int> fold(String text) => [
        for (final rune in text.trim().runes) of(String.fromCharCode(rune)),
      ];

  /// A letter or a digit, not a mark or a space.
  static bool isWritten(int s) => s > space && s <= _index['9']!;

  static bool isDigit(int s) {
    final c = s < all.length ? all.codeUnitAt(s) : 0;
    return c >= 0x30 && c <= 0x39;
  }

  static String char(int s) => s < all.length ? all[s] : '\u{FFFD}';
}

/// What the reader saw on one line: for each step the log-probability of each
/// of [Symbols], and which character (with its case and accent) it was.
class LineEvidence {
  LineEvidence(this.steps, this.scores, this.classes);

  final int steps;
  final Float32List scores;
  final Uint16List classes;

  double at(int step, int symbol) => scores[step * Symbols.count + symbol];
  int classAt(int step, int symbol) => classes[step * Symbols.count + symbol];

  /// From the reader's answer: one row of probabilities per step.
  factory LineEvidence.fromRows(
    List<List<double>> rows,
    Int32List symbolOfClass,
  ) {
    final width = Symbols.count;
    final scores = Float32List(rows.length * width);
    final classes = Uint16List(rows.length * width);
    final best = Float64List(width);
    for (var t = 0; t < rows.length; t++) {
      final row = rows[t];
      best.fillRange(0, width, 0);
      var sum = 0.0;
      for (var c = 0; c < row.length && c < symbolOfClass.length; c++) {
        final s = symbolOfClass[c];
        final p = math.max(0.0, row[c]);
        sum += p;
        scores[t * width + s] += p;
        if (p > best[s]) {
          best[s] = p;
          classes[t * width + s] = c;
        }
      }
      final scale = sum > 0 ? 1 / sum : 1.0;
      for (var s = 0; s < width; s++) {
        final i = t * width + s;
        scores[i] = math.log(math.max(1e-12, scores[i] * scale));
      }
    }
    return LineEvidence(rows.length, scores, classes);
  }

  /// Which symbol each class of the model stands for.
  static Int32List symbolsOf(List<String> characters) {
    final out = Int32List(characters.length + 2);
    for (var i = 0; i < characters.length; i++) {
      out[i + 1] = Symbols.of(characters[i]);
    }
    out[characters.length + 1] = Symbols.space;
    return out;
  }
}

/// Names in a letter tree, each node knowing the likeliest name below it.
class NameTree {
  /// From names and how likely each is (WordList.weights).
  ///
  /// [words] are what other names are made of, [wordShare] of all there is ("lawn",
  /// "pakje"): a line of them reads as well as they are likely, but is no name.
  NameTree(Map<String, double> names,
      {Map<String, double> words = const {}, double wordShare = 0.3}) {
    final merged = <String, (String, double)>{};
    var total = 0.0;
    for (final MapEntry(key: name, value: weight) in names.entries) {
      final text = name.trim();
      if (text.isEmpty || weight <= 0) continue;
      final key = String.fromCharCodes(Symbols.fold(text));
      total += weight;
      merged.update(key, (old) => (old.$1, old.$2 + weight),
          ifAbsent: () => (text, weight));
    }
    _add(0);
    final sum = words.values.fold(0.0, (a, b) => a + b);
    if (sum > 0) {
      total /= 1 - wordShare;
      for (final MapEntry(key: word, value: weight) in words.entries) {
        final key = String.fromCharCodes(Symbols.fold(word));
        if (merged.containsKey(key)) continue;
        _bare.add(merged.length);
        merged[key] = (word, weight / sum * wordShare * total);
      }
    }
    for (final MapEntry(key: key, value: (name, weight)) in merged.entries) {
      final score = math.log(weight / total);
      var node = 0;
      _lift(node, score);
      final path = [0];
      for (final symbol in key.codeUnits) {
        // A name's own hyphen and space are one thing: hands mix them up.
        final s = symbol == Symbols.hyphen ? Symbols.space : symbol;
        final known = child(node, s);
        node = known >= 0 ? known : _grow(node, s);
        path.add(node);
        _lift(node, score);
      }
      if (entry[node] < 0 || score > endScore[node]) {
        entry[node] = this.names.length;
        endScore[node] = score;
      }
      this.names.add(name);
      // "Tomate" where the name is "Tomaten".
      for (final ending in _bare.contains(this.names.length - 1)
          ? const <List<int>>[]
          : _endings) {
        if (key.length <= ending.length + 3) continue;
        if (_endsWith(key, ending)) {
          final at = path[path.length - 1 - ending.length];
          if (score > shortScore[at]) shortScore[at] = score;
        }
      }
    }
  }

  static final List<List<int>> _endings = [
    for (final e in ['n', 's', 'e', 'en', 'es', 'er']) Symbols.fold(e),
  ];

  static bool _endsWith(String key, List<int> ending) {
    for (var i = 0; i < ending.length; i++) {
      if (key.codeUnitAt(key.length - ending.length + i) != ending[i]) {
        return false;
      }
    }
    return true;
  }

  final List<String> names = [];

  /// Which of [names] are only words.
  final Set<int> _bare = {};
  bool isWord(int name) => _bare.contains(name);
  final List<int> first = [];
  final List<int> next = [];
  final List<int> symbol = [];
  final List<int> entry = [];

  /// The likeliest name through a node, ending at it, or ending at it once a
  /// plural is taken off.
  final List<double> best = [];
  final List<double> endScore = [];
  final List<double> shortScore = [];

  bool get isEmpty => names.isEmpty;

  int _add(int s) {
    first.add(-1);
    next.add(-1);
    symbol.add(s);
    entry.add(-1);
    best.add(double.negativeInfinity);
    endScore.add(double.negativeInfinity);
    shortScore.add(double.negativeInfinity);
    return symbol.length - 1;
  }

  void _lift(int node, double score) {
    if (score > best[node]) best[node] = score;
  }

  int _grow(int node, int s) {
    final c = _add(s);
    next[c] = first[node];
    first[node] = c;
    return c;
  }

  /// Whether [text] is one of the names, whatever its case and accents.
  bool has(String text) {
    var node = 0;
    for (final s in Symbols.fold(text.trim())) {
      node = child(node, s == Symbols.hyphen ? Symbols.space : s);
      if (node < 0) return false;
    }
    return node > 0 &&
        (entry[node] >= 0 && !_bare.contains(entry[node]) ||
            shortScore[node] > double.negativeInfinity);
  }

  /// Whether [text] is a name or a word names are made of.
  bool hasWord(String text) {
    var node = 0;
    for (final s in Symbols.fold(text.trim())) {
      node = child(node, s);
      if (node < 0) return false;
    }
    return node > 0 &&
        (entry[node] >= 0 || shortScore[node] > double.negativeInfinity);
  }

  /// The node after [node] when [s] follows, or -1.
  int child(int node, int s) {
    for (var c = first[node]; c >= 0; c = next[c]) {
      if (symbol[c] == s) return c;
    }
    return -1;
  }
}

/// How likely a letter is after the three before it, learnt from names.
class LetterModel {
  LetterModel(Iterable<String> names) {
    for (final name in names) {
      final s = [0, 0, 0, ...Symbols.fold(name), 0];
      for (var i = 3; i < s.length; i++) {
        var key = 0, power = 1;
        for (var order = 0; order <= 3; order++) {
          if (order > 0) {
            key += s[i - order] * power;
            power *= _base;
          }
          final row = _rows.putIfAbsent(key * 4 + order, _Row.new);
          row.total++;
          row.counts[s[i]] = (row.counts[s[i]] ?? 0) + 1;
        }
      }
    }
  }

  static const int _base = 72;

  /// Nothing written yet.
  static const int start = 0;

  final Map<int, _Row> _rows = {};

  /// What was asked last, by a hash of the question: the same few letters are
  /// asked for again and again.
  final _asked = Int32List(1 << 16);
  final _answers = Float64List(1 << 16);

  /// The state after [symbol] was written in [state] (the last three).
  static int after(int state, int symbol) =>
      (state % (_base * _base)) * _base + symbol;

  /// P([symbol] | [state]); symbol 0 ends the word.
  double share(int state, int symbol) {
    final key = state * _base + symbol + 1;
    final slot = (key ^ (key >> 13)) & 0xFFFF;
    if (_asked[slot] != key) {
      _asked[slot] = key;
      _answers[slot] = _p(state, symbol);
    }
    return _answers[slot];
  }

  double _p(int state, int symbol) {
    // Witten-Bell: each longer context counts as much as it has been seen.
    var p = 1 / _base;
    var key = 0, power = 1;
    for (var order = 0; order <= 3; order++) {
      if (order > 0) {
        key += (state ~/ power) % _base * power;
        power *= _base;
      }
      final row = _rows[key * 4 + order];
      if (row == null) break;
      final kinds = row.counts.length;
      p = ((row.counts[symbol] ?? 0) + kinds * p) / (row.total + kinds);
    }
    return p;
  }
}

class _Row {
  int total = 0;
  final Map<int, int> counts = {};
}

/// One way to read a line.
class LineReading {
  const LineReading(this.text, this.share,
      {required this.known, this.splits = const []});

  final String text;

  /// How likely it is among all the readings found, 0 to 1.
  final double share;

  /// Whether something in it is a name, of ours or the household's, and not
  /// only words a name could be made of.
  final bool known;

  /// The gaps between parts (0 is the first) where a new entry begins; the
  /// text has a line break there.
  final List<int> splits;
}

/// Units as they are written beside an amount.
const List<String> kWrittenUnits = [
  'x', 'g', 'gr', 'kg', 'mg', 'l', 'ltr', 'liter', 'litre', 'ml', 'cl', 'dl', //
  'st', 'stk', 'stück', 'pck', 'pkg', 'pack', 'packs', 'packung', 'päckchen',
  'paket', 'pakete', 'dose', 'dosen', 'glas', 'gläser', 'flasche', 'flaschen',
  'fl', 'becher', 'beutel', 'bund', 'kiste', 'tüte', 'tüten', 'tafel', 'rolle',
  'rollen', 'netz', 'pfund', 'pfd', 'oz', 'lb', 'lbs', 'pcs', 'pc', 'can',
  'cans', 'tin', 'tins', 'jar', 'bag', 'bags', 'box', 'boxes', 'bottle',
  'bottles', 'bunch', 'loaf', 'dozen', 'boîte', 'boîtes', 'paquet', 'paquets',
  'bouteille', 'bouteilles', 'pot', 'pots', 'sachet', 'botte', 'tranches',
  'lata', 'latas', 'paquete', 'paquetes', 'botella', 'botellas', 'bote',
  'docena', 'bolsa', 'manojo', 'blik', 'blikken', 'pak', 'pakken', 'pakje',
  'pakjes', 'rol', 'zakje', 'kops', 'krat', 'pkgs', 'case', 'roll', 'rolls',
  'fles',
  'flessen', 'potten', 'zak', 'zakken', 'bos', 'stuks', 'doos', 'el', 'tl',
  'tbsp', 'tsp', 'cup', 'cups', 't', 'c',
];

class LineDecoder {
  /// [words] teach what a new word may look like.
  LineDecoder({
    required Iterable<String> words,
    required List<String> characters,
    this.weights = const DecoderWeights(),
  })  : _characters = characters,
        _letters = LetterModel(words),
        _units = NameTree({for (final unit in kWrittenUnits) unit: 1});

  final List<String> _characters;
  final DecoderWeights weights;
  final LetterModel _letters;
  final NameTree _units;

  // Lines are read one after the other and share these.
  final _tree = _Beginnings();
  _Beam _beam = _Beam(0), _next = _Beam(0);

  /// Reads one visual line made of [parts], left to right, against [names].
  /// [gaps] tells how far apart the parts stand, in
  /// line heights; without it they are one entry. The likeliest reading comes
  /// first.
  List<LineReading> read(
    List<LineEvidence> parts, {
    List<double>? gaps,
    required NameTree names,
    int readings = 6,
    DecoderWeights? weights,
  }) =>
      _Search(this, names, weights ?? this.weights).run(parts, gaps, readings);
}

// Where a hypothesis stands in the grammar. The low part of a state is the
// node or the letters before; the kind sits above it.
const int _kind = 1 << 21;
const int _start = 0;
const int _name = 2;
const int _new = 3;
const int _digits = 4;
const int _afterDigits = 5;
const int _unit = 6;
const int _after = 7;
const int _tail = 8;

/// A piece of the line that is settled: up to which letter, and the name it
/// is when it is one.
class _Piece {
  _Piece(this.before, this.end,
      {this.name = -1, this.known = false, this.silent = false});

  final _Piece? before;
  final int end;

  /// Which of the names it is, or -1.
  final int name;
  final bool known;

  /// A bullet before the words, not part of them.
  final bool silent;
}

/// The ways to read the line up to one step. In flat arrays: a line tries
/// hundreds of thousands, and an object for each filled a browser's memory
/// faster than it is swept.
class _Beam {
  _Beam(int beam) : this._(beam, beam * (1 + _Search._tries * _mostWays));

  _Beam._(this.beam, int most)
      : prefix = Int32List(most),
        state = Int32List(most),
        prior = Float64List(most),
        blank = Float64List(most),
        letter = Float64List(most),
        total = Float64List(most),
        score = Float64List(most),
        piece = List.filled(most, null),
        _slots = Int32List(_twice(most));

  /// More than the grammar ever lets one letter mean after another.
  static const int _mostWays = 6;

  final int beam;
  int count = 0;

  /// What each is the beginning of ([_Beginnings]), and where in the grammar.
  final Int32List prefix, state;
  final Float64List prior;
  final List<_Piece?> piece;

  /// How well the picture agrees, ending on nothing and ending on a letter.
  final Float64List blank, letter;
  final Float64List total, score;

  /// Where to find one: its place and one, 0 for none.
  final Int32List _slots;

  /// Those worth going on with.
  List<int> kept = [];

  static int _twice(int most) {
    var size = 16;
    while (size < most * 2) {
      size *= 2;
    }
    return size;
  }

  void clear() {
    count = 0;
    _slots.fillRange(0, _slots.length, 0);
  }

  void put(int prefix, int state, double prior, _Piece? piece, double blank,
      double letter) {
    final mask = _slots.length - 1;
    final mixed = (prefix * 40503) ^ (state * 10007);
    var slot = (mixed ^ (mixed >> 15)) & mask;
    var i = -1;
    while (_slots[slot] != 0) {
      final at = _slots[slot] - 1;
      if (this.prefix[at] == prefix && this.state[at] == state) {
        i = at;
        break;
      }
      slot = (slot + 1) & mask;
    }
    if (i < 0) {
      i = count++;
      _slots[slot] = i + 1;
      this.prefix[i] = prefix;
      this.state[i] = state;
      this.prior[i] = prior;
      this.piece[i] = piece;
      this.blank[i] = blank;
      this.letter[i] = letter;
      return;
    }
    if (prior > this.prior[i]) {
      this.prior[i] = prior;
      this.piece[i] = piece;
    }
    this.blank[i] = _add(this.blank[i], blank);
    this.letter[i] = _add(this.letter[i], letter);
  }

  /// Keeps the best [beam] of them.
  void keep(double picture) {
    var top = double.negativeInfinity;
    for (var i = 0; i < count; i++) {
      total[i] = _add(blank[i], letter[i]);
      score[i] = picture * total[i] + prior[i];
      if (score[i] > top) top = score[i];
    }
    kept = [
      for (var i = 0; i < count; i++)
        if (score[i] >= top - 16) i,
    ];
    if (kept.length <= beam) return;
    kept.sort((a, b) {
      final x = score[a], y = score[b];
      return x > y ? -1 : (x < y ? 1 : a - b);
    });
    kept.length = beam;
  }
}

/// Every beginning of a line is one node of a tree: its parent, its last
/// letter, the step the letter was seen at, and how long it is.
class _Beginnings {
  int count = 1;
  var parent = Int32List(1 << 12),
      last = Int32List(1 << 12),
      seenAt = Int32List(1 << 12),
      length = Int32List(1 << 12);
  var _slots = Int32List(1 << 13);

  void clear() {
    count = 1;
    parent[0] = -1;
    _slots.fillRange(0, _slots.length, 0);
  }

  /// [prefix] with [symbol] behind it.
  int extend(int prefix, int symbol, int step) {
    var slot = _slot(prefix, symbol);
    for (; _slots[slot] != 0; slot = (slot + 1) & (_slots.length - 1)) {
      final at = _slots[slot];
      if (parent[at] == prefix && last[at] == symbol) return at;
    }
    if (count == parent.length) {
      _grow();
      slot = _slot(prefix, symbol);
      while (_slots[slot] != 0) {
        slot = (slot + 1) & (_slots.length - 1);
      }
    }
    final i = count++;
    _slots[slot] = i;
    parent[i] = prefix;
    last[i] = symbol;
    seenAt[i] = step;
    length[i] = length[prefix] + 1;
    return i;
  }

  int _slot(int prefix, int symbol) {
    final mixed = (prefix * 72 + symbol) * 40503;
    return (mixed ^ (mixed >> 15)) & (_slots.length - 1);
  }

  void _grow() {
    Int32List twice(Int32List old) => Int32List(old.length * 2)..setAll(0, old);
    parent = twice(parent);
    last = twice(last);
    seenAt = twice(seenAt);
    length = twice(length);
    _slots = Int32List(_slots.length * 2);
    for (var i = 1; i < count; i++) {
      var slot = _slot(parent[i], last[i]);
      while (_slots[slot] != 0) {
        slot = (slot + 1) & (_slots.length - 1);
      }
      _slots[slot] = i;
    }
  }
}

class _Search {
  _Search(this.decoder, this.names, this.w)
      : units = decoder._units,
        letters = decoder._letters,
        tree = decoder._tree..clear(),
        nameShare = math.log(1 - w.unknown),
        newShare = math.log(w.unknown);

  final LineDecoder decoder;
  final DecoderWeights w;
  final NameTree units;
  final NameTree names;
  final LetterModel letters;
  final double nameShare, newShare;

  double _letter(int state, int s) =>
      math.log(letters.share(state, s) * (1 - w.strange) + w.strange / 30);

  /// How many letters are worth trying at one step.
  static const int _tries = 14;

  static const double _bulletCost = -2.5;
  static const double _amountFirst = -1.6;
  static const double _amountAfter = -2.0;
  static const double _digit = -2.5;
  static const double _stop = -0.15;
  static const double _shortCost = -2.5;
  static const double _spaceCost = -3.0;
  static const double _noUnit = -0.5;
  static const double _onlyDigits = -6.0;
  static const double _aUnit = -0.9;

  final _Beginnings tree;

  /// Which gap a step stands for.
  final Map<int, int> breaks = {};

  List<LineReading> run(
      List<LineEvidence> parts, List<double>? gaps, int readings) {
    final width = Symbols.count;
    final steps = <Float64List>[];
    final seen = <(LineEvidence, int)>[];
    // Between two pieces of one line there is a gap: a space, a hyphen, or
    // one word cut in two.
    for (final (i, part) in parts.indexed) {
      if (i > 0) {
        final two =
            gaps == null ? 1e-9 : _sigmoid((gaps[i - 1] - w.apart) / 0.2);
        steps.add(Float64List(width)
          ..fillRange(0, width, -30)
          ..[0] = math.log(0.45 * (1 - two) + 1e-9)
          ..[Symbols.space] = math.log(0.5 * (1 - two) + 1e-9)
          ..[Symbols.hyphen] = math.log(0.05 * (1 - two) + 1e-9)
          ..[Symbols.split] = math.log(two + 1e-9));
        breaks[steps.length - 1] = i - 1;
        seen.add((part, 0));
      }
      for (var t = 0; t < part.steps; t++) {
        final row = Float64List(width);
        for (var s = 0; s < width; s++) {
          if (s == Symbols.split) {
            row[s] = -30;
            continue;
          }
          row[s] = math
              .log(math.exp(part.at(t, s)) * (1 - width * w.floor) + w.floor);
        }
        steps.add(row);
        seen.add((part, t));
      }
    }

    if (decoder._beam.beam != w.beam) {
      decoder._beam = _Beam(w.beam);
      decoder._next = _Beam(w.beam);
    }
    beam = decoder._beam
      ..clear()
      ..put(0, _start * _kind, 0, null, 0, double.negativeInfinity)
      ..keep(w.picture);
    next = decoder._next;
    final quietAbove = math.log(0.995 * (1 - width * w.floor) + w.floor);
    final order = List<int>.generate(width - 1, (i) => i + 1);
    for (var t = 0; t < steps.length; t++) {
      final row = steps[t];
      // Mostly nothing here: no letter is worth trying.
      final tries = row[0] < quietAbove ? _tries : 0;
      if (tries > 0) {
        order.sort((a, b) {
          final x = row[a], y = row[b];
          return x > y ? -1 : (x < y ? 1 : a - b);
        });
      }
      next.clear();
      for (final h in beam.kept) {
        final prefix = beam.prefix[h], total = beam.total[h];
        final before = tree.last[prefix];
        next.put(
            prefix,
            beam.state[h],
            beam.prior[h],
            beam.piece[h],
            total + row[0],
            before == 0
                ? double.negativeInfinity
                : beam.letter[h] + row[before]);
        for (var i = 0; i < tries; i++) {
          final s = order[i];
          final from = s == before ? beam.blank[h] : total;
          if (from == double.negativeInfinity) continue;
          _step(h, s, t, from + row[s]);
        }
      }
      next.keep(w.picture);
      final stepped = next;
      next = beam;
      beam = stepped;
    }

    // The line ends here: every hypothesis pays for ending where it stands.
    final found = <String, LineReading>{};
    final ended = <LineReading>[];
    for (final h in beam.kept) {
      final (cost, piece) = _end(h);
      if (cost == double.negativeInfinity) continue;
      final prefix = beam.prefix[h];
      final (text, known) = _write(prefix, piece, seen);
      if (text.isEmpty) continue;
      ended.add(LineReading(text, beam.score[h] + cost,
          known: known, splits: _splits(prefix)));
    }
    ended.sort((a, b) => b.share.compareTo(a.share));
    for (final r in ended) {
      found.update(
          r.text.toLowerCase(),
          (old) => LineReading(old.text, _add(old.share, r.share),
              known: old.known || r.known, splits: old.splits),
          ifAbsent: () => r);
    }
    final all = found.values.toList()
      ..sort((a, b) => b.share.compareTo(a.share));
    final sum =
        all.fold(double.negativeInfinity, (sum, r) => _add(sum, r.share));
    return [
      for (final r in all.take(readings))
        LineReading(r.text, math.exp(r.share - sum),
            known: r.known, splits: r.splits),
    ];
  }

  List<int> _splits(int prefix) => [
        for (var p = prefix; p > 0; p = tree.parent[p])
          if (tree.last[p] == Symbols.split) breaks[tree.seenAt[p]]!,
      ].reversed.toList();

  late _Beam beam, next;

  // The step being taken: from which way to read the line, on which letter,
  // seen when and how well, and the beginning it makes once it is needed.
  int _from = 0, _symbol = 0, _at = 0, _made = -1;
  double _seen = 0;

  void _go(int state, double cost, [_Piece? piece]) {
    if (cost == double.negativeInfinity) return;
    if (_made < 0) _made = tree.extend(beam.prefix[_from], _symbol, _at);
    next.put(
        _made,
        state,
        beam.prior[_from] +
            cost +
            (Symbols.isWritten(_symbol) ? w.length : 0.0),
        piece ?? beam.piece[_from],
        double.negativeInfinity,
        _seen);
  }

  /// Everything so far that is not a name stands as it was read.
  _Piece? _asRead() {
    final prefix = beam.prefix[_from];
    return prefix == 0
        ? null
        : _Piece(beam.piece[_from], prefix,
            silent: beam.state[_from] ~/ _kind == _start);
  }

  /// The letter begins a word.
  void _word(double cost) {
    final s = _symbol;
    final c = names.child(0, s);
    if (c <= 0 && s == Symbols.space) return;
    final before = _asRead();
    if (c > 0) {
      _go(_name * _kind + c, cost + nameShare + names.best[c], before);
    }
    if (s != Symbols.space) {
      _go(
        _new * _kind + LetterModel.after(LetterModel.start, s),
        cost + newShare + w.letter * _letter(LetterModel.start, s),
        before,
      );
    }
  }

  /// The letter comes behind something that is settled.
  void _settled(double cost, {int name = -1, required bool known}) {
    final space = _symbol == Symbols.space;
    if (!space && !_joins(_symbol)) return;
    _go(
      _after * _kind,
      cost + w.goOn - (space ? 0 : 1.5),
      _Piece(beam.piece[_from], beam.prefix[_from], name: name, known: known),
    );
  }

  void _inName(int at) {
    final s = _symbol;
    final here = names.best[at];
    final gap = names.child(at, Symbols.space);
    if (s == Symbols.space || s == Symbols.hyphen) {
      if (gap > 0) {
        _go(_name * _kind + gap, names.best[gap] - here);
      } else if (names.first[at] >= 0) {
        // "Toiletten papier": a gap inside one word.
        _go(_name * _kind + at, _spaceCost);
      }
    } else {
      final c = names.child(at, s);
      if (c > 0) _go(_name * _kind + c, names.best[c] - here);
      final over = gap > 0 ? names.child(gap, s) : -1;
      if (over > 0) {
        _go(_name * _kind + over, names.best[over] - here + _spaceCost);
      }
    }
    final entry = names.entry[at];
    if (entry >= 0) {
      final cost = names.endScore[at] - here;
      final bare = names.isWord(entry);
      _settled(cost, name: entry, known: !bare);
      if (_isTail(s) && !bare) {
        _go(_tail * _kind, cost + w.tail);
      }
    } else if (names.shortScore[at] > double.negativeInfinity) {
      _settled(names.shortScore[at] - here + _shortCost, known: true);
    }
  }

  /// Every way the grammar lets [s] follow the way [h] of [beam].
  void _step(int h, int s, int t, double seen) {
    final state = beam.state[h];
    final kind = state ~/ _kind, at = state % _kind;
    _from = h;
    _symbol = s;
    _at = t;
    _seen = seen;
    _made = -1;
    if (s == Symbols.split) {
      final (cost, piece) = _end(h);
      _go(_start * _kind, cost, piece);
      return;
    }
    switch (kind) {
      case _start:
        if (_isBullet(s) || s == Symbols.space) _go(state, _bulletCost);
        if (Symbols.isDigit(s)) {
          _go(_digits * _kind, _amountFirst + _digit, _asRead());
        }
        _word(0);
      case _after:
        if (s == Symbols.space) {
          _go(state, -0.5);
        } else if (_joins(s) || _isBullet(s)) {
          _go(state, _bulletCost);
        }
        if (Symbols.isDigit(s)) {
          _go(_digits * _kind, _amountAfter + _digit);
        } else if (s == _times) {
          // "x 4", "x2".
          _go(state, _amountAfter);
        }
        _word(0);
      case _name:
        _inName(at);
      case _tail:
        if (_isTail(s)) _go(state, w.tail);
        _settled(0, known: true);
      case _new:
        if (s == Symbols.space) {
          _settled(w.letter * math.max(_letter(at, 0), _letter(at, s)),
              known: false);
        } else {
          _go(_new * _kind + LetterModel.after(at, s),
              w.letter * _letter(at, s));
        }
      case _digits:
        if (Symbols.isDigit(s)) {
          _go(state, _digit);
        } else if (s == Symbols.space) {
          _go(_afterDigits * _kind, _noUnit);
        } else {
          if (_inAmount.contains(s)) _go(state, -2.0);
          if (_endsAmount.contains(s)) _go(_tail * _kind, -0.7);
          final u = units.child(0, s);
          if (u > 0) _go(_unit * _kind + u, _aUnit + units.best[u]);
        }
      case _afterDigits:
        if (Symbols.isDigit(s)) _go(_digits * _kind, -3.0);
        final u = units.child(0, s);
        if (u > 0) _go(_unit * _kind + u, _aUnit + units.best[u]);
        _word(_noUnit);
      case _unit:
        final c = units.child(at, s);
        if (c > 0) _go(_unit * _kind + c, units.best[c] - units.best[at]);
        if (units.entry[at] >= 0) {
          final cost = units.endScore[at] - units.best[at];
          if (s == Symbols.space || _joins(s) || s == _dot) {
            _go(_after * _kind, cost);
          } else if (Symbols.isDigit(s)) {
            // "x2", "2x500g".
            _go(_digits * _kind, cost + _digit);
          }
        }
    }
  }

  static final Set<int> _tails = Symbols.fold('nse').toSet();
  static bool _isTail(int s) => _tails.contains(s);
  static final Set<int> _bullets = Symbols.fold('-*+.').toSet();
  static bool _isBullet(int s) => _bullets.contains(s);
  static final int _times = Symbols.of('x'), _dot = Symbols.of('.');
  static final Set<int> _joining = Symbols.fold(',+/&(-=').toSet();
  static bool _joins(int s) => _joining.contains(s);
  static final Set<int> _inAmount = Symbols.fold('.,/-').toSet();
  static final Set<int> _endsAmount = Symbols.fold(')%€').toSet();

  (double, _Piece?) _end(int h) {
    final state = beam.state[h], prefix = beam.prefix[h];
    final before = beam.piece[h];
    final kind = state ~/ _kind, at = state % _kind;
    final asRead = _Piece(before, prefix);
    switch (kind) {
      case _name:
        if (names.entry[at] >= 0) {
          return (
            names.endScore[at] - names.best[at] + _stop,
            _Piece(before, prefix,
                name: names.entry[at], known: !names.isWord(names.entry[at])),
          );
        }
        return (
          names.shortScore[at] - names.best[at] + _shortCost + _stop,
          _Piece(before, prefix, known: true),
        );
      case _tail:
        return (_stop, _Piece(before, prefix, known: true));
      case _digits:
        // A number alone is nothing to buy.
        return (before == null ? _onlyDigits : _stop, asRead);
      case _new:
        return (
          w.letter * _letter(at, 0) + _stop,
          asRead,
        );
      case _unit:
        return (
          units.entry[at] >= 0
              ? units.endScore[at] - units.best[at] + _stop
              : double.negativeInfinity,
          asRead,
        );
      default:
        return (-2.0, asRead);
    }
  }

  /// The line as it goes on the list: a known name in its own spelling, the
  /// rest letter by letter as the reader saw it.
  (String, bool) _write(
      int prefix, _Piece? piece, List<(LineEvidence, int)> seen) {
    final path = <int>[];
    for (var p = prefix; p > 0; p = tree.parent[p]) {
      path.add(p);
    }
    final all = path.length;
    String letterAt(int i) {
      final node = path[all - 1 - i];
      final s = tree.last[node];
      if (s == Symbols.space) return ' ';
      if (s == Symbols.split) return '\n';
      final (part, t) = seen[tree.seenAt[node]];
      final c = part.classAt(t, s);
      return c >= 1 && c <= decoder._characters.length
          ? decoder._characters[c - 1]
          : Symbols.char(s);
    }

    final pieces = <_Piece>[];
    for (var p = piece; p != null; p = p.before) {
      pieces.add(p);
    }
    final out = StringBuffer();
    var from = 0;
    var known = false;
    for (final p in pieces.reversed) {
      final to = tree.length[p.end];
      if (to <= from) continue;
      if (p.silent) {
        for (; from < to; from++) {
          if (letterAt(from) == '\n') out.write('\n');
        }
      } else if (p.name >= 0) {
        final name = names.names[p.name];
        if (names.isWord(p.name)) {
          // A word of the list has no spelling of its own: the paper's
          // capitals stay.
          final read = StringBuffer();
          for (; from < to; from++) {
            read.write(letterAt(from));
          }
          out.write(_likeWritten(name, _oneCase('$read'.trim())));
        } else {
          out.write(name);
        }
        from = to;
      }
      final read = StringBuffer();
      for (; from < to; from++) {
        read.write(letterAt(from));
      }
      out.write(_oneCase('$read'));
      known = known || p.known;
    }
    for (; from < all; from++) {
      out.write(letterAt(from));
    }
    return (
      out.toString().replaceAll(RegExp(r'[^\S\n]+'), ' ').trim(),
      known,
    );
  }
}

/// Block letters and small ones mixed inside a word are the reader's doubt,
/// not the hand's: "hAppy", "BRatwurst".
String _oneCase(String text) => text.splitMapJoin(
      RegExp(r'\p{L}{2,}', unicode: true),
      onMatch: (m) {
        final word = m[0]!;
        final small = word.toLowerCase(), big = word.toUpperCase();
        var capitals = 0;
        for (var i = 0; i < word.length; i++) {
          if (word[i] != small[i]) capitals++;
        }
        if (capitals * 2 > word.length && word.length > 2) return big;
        return word[0] + small.substring(1);
      },
    );

/// [word] with the capitals of [written], one and all or only the first.
String _likeWritten(String word, String written) {
  bool capital(String c) => c != c.toLowerCase();
  if (written.isEmpty || !capital(written[0])) return word;
  return written.length > 2 && capital(written[1]) && capital(written[2])
      ? word.toUpperCase()
      : word[0].toUpperCase() + word.substring(1);
}

double _sigmoid(double x) => 1 / (1 + math.exp(-x));

double _add(double a, double b) {
  if (a == double.negativeInfinity) return b;
  if (b == double.negativeInfinity) return a;
  final high = a > b ? a : b, low = a > b ? b : a;
  return high - low > 30 ? high : high + math.log(1 + math.exp(low - high));
}
