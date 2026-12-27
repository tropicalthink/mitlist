import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../l10n/app_localizations.dart';
import '../models/chore_models.dart';
import '../models/cleaning_models.dart';
import '../models/list_models.dart'
    show CreateListItemRequest, ItemList, ListItem, UpdateListItemRequest;
import '../providers/chore_provider.dart';
import '../providers/grocery_provider.dart' show canonicalLinkServiceProvider;
import '../providers/list_provider.dart';
import '../repositories/chore_repository.dart';
import '../repositories/list_repository.dart';
import '../services/scan/resolution/string_sim.dart' show normaliseText;
import '../utils/chore_day.dart';
import '../utils/chore_hints.dart';
import '../utils/chore_next_due.dart';
import '../utils/chore_turn.dart';
import '../utils/chore_words.dart';
import '../utils/cleaning_draft.dart';
import '../utils/friendly_error.dart';
import '../utils/loaded_prefs.dart';
import '../utils/silent_failure.dart';
import '../widgets/app_toast.dart';

/// What a person does with a chore and its turn, wherever they do it (the
/// Chores tab, its sheet, the calendar): written on the device first and
/// sent like any other change, each with one line that takes it back.
class ChoreActions {
  ChoreActions(
    this.context,
    this.ref, {
    required this.groupId,
    required this.people,
  });

  final BuildContext context;
  final WidgetRef ref;
  final String groupId;
  final ChorePeople people;

  AppLocalizations get _l10n => AppLocalizations.of(context)!;

  Future<ChoreRepository> get _repo => ref.read(choreRepositoryProvider.future);

  /// Runs [change]; one that cannot be written says [failed], or what went
  /// wrong.
  Future<bool> _write(
    Future<void> Function(ChoreRepository repo) change, {
    String Function(AppLocalizations l10n)? failed,
  }) async {
    try {
      await change(await _repo);
      return true;
    } catch (e, st) {
      reportSilentFailure(e, st);
      if (context.mounted) {
        AppToast.error(
            context, failed?.call(_l10n) ?? friendlyErrorMessage(e, _l10n));
      }
      return false;
    }
  }

  void _said(String message, VoidCallback onUndo, {bool haptic = true}) {
    if (context.mounted) {
      AppToast.undo(context, message: message, onUndo: onUndo, haptic: haptic);
    }
  }

  /// Done, by the reader or by [by], a housemate. Answers whether it is
  /// written; [onUndo] replaces what the toast's Undo does. [penned]: the
  /// reader's pen crosses it off on screen, and its haptic is the one.
  Future<bool> done(ChoreTurn turn,
      {String? by, VoidCallback? onUndo, bool penned = false}) async {
    final theirs = by != null && !people.isMe(by);
    final ok = await _write(
      (repo) => repo.completeOfflineFirst(turn.id,
          groupId: groupId, doneBy: theirs ? by : null),
      failed: (l) => l.choreFailedComplete,
    );
    if (!ok || !context.mounted) return ok;
    _said(
      theirs
          ? _l10n.choreToastDoneBy(turn.name, people.called(_l10n, by))
          : _l10n.choreDoneSnackbar(turn.name),
      onUndo ?? () => unawaited(undoLast(turn)),
      haptic: theirs || !penned,
    );
    return true;
  }

  /// Takes the last time it was done back: the one finished here, or the one
  /// [turnId] names. [announce] says so where nothing else on screen does.
  Future<void> undoLast(ChoreTurn turn,
      {String? turnId, bool announce = false}) async {
    final ok = await _write(
      (repo) =>
          repo.undoOfflineFirst(turn.id, groupId: groupId, turnId: turnId),
      failed: (l) => l.choreFailedUndo,
    );
    if (ok && announce && context.mounted) {
      AppToast.success(context, _l10n.choreUndoneSnackbar(turn.name));
    }
  }

  /// The turn moves to [day]; whose it is stays.
  Future<void> move(ChoreTurn turn, DateTime day) async {
    final before = turn.due;
    final ok = await _write(
      (repo) => repo.rescheduleOfflineFirst(turn.id, day, groupId: groupId),
      failed: (l) => l.choreFailedReschedule,
    );
    if (!ok || !context.mounted) return;
    _said(
      _l10n.choreToastMoved(turn.name, choreDay(_l10n, day)),
      () => unawaited(_write((repo) => repo.rescheduleOfflineFirst(
          turn.id, before ?? DateTime.now(),
          groupId: groupId))),
    );
  }

  /// Not this time: it comes back on its next occasion, still the same
  /// person's.
  static DateTime? nextTime(ChoreTurn turn, DateTime now) =>
      nextChoreDue(now, turn.chore, turnDue: turn.due);

