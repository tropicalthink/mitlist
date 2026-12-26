part of 'list_repository.dart';

/// What live events said of one list's lines that is not written down yet:
/// gathered for a moment, so a burst is one write and one redraw, or kept
/// while a queued change of this device covers it.
class _ListNews {
  _ListNews(this.since);

  final DatabaseMoment since;
  final Map<String, ListItem> lines = {};

  /// Lines no longer there, with the version they went at (null: nothing is
  /// left of them).
  final Map<String, int?> gone = {};

  void add(ListItem line) {
    if (gone.containsKey(line.id)) {
      final went = gone[line.id];
      if (went != null && went >= line.version!) return;
      gone.remove(line.id);
    }
    final known = lines[line.id];
    if (known == null || known.version! <= line.version!) lines[line.id] = line;
  }

  void remove(String id, int? version) {
    final known = lines[id];
    if (known != null && version != null && known.version! > version) return;
    lines.remove(id);
    gone[id] = version;
  }
}

/// Lists kept in step without asking for what the device holds already
/// (contracts/live): what an event says is written down as it is, and one
/// question answers every list of the household that changed.
///
/// Which of two copies of a line is the later one is told by their versions,
/// never by which came in last. Whatever that cannot settle is read.
extension _LiveLists on ListRepository {
  /// Whether [event] comes after every one heard before. One that does not (it
  /// was doubled, or overtaken) says how things were at a time nobody can
  /// tell: the list is read instead.
  bool _inOrder(SseEvent event) {
    final order = event.order;
    if (order == null) return true;
    if (order <= (_lastHeard[event.groupId] ?? 0)) return false;
    _lastHeard[event.groupId] = order;
    return true;
  }

  /// Takes over what [event] says. False when there is something to ask.
  bool _hear(SseEvent event) {
    final contents = event.contents;
    if (contents == null) return false;
    final List<ListItem> lines;
    final List<({String id, int? version})> gone;
    final List<ItemList> lists;
    List<Map<String, dynamic>> all(String key) =>
        ((contents[key] as List?) ?? const [])
            .cast<Map<String, dynamic>>()
            .toList();
    try {
      lines = all('items').map(ListItem.fromJson).toList();
      gone = [
        for (final item in all('gone'))
          (
            id: item['id'] as String,
            version: switch (item['updated_at']) {
              final String at => ListItem.serverMicros(at),
              _ => null,
            },
          ),
      ];
      lists = all('lists').map(ItemList.fromJson).toList();
    } catch (_) {
      return false;
    }
    final goneFrom = event.payload['list_id'];
    if (gone.isNotEmpty && goneFrom is! String) return false;
    ListRepository._noteInkMakers(lines);
    _ListNews newsOf(String listId) => _news[listId] ??= _ListNews(_db.moment);
    for (final line in lines) {
      newsOf(line.listId).add(line);
    }
    for (final (:id, :version) in gone) {
      newsOf(goneFrom as String).remove(id, version);
    }
    for (final listId in {
      for (final line in lines) line.listId,
      if (gone.isNotEmpty) goneFrom as String,
    }) {
      _writeNewsSoon(listId);
    }
    if (lists.isNotEmpty) {
      unawaited(_writeListNews(event.groupId, lists,
              own: event.payload['client_id'] == listSyncClientId)
          .catchError((Object _) => _readListsSoon(event.groupId)));
    }
    return true;
  }

  Future<void> _writeNews(String listId) async {
    try {
      await _db.transaction(() => _writeNewsNow(listId));
    } catch (_) {
      _news.remove(listId);
      _readItemsSoon(listId);
    }
  }

