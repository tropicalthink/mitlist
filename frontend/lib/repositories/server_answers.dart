import 'dart:async';
import 'dart:convert';
import 'dart:math';

import '../storage/app_database.dart';

/// A question to the server: what the database had seen when it was asked,
/// and its number among the questions.
class Asked {
  Asked._(this.since, this.number);

  final DatabaseMoment since;
  final int number;

  /// The answer settled nothing: [ServerAnswers.refresh] asks once more.
  bool _again = false;
}

/// Says what a refresh may write once the server's answer is here.
///
/// A request takes from a moment to half a minute, and nothing stands still
/// meanwhile: a newer refresh lands, the person signs out, or a change made
/// here reaches the server and leaves the outbox. Written over the cache
/// without a look, the answer puts back what it was asked before.
///
/// So every refresh is an [ask] before the request, and after it, in the one
/// transaction that writes: [takes], then the queued changes and the ones
/// answered meanwhile ([answeredWhile]) laid over the answer.
///
/// Two refreshes under way at once can be answered in the other order than
/// they were asked in. Where the two answers differ, which one is newer is
/// not knowable, so neither is written over the other: [refresh] asks again,
/// and that answer, asked for after both, decides.
///
/// The answer to a change sent a second time is an old one: the server gives
/// back what it said the first time, and someone may have changed or deleted
/// the thing since. What it is about is read again ([readAgain]).
class ServerAnswers {
  ServerAnswers(this._db);

  final AppDatabase _db;

  /// Kept with the database, not the repository: Home's answer fills caches
  /// other repositories refresh too, and a repository is rebuilt with its
  /// provider.
  static final _states = Expando<_Landed>();
  late final _Landed _state = _states[_db] ??= _Landed();

  Asked ask() => Asked._(_db.moment, ++_state.count);

  /// One refresh: [read] asks the server and writes the answer where [takes]
  /// lets it. Read again when the answer crossed another one that says
  /// something else.
  Future<T> refresh<T>(Future<T> Function(Asked asked) read) async {
    var asked = ask();
    var result = await read(asked);
    while (asked._again && _db.isCurrent(asked.since)) {
      asked = ask();
      try {
        result = await read(asked);
      } catch (_) {
        _readLater(() => refresh(read), 0);
        rethrow;
      }
    }
    return result;
  }

  /// Runs [read], a refresh nothing else will ask for, until it goes through:
  /// now, and after a growing pause while the server cannot be reached.
  Future<void> readAgain(Future<void> Function() read) => _read(read, 0);

  static const int _reads = 8;

  Future<void> _read(Future<void> Function() read, int failed) async {
    try {
      await read();
    } catch (_) {
      // The next visit asks anyway.
      if (failed + 1 < _reads) _readLater(read, failed);
    }
  }

  void _readLater(Future<void> Function() read, int failed) {
    final since = _db.moment;
    Timer(Duration(seconds: 5 << min(failed, 5)), () {
      if (_db.isCurrent(since)) unawaited(_read(read, failed + 1));
    });
  }

  /// The answer to [question], asked once more when a change of [types] made
  /// here reached the server meanwhile: whether the answer has that change
  /// is not knowable, and a window of raw answers has nothing to lay it back
  /// from. Null when changes kept overtaking it, or the person signed out;
  /// what is saved here is newer then.
  Future<({Asked asked, T answer})?> fresh<T>(
      List<String> types, Future<T> Function() question) async {
    for (var i = 0; i < 3; i++) {
      final asked = ask();
      final answer = await question();
      await _db.hearOtherTabs();
      if (!_db.isCurrent(asked.since)) return null;
      if (answeredWhile(asked, types).isEmpty) {
        return (asked: asked, answer: answer);
      }
    }
    return null;
  }

  /// Asks [question] and hands the answer to [write], in the transaction that
  /// finds no change of [types] made here answered since it was asked: one
  /// that leaves the outbox between that look and the write would be put back.
  /// Asked again when there is one. False when nothing was handed over: what
  /// is saved here is newer, or the person signed out.
  Future<bool> save<T>(
    List<String> types,
    Future<T> Function() question,
    Future<void> Function(T answer, Asked asked) write,
  ) async {
    var overtaken = 0;
    return refresh((asked) async {
      final answer = await question();
      return _db.transaction(() async {
        if (!_db.isCurrent(asked.since)) return false;
        if (answeredWhile(asked, types).isNotEmpty) {
          asked._again = ++overtaken < 3;
          return false;
        }
        await write(answer, asked);
        return !asked._again;
      });
    });
  }