  /// The turn goes to [to]; the reader taking it is `to == me`. Given in a
  /// sheet while it stands in the note ([canDrag]), the toast says once that
  /// it can be dragged there.
  Future<void> give(ChoreTurn turn, String to, {bool canDrag = false}) async {
    final from = turn.holder;
    final ok = await _write((repo) => repo.handTurnOfflineFirst(turn.id, to,
        groupId: groupId, me: people.me));
    if (!ok) return;
    final me = people.me;
    final tells = canDrag &&
        me != null &&
        !people.isMe(to) &&
        ChoreHints.takeDrag(
            loadedPrefs ?? await SharedPreferences.getInstance(), me);
    if (!context.mounted) return;
    final name = people.called(_l10n, to);
    final said = people.isMe(to)
        ? _l10n.choreToastTaken(turn.name)
        : tells
            ? _l10n.choreToastGivenDrag(turn.name, name)
            : _l10n.choreToastGiven(turn.name, name);
    if (from == null || from.isEmpty) {
      AppToast.success(context, said);
      return;
    }
    _said(
      said,
      () => unawaited(_write((repo) => repo.handTurnOfflineFirst(turn.id, from,
          groupId: groupId, me: people.me))),
    );
  }

  /// [a] and [b] change places in the week of [plan] that starts on [on].
  Future<bool> swap(CleaningPlan plan, DateTime on, String a, String b) async {
    final swap = CleaningSwap(id: const Uuid().v4(), weekOn: on, a: a, b: b);
    final ok = await _write(
        (repo) => repo.swapCleaningWeek(groupId, plan.id, swap.toJson()),
        failed: (l) => l.planFailed);
    if (!ok || !context.mounted) return ok;
    final other = people.isMe(a)
        ? b
        : people.isMe(b)
            ? a
            : null;
    _said(
      other == null
          ? _l10n.planSwapped(people.called(_l10n, a), people.called(_l10n, b))
          : _l10n.planSwappedYou(people.called(_l10n, other)),
      () => unawaited(_write((repo) =>
          repo.swapCleaningWeek(groupId, plan.id, swap.toJson(), undo: true))),
    );
    return true;
  }

  /// Makes the plan [draft] has written, or changes the one that runs.
  Future<bool> savePlan(CleaningDraft draft) async {
    final was = draft.was;
    Map<String, dynamic>? kept;
    final ok = await _write(
        (repo) async => kept = await repo.saveCleaningPlan(
            groupId, draft.id, draft.request,
            show: draft.show),
        failed: (l) => l.planFailed);
    if (!ok || !context.mounted) return ok;
    _said(
      was == null ? _l10n.planStarted : _l10n.planChanged,
      () => unawaited(_write((repo) async {
        if (was == null) {
          await repo.stopCleaningPlan(groupId, draft.id);
          return;
        }
        // What went out of it comes back as it was.
        await repo.saveCleaningPlan(groupId, draft.id, draft.undo, show: {
          ...draft.showBefore,
          if (kept?['kept'] case final areas?) 'kept': areas,
        });
        for (final chore in draft.taken) {
          await repo.setActiveOfflineFirst(chore, active: true);
        }
      }, failed: (l) => l.planFailed)),
    );
    return true;
  }

  /// The plan ends; the chores that went into it are the household's again.
  Future<bool> stopPlan(CleaningPlan plan) async {
    Map<String, dynamic>? kept;
    final ok = await _write(
        (repo) async => kept = await repo.stopCleaningPlan(groupId, plan.id),
        failed: (l) => l.planFailed);
    if (!ok || !context.mounted) return ok;
    if (kept case final kept?) {
      _said(
        _l10n.planStopped,
        () => unawaited(_write(
            (repo) => repo.startCleaningPlanAgain(groupId, plan.id, kept),
            failed: (l) => l.planFailed)),
      );
    }
    return true;
  }

  /// [part] of the chore [turn] is ticked, or to do again.
  Future<bool> tick(ChoreTurn turn, ChoreSubtask part, bool ticked) => _write(
      (repo) => repo.tickSubtaskOfflineFirst(turn.chore, part.id, ticked,
          me: people.me),
      failed: (l) => l.choreFailedUpdateSubtask);

  /// Off the household's plate without being forgotten, or back on it.
  Future<void> setPlanned(Chore chore, {required bool planned}) async {
    final ok = await _write(
        (repo) => repo.setActiveOfflineFirst(chore, active: planned));
    if (!ok || !context.mounted) return;
    _said(
      planned
          ? _l10n.choreToastTakenUp(chore.name)
          : _l10n.choreToastPutAway(chore.name),
      () => unawaited(_write(
          (repo) => repo.setActiveOfflineFirst(chore, active: !planned))),
    );
  }

  /// Deletes the chore; the person has confirmed it.
  Future<void> delete(Chore chore) => _write((repo) =>
      repo.deleteOfflineFirst(chore.id, groupId: groupId, name: chore.name));

