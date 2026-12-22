import 'dart:convert';

import '../storage/app_database.dart';

/// A question to the server: what the database had seen when it was asked,
/// and its number among the questions.
typedef Asked = ({DatabaseMoment since, int number});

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
class ServerAnswers {
  ServerAnswers(this._db);

  final AppDatabase _db;

  /// Kept with the database, not the repository: Home's answer fills caches
  /// other repositories refresh too, and a repository is rebuilt with its
  /// provider.
  static final _states = Expando<_Landed>();
  late final _Landed _state = _states[_db] ??= _Landed();

  Asked ask() => (since: _db.moment, number: ++_state.count);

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
    for (var i = 0; i < 3; i++) {
      final asked = ask();
      final answer = await question();
      final written = await _db.transaction<bool?>(() async {
        if (!_db.isCurrent(asked.since)) return false;
        if (answeredWhile(asked, types).isNotEmpty) return null;
        await write(answer, asked);
        return true;
      });
      if (written != null) return written;
    }
    return false;
  }

  /// Whether the answer to [asked] may still be written to the cache [key]:
  /// not when a newer one is there already, nor after a sign-out.
  bool takes(String key, Asked asked) {
    if (!_db.isCurrent(asked.since) || isOlder(key, asked)) return false;
    _state.numbers[key] = asked.number;
    return true;
  }

  /// What the cache [key] holds is newer than any answer still on its way
  /// (someone's change was told live): those are not to be written.
  void overtake(String key) => _state.numbers[key] = ++_state.count;

  /// Whether the cache [key] holds an answer to a newer question.
  bool isOlder(String key, Asked asked) =>
      (_state.numbers[key] ?? 0) > asked.number;

  /// The changes of [types] the server took while the answer to [asked] was
  /// on its way: it may be from before them.
  Iterable<OutboxOp> answeredWhile(Asked asked, List<String> types) =>
      _db.answeredSince(asked.since).where((op) => types.contains(op.type));
}

class _Landed {
  int count = 0;
  final Map<String, int> numbers = {};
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