  /// Whether [answer], given to [asked], may still be written to the cache
  /// [key]: not when a newer one is there already, nor after a sign-out, nor
  /// when it crossed the one there and says something else (then [refresh]
  /// asks again). Without [answer] nothing is compared: the later question
  /// wins.
  bool takes(String key, Asked asked, {Object? answer}) {
    if (!_db.isCurrent(asked.since)) return false;
    final last = _state.landed[key];
    if (last != null && last.number != asked.number) {
      final older = last.number > asked.number;
      final crossed = asked.number <= last.count;
      if (answer != null && crossed && !_same(answer, last.answer)) {
        final times = _state.crossed[key] = (_state.crossed[key] ?? 0) + 1;
        // Answers that keep crossing: the later question wins after all.
        if (times <= 3) {
          asked._again = true;
          return false;
        }
      }
      if (older) return false;
    }
    _state.crossed.remove(key);
    _state.landed[key] =
        (number: asked.number, count: _state.count, answer: answer);
    return true;
  }

  static bool _same(Object? a, Object? b) {
    if (a == null || b == null) return false;
    try {
      return jsonEncode(a) == jsonEncode(b);
    } on JsonUnsupportedObjectError {
      return false;
    }
  }

  /// What the cache [key] holds is newer than any answer still on its way
  /// (someone's change was told live): those are not to be written.
  void overtake(String key) {
    final number = ++_state.count;
    _state.landed[key] = (number: number, count: number, answer: null);
  }

  /// The changes of [types] the server took while the answer to [asked] was
  /// on its way: it may be from before them.
  Iterable<OutboxOp> answeredWhile(Asked asked, List<String> types) =>
      _db.answeredSince(asked.since).where((op) => types.contains(op.type));
}

class _Landed {
  int count = 0;

  /// Per cache, the answer in it: its question's number, the last question
  /// asked by the time it came, and what it said.
  final Map<String, ({int number, int count, Object? answer})> landed = {};

  /// Per cache, how often in a row an answer was left out for crossing.
  final Map<String, int> crossed = {};
}

/// [server] with the entries [touched] (changed here while it was on its
/// way) as the cache has them: there, changed or gone.
List<T> keepTouched<T>(
  List<T> server,
  List<T> cached,
  Set<String> touched,
  String? Function(T entry) idOf, {
  bool newestFirst = false,
}) {
  if (touched.isEmpty) return server;
  final here = {
    for (final entry in cached)
      if (idOf(entry) case final id? when touched.contains(id)) id: entry,
  };
  final kept = [
    for (final entry in server)
      if (!touched.contains(idOf(entry)))
        entry
      else if (here.remove(idOf(entry)) case final mine?)
        mine,
  ];
  return newestFirst ? [...here.values, ...kept] : [...kept, ...here.values];
}

/// [server] without what the unanswered creates among [ops] made there: sent
/// from here, taken by the server, the answer lost. Each is on screen already
/// under its temp id (or deleted again here), and listed beside it would be
/// there twice until the create is answered. A twin is an entry not [known]
/// here yet that [isTwin] of what the op's payload holds.
List<T> hideTwins<T>(
  List<T> server,
  Iterable<OutboxOp> ops, {
  required Set<String> known,
  required String Function(T entry) idOf,
  required bool Function(T entry, Map<String, dynamic> payload) isTwin,
}) {
  List<T>? out;
  for (final op in ops) {
    if (!op.sent) continue;
    final Object? payload;
    try {
      payload = jsonDecode(op.payloadJson);
    } catch (_) {
      continue; // The drainer's to drop.
    }
    if (payload is! Map) continue;
    final body = payload.cast<String, dynamic>();
    final twin = (out ?? server)
        .indexWhere((e) => !known.contains(idOf(e)) && isTwin(e, body));
    if (twin >= 0) (out ??= [...server]).removeAt(twin);
  }
  return out ?? server;
}

/// Whether [a], a server time, is later than [b] by the clock the cache keeps
/// (whole seconds).
bool isLaterVersion(DateTime? a, DateTime? b) =>
    a != null &&
    (b == null ||
        a.millisecondsSinceEpoch ~/ 1000 > b.millisecondsSinceEpoch ~/ 1000);