  /// Answers the one change to the plan that was offered.
  Future<void> answer(Chore chore, ChoreOffer offer,
      {required bool yes}) async {
    final me = people.me;
    if (me == null) return;
    final ok = await _write(
        (repo) => repo.answerOfferOfflineFirst(chore, offer, yes: yes, me: me));
    if (!ok || !yes || !context.mounted) return;
    AppToast.success(context, _l10n.choreOfferTaken(chore.name));
  }

  /// A new day for everything that has waited, a little on each day.
  Future<void> startAgain(List<ChoreTurn> waiting) async {
    final days = spreadFromToday(
      [
        for (final t in waiting)
          if (t.due case final due?) (chore: t.chore, due: due),
      ],
      DateTime.now(),
    );
    final before = {for (final t in waiting) t.id: t.due};
    Future<bool> all(Map<String, DateTime?> to) => _write((repo) async {
          for (final MapEntry(key: id, value: day) in to.entries) {
            if (day == null) continue;
            await repo.rescheduleOfflineFirst(id, day, groupId: groupId);
          }
        }, failed: (l) => l.choreFailedReschedule);
    if (!await all(days) || !context.mounted) return;
    _said(
      _l10n.choreStartedAgain,
      () => unawaited(all({for (final id in days.keys) id: before[id]})),
    );
  }

  /// Puts [supply] on the household's shopping list, as a line that says it
  /// is for this chore (plans/072): the open list that has lines for it
  /// already, else the newest. One still waiting to be bought is left as it
  /// is, one ticked off comes back.
  Future<void> addSupply(Chore chore, String supply) async {
    final name = supply.trim();
    if (name.isEmpty) return;
    try {
      final choreId = (await _repo).resolveId(chore.id);
      final lists = await ref.read(listRepositoryProvider.future);
      final list = await _shoppingList(lists, choreId);
      if (list == null) {
        if (context.mounted) {
          AppToast.error(context, _l10n.choreCreateListFirst);
        }
        return;
      }
      final undo = await _putOn(lists, list, choreId, name);
      if (context.mounted) _said(_l10n.choreSupplyAdded(name, list.name), undo);
    } catch (e, st) {
      reportSilentFailure(e, st);
      if (context.mounted) {
        AppToast.error(context, _l10n.choreFailedAddSupplies);
      }
    }
  }

  Future<ItemList?> _shoppingList(ListRepository lists, String choreId) async {
    Future<List<ItemList>> open() async => [
          for (final l in await lists.getListsByGroupOnce(groupId))
            if (!l.isArchived && (l.type == 'shopping' || l.type == 'general'))
              l,
        ]..sort((a, b) => a.type == b.type
            ? b.createdAt.compareTo(a.createdAt)
            : a.type == 'shopping'
                ? -1
                : 1);
    var all = await open();
    if (all.isEmpty) {
      // Lists never opened on this device: ask the server once.
      try {
        await lists.refreshLists(groupId);
        all = await open();
      } catch (e, st) {
        reportSilentFailure(e, st);
      }
    }
    for (final list in all) {
      final items = await lists.getItemsByListOnce(list.id);
      if (items.any((i) => i.forChoreId == choreId)) return list;
    }
    return all.firstOrNull;
  }

  /// Returns what takes it off again.
  Future<VoidCallback> _putOn(
      ListRepository lists, ItemList list, String choreId, String name) async {
    final key = normaliseText(name);
    ListItem? there;
    for (final row in await lists.getItemsToMergeWith(list.id)) {
      if (normaliseText(row.name) != key) continue;
      if (there == null || there.checked && !row.checked) there = row;
    }
    if (there case final row?) {
      final link = row.forChoreId == null ? choreId : null;
      if (row.checked || link != null) {
        await lists.updateItemOfflineFirst(
          list.id,
          row.id,
          UpdateListItemRequest(
            checked: row.checked ? false : null,
            forChoreId: link,
          ),
        );
      }
      return () {
        if (!row.checked) return;
        unawaited(lists.updateItemOfflineFirst(
            list.id, row.id, const UpdateListItemRequest(checked: true)));
      };
    }
    String? canonicalItemId;
    try {
      await ref.read(grocerySeedProvider.future);
      // Linked like a typed item, so supplies feed restock and aisles.
      canonicalItemId = await ref
          .read(canonicalLinkServiceProvider)
          .resolveHighConfidence(name, groupId);
    } catch (e, st) {
      reportSilentFailure(e, st);
    }
    final made = await lists.createItemOfflineFirst(
      list.id,
      CreateListItemRequest(
        name: name,
        canonicalItemId: canonicalItemId,
        forChoreId: choreId,
      ),
      addedBy: people.me,
    );
    return () => unawaited(lists.deleteItemOfflineFirst(list.id, made.id));
  }
}