  Future<void> _writeNewsNow(String listId) async {
    final news = _news[listId];
    if (news == null) return;
    if (!_db.isCurrent(news.since) || !_itemsFetched.contains(listId)) {
      // Someone else's, or of a list this device has only the first lines of.
      _news.remove(listId);
      if (_db.isCurrent(news.since)) _readItemsSoon(listId);
      return;
    }
    final pending = await _pendingListWrites(listId, _db.moment);
    final rows = {
      for (final row in await _db.getItemsByListOnce(listId)) row.id: row,
    };
    final write = <ListItemsTableCompanion>[];
    final delete = <String>[];
    var added = false;

    for (final MapEntry(key: id, value: version) in news.gone.entries) {
      _wentAt[id] = version;
      final row = rows[id];
      final have = row?.serverVersion;
      // Put back since, here (the restore is still queued) or by anyone.
      if (row == null ||
          pending.restored.contains(id) ||
          version != null && have != null && have > version) {
        continue;
      }
      _deletedElsewhere[id] = _asked;
      delete.add(id);
      rows.remove(id);
    }
    news.gone.clear();

    final unanswered = [...pending.unanswered];
    for (var line in [...news.lines.values]) {
      final row = rows[line.id];
      final have = row?.serverVersion;
      if (have != null &&
          (have > line.version! ||
              have == line.version && row!.serverTag == line.tag)) {
        news.lines.remove(line.id);
        continue;
      }
      if (_wentAt.containsKey(line.id)) {
        final went = _wentAt[line.id];
        if (went != null && went >= line.version!) {
          news.lines.remove(line.id);
          continue;
        }
        _wentAt.remove(line.id);
      }
      if (row != null &&
          line.canonicalItemId == null &&
          ListRepository._sameItemWords(row.name, line.name)) {
        // As a refresh does ([_reconcileListItemsNow]).
        line = _withCanonicalItemId(line, row.canonicalItemId);
      }
      // What a queued change of ours covers stays in the news until that is
      // answered: then the versions tell which of the two came later.
      if (pending.itemIds.contains(line.id)) {
        final fields = pending.editedFields[line.id];
        if (row != null && fields != null) {
          write.add(_toListItemsRow(ListRepository._withLocalFields(line,
              _toListItem(row), {...fields, if (pending.reorders) 'position'},
              keepVersion: pending.waiting.contains(line.id))));
        }
        continue;
      }
      if (pending.clearsAll || pending.clearsChecked && line.checked) continue;
      if (row == null) {
        final mine = ListRepository._twinIn(unanswered, line, rows);
        if (mine >= 0) {
          unanswered.removeAt(mine);
          continue;
        }
        if (_wasRemovedHere(line.id)) {
          // From before that, or put back since.
          news.lines.remove(line.id);
          _readItemsSoon(listId);
          continue;
        }
        added = true;
      } else if (pending.reorders && row.position != line.position) {
        // A new order leaves no version to tell by: read once ours is there.
        line = _withPosition(line, row.position);
        _owedRefresh.add(listId);
      }
      write.add(_toListItemsRow(line));
      news.lines.remove(line.id);
    }
    if (news.lines.isEmpty) _news.remove(listId);
    if (write.isEmpty && delete.isEmpty) return;

    if (write.isNotEmpty) await _db.upsertListItemsRows(write);
    await _db.deleteListItemsByIds(delete);
    // An answer to an earlier question that says something else is asked for
    // again ([_reconcileListItems]).
    _itemsLandedAt[listId] = _asked;
    if (added && !pending.reorders) {
      final now = await _db.getItemsByListOnce(listId);
      await _putBelow(
        now.where((row) =>
            row.serverVersion == null && pending.itemIds.contains(row.id)),
        now
            .where((row) => row.serverVersion != null)
            .fold(-1, (last, row) => max(last, row.position)),
      );
    }
    await _patchListPreviewFromLocalItems(listId);
  }

  /// Whether this device (or another tab) took [itemId] off its list and the
  /// server knows.
  bool _wasRemovedHere(String itemId) =>
      _clearedHere.contains(itemId) ||
      _db.answeredSince((answered: 0, user: _db.moment.user)).any(
          (op) => op.type == 'deleteItem' && op.entityId == itemId);

