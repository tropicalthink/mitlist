/// Ends what a browser page left open in the shared database when it went.
///
/// In a browser every tab of the app talks to one database, held by a worker
/// that outlives any single page: a reload connects the new page to the
/// database the old one used. drift's server lets one transaction run at a
/// time and only its own page can end it, so a page reloaded or closed in the
/// middle of one (the app writes as it is put away) left every later page
/// waiting for good, on a screen that never loads.
///
/// [DepartedPages] stands between each page and the server. It notes what the
/// page has open, and when told the page is gone it rolls that back and hands
/// an unfinished open of the database to a page that is still there.
///
/// drift does this itself from 2.35.1. Once the app is on it, this file,
/// `database_worker.dart` and `web_database.dart` can go.
library;

import 'dart:async';

// The messages between a page and drift's server have no public name.
// ignore: implementation_imports
import 'package:drift/src/remote/protocol.dart';
import 'package:stream_channel/stream_channel.dart';

/// The first statement a page sends, with its name as the only argument: not
/// for the database, but for [DepartedPages]. It is valid SQL, as a worker
/// from before this one passes it on.
const kPageHelloSql = 'SELECT ? AS mitlist_page';

/// Sent as the page is put away: a browser may keep it, frozen, and web locks
/// are not there on a plain http address.
const kPageGoodbyeSql = 'SELECT ? AS mitlist_page_gone';

/// The pages connected to one database server.
class DepartedPages {
  DepartedPages({required this.whenGone});

  /// Completes when the page that gave this name no longer exists.
  final Future<void> Function(String pageName) whenGone;

  final List<_Page> _pages = [];

  /// Openings of the database no page is left to finish.
  final List<_Opening> _orphans = [];

  /// The channel to serve instead of [page].
  StreamChannel<Object?> watch(StreamChannel<Object?> page) {
    final link = StreamChannelController<Object?>(sync: true);
    final entry = _Page(this, page.sink, link.local.sink);
    _pages.add(entry);
    page.stream.listen(entry.fromPage, onDone: () {
      // The server ends an opening of a closed channel itself.
      entry._leave(handOver: false);
      link.local.sink.close();
    });
    link.local.stream.listen(entry.fromServer, onDone: page.sink.close);
    return link.foreign;
  }

  void _handOver(_Opening opening) {
    for (final page in _pages) {
      if (page.canOpen) {
        page.finish(opening);
        return;
      }
    }
    _orphans.add(opening);
  }

  void _readyToOpen(_Page page) {
    final waiting = List.of(_orphans);
    _orphans.clear();
    waiting.forEach(page.finish);
  }
}

/// The server asking [asked] to bring the schema up to date.
class _Opening {
  _Opening(this.asked, this.request);

  final _Page asked;
  final Request request;
}

class _Page {
  _Page(this._all, this._toPage, this._toServer);

  /// Ids for messages made here, far above what either side counts to
  /// (written out, as a browser shifts 32 bits only).
  static const _firstOwnId = 0x10000000000;

  final DepartedPages _all;
  final StreamSink<Object?> _toPage;
  final StreamSink<Object?> _toServer;

  int _nextOwnId = _firstOwnId;
  bool _gone = false;

  /// Whether it has asked for the database, so it knows the schema.
  bool _asked = false;

  /// Requests to begin a transaction (or an exclusive use), by request id.
  final Map<int, NestedExecutorControl> _beginning = {};

  /// Requests to end one: which, by request id.
  final Map<int, int> _ending = {};

  /// What is open, innermost last, and how it is ended.
  final Map<int, NestedExecutorControl> _open = {};

  /// Openings this page is working on, by the id it answers to.
  final Map<int, _Opening> _openings = {};

  bool get canOpen => _asked && !_gone;

  void fromPage(Object? message) {
    if (_gone) return;
    switch (message) {
      case Request(id: final id, payload: final ExecuteQuery query)
          when query.sql == kPageHelloSql || query.sql == kPageGoodbyeSql:
        _toPage.add(SuccessResponse(id, SelectResult(const [])));
        if (query.sql == kPageGoodbyeSql) return _leave();
        unawaited(_all.whenGone('${query.args.first}').then((_) => _leave()));
        return;
      case Request(id: final id, payload: final RunNestedExecutorControl run):
        switch (run.control) {
          case NestedExecutorControl.beginTransaction:
          case NestedExecutorControl.startExclusive:
            _beginning[id] = run.control;
          case NestedExecutorControl.commit:
          case NestedExecutorControl.rollback:
          case NestedExecutorControl.endExclusive:
            _ending[id] = run.executorId!;
        }
      case Request(payload: EnsureOpen()):
        _toServer.add(message);
        if (!_asked) {
          _asked = true;
          _all._readyToOpen(this);
        }
        return;
      case SuccessResponse(requestId: final id, response: final response)
          when _openings.containsKey(id):
        _answer(id, (asked) => SuccessResponse(asked, response));
        return;
      case ErrorResponse(requestId: final id, :final error, :final stackTrace)
          when _openings.containsKey(id):
        _answer(id, (asked) => ErrorResponse(asked, error, stackTrace));
        return;
    }
    _toServer.add(message);
  }

  void _answer(int id, Message Function(int askedId) make) {
    final opening = _openings.remove(id)!;
    opening.asked._toServer.add(make(opening.request.id));
  }

  void fromServer(Object? message) {
    switch (message) {
      case SuccessResponse(requestId: final id, response: final response):
        final begun = _beginning.remove(id);
        if (begun != null) {
          final executor = (response as PrimitiveResponsePayload).message;
          _open[executor as int] = begun;
          // Begun for a page that has gone in the meantime.
          if (_gone) _end(executor);
        }
        final ended = _ending.remove(id);
        if (ended != null) _open.remove(ended);
      case ErrorResponse(requestId: final id):
      case CancelledResponse(requestId: final id):
        _beginning.remove(id);
        final ended = _ending.remove(id);
        // A commit that failed is still open: the page would roll it back.
        if (ended != null && _gone) _end(ended);
      case Request(id: final id, payload: RunBeforeOpen()):
        final opening = _Opening(this, message);
        if (_gone) {
          _all._handOver(opening);
        } else {
          _openings[id] = opening;
          _toPage.add(message);
        }
        return;
    }
    if (!_gone) _toPage.add(message);
  }

  /// Takes on [opening], which another page left behind.
  void finish(_Opening opening) {
    final id = _nextOwnId++;
    _openings[id] = opening;
    _toPage.add(Request(id, opening.request.payload));
  }

  void _leave({bool handOver = true}) {
    if (_gone) return;
    _gone = true;
    _all._pages.remove(this);
    // What is being ended already is left to end; see [fromServer].
    final ending = _ending.values.toSet();
    for (final executor in _open.keys.toList().reversed) {
      if (!ending.contains(executor)) _end(executor);
    }
    final openings = _openings.values.toList();
    _openings.clear();
    if (handOver) openings.forEach(_all._handOver);
  }

  void _end(int executor) {
    final how = _open[executor] == NestedExecutorControl.startExclusive
        ? NestedExecutorControl.endExclusive
        : NestedExecutorControl.rollback;
    _open.remove(executor);
    _toServer
        .add(Request(_nextOwnId++, RunNestedExecutorControl(how, executor)));
  }
}