  /// Lists as an event has them: made, renamed or put away by a housemate, or
  /// the echo of a change made here ([own]).
  Future<void> _writeListNews(String groupId, List<ItemList> lists,
          {required bool own}) =>
      _db.transaction(() async {
        final since = _db.moment;
        final changes = await _pendingListChanges(since);
        // Lists a change made here has reached the server for: an event may
        // be from before that.
        final settled = {
          for (final op
              in _db.answeredSince((answered: 0, user: _db.moment.user)))
            if (const {'updateList', 'archiveList', 'deleteList'}
                .contains(op.type))
              resolveListId(op.entityId ?? ''),
        };
        final asked = ++_asked;
        for (final list in lists) {
          final row = await _listRow(list.id);
          if (row == null && list.isArchived) continue;
          if (own || settled.contains(list.id)) {
            if (row == null && own && changes.unanswered.isNotEmpty) {
              continue; // Its create is about to be answered.
            }
            if (row == null ||
                list.isArchived ||
                row.name != list.name ||
                row.type != list.type) {
              if (!changes.edited.contains(list.id) &&
                  !changes.removed.contains(list.id)) {
                _readListsSoon(groupId);
              }
              continue;
            }
          }
          // Its lines first: a card counts them.
          await _writeNewsNow(list.id);
          // What a refresh still on its way says is from before this.
          _answers.overtake('lists:$groupId:0');
          if (list.isArchived) {
            _deletedElsewhere[list.id] = asked;
            await (_db.delete(_db.listsTable)
                  ..where((t) => t.id.equals(list.id)))
                .go();
            continue;
          }
          if (list.itemCount == 0 && row == null) {
            // New, and empty: this is all of it.
            _itemsFetched.add(list.id);
          }
          await _db.upsertListsRows(await _mergePendingListChanges(
              [list], changes,
              asked: asked, since: since));
          if (_itemsFetched.contains(list.id)) {
            await _patchListPreviewFromLocalItems(list.id);
          }
        }
      });

  /// Asks for every list of [groupId] at once, with the lines of those that
  /// are not here as the server has them. Null when the server cannot say.
  Future<int?> _syncLists(String groupId, Asked question) async {
    final since = _db.moment;
    final asked = ++_asked;
    final held = await _db.listTagSums(groupId);
    held.removeWhere(
        (id, _) => _owedRefresh.contains(id) || _news.containsKey(id));
    final answer = await ResponseCacheInterceptor.liveOnly(
        () => _remote.syncLists(groupId, held.values));
    if (answer == null) return null;
    final lists = [for (final synced in answer) synced.list];
    final whole = <String>{
      for (final (:list, :items, :later) in answer)
        if (items != null || !later && held.containsKey(list.id)) list.id,
    };
    var taken = false;
    await _askReceiptInk();
    // One transaction, as for [_refreshLists].
    await _db.transaction(() async {
      if (!_answers.takes('lists:$groupId:0', question, answer: lists)) return;
      taken = true;
      _listsLanded[groupId] = asked;
      final changes = await _pendingListChanges(since);
      final rows = await _mergePendingListChanges(lists, changes,
          asked: asked, since: since, brought: whole);
      await _db.upsertListsRows(rows);
      final shown = {for (final row in rows) row.id.value};
      whole.retainAll(shown);
      for (final (:list, :items, later: _) in answer) {
        if (items == null || !shown.contains(list.id)) continue;
        ListRepository._noteInkMakers(items);
        await _reconcileListItems(list.id, items, since: since, asked: asked);
      }
      if (_db.answeredSince(since).any((op) => op.type == 'updateList')) {
        _readListsSoon(groupId);
      }
      if (answer.length < _allLists) {
        await _db.deleteListsForGroupExcluding(
          groupId,
          {...lists.map((l) => l.id), ...changes.created},
        );
      }
    });
    if (taken && _db.isCurrent(since)) {
      _unread.remove(groupId);
      for (final (:list, items: _, :later) in answer) {
        if (later && _itemsFetched.contains(list.id)) _readItemsSoon(list.id);
      }
      _itemsFetched.addAll(whole);
    }
    return answer.length;
  }

  /// How many lists one answer holds at most.
  static const int _allLists = 200;
}
