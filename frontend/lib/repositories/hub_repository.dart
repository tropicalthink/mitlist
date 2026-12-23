import 'dart:convert';

import 'package:intl/intl.dart';

import '../models/activity_models.dart';
import '../models/group_models.dart';
import '../models/home_models.dart';
import '../models/recipe_models.dart';
import '../repositories/recipe_repository.dart';
import 'group_repository.dart';
import 'meal_plan_repository.dart';
import 'outbox_error_classifier.dart';
import 'pinwall_repository.dart';
import 'server_answers.dart';
import '../services/activity_service.dart';
import '../services/group_service.dart';
import '../services/home_service.dart';
import '../services/response_cache_interceptor.dart';
import '../storage/app_database.dart';

/// The notes GET /home carries at most: the server's newest 50
/// (HomeService). Fewer means Home has the whole board.
const homePinwallLimit = 50;

class HubRepository {
  final AppDatabase _db;
  final GroupService _groups;
  final ActivityService _activity;
  final HomeService _home;
  final RecipeRepository _recipes;
  late final _answers = ServerAnswers(_db);

  HubRepository({
    required AppDatabase db,
    required GroupService groups,
    required ActivityService activity,
    required HomeService home,
    required RecipeRepository recipes,
  })  : _db = db,
        _groups = groups,
        _activity = activity,
        _home = home,
        _recipes = recipes;

  Stream<Group?> watchGroup(String groupId) {
    return _db
        .watchHubGroup(groupId)
        .map((row) => _decodeGroup(row?.groupJson));
  }

  Future<Group?> getGroupOnce(String groupId) async {
    final row = await _db.getHubGroupOnce(groupId);
    return _decodeGroup(row?.groupJson);
  }

  Stream<(List<ActivityLogModel> activities, bool hadError)> watchActivities(
      String groupId) {
    return _db.watchHubActivities(groupId).map((row) {
      if (row == null) return (const <ActivityLogModel>[], false);
      return (_decodeActivities(row.activitiesJson), row.hadError);
    });
  }

  Future<(List<ActivityLogModel> activities, bool hadError)> getActivitiesOnce(
      String groupId) async {
    final row = await _db.getHubActivitiesOnce(groupId);
    if (row == null) return (const <ActivityLogModel>[], false);
    return (_decodeActivities(row.activitiesJson), row.hadError);
  }

  Future<void> refresh(String groupId, {int activityLimit = 10}) async {
    try {
      final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
      // Live only (the service also marks the request): this aggregate is
      // written into Drift, and a stale offline body would roll it back.
      await _answers.save(
          const [
            GroupRepository.updateGroupOp,
            ...PinwallRepository.opTypes,
            ...MealPlanRepository.opTypes,
          ],
          () => ResponseCacheInterceptor.liveOnly(
              () => _home.getSnapshot(groupId, date: today)),
          (answer, asked) => _cacheSnapshot(groupId, today, answer, asked));
      return;
    } catch (e) {
      // Offline: the fallback pair would fail the same way, or worse, be
      // answered from the response cache with data older than what Home
      // already holds. Let the caller keep painting its caches.
      if (classifyOutboxError(e) == OutboxErrorDisposition.unreachable) {
        rethrow;
      }
      // Older/self-hosted servers may not expose the aggregate yet. Keep the
      // established pair of requests as a compatibility fallback.
    }

    final asked = _answers.ask();
    var activityError = false;
    final results = await Future.wait<Object>([
      _groups.getGroup(groupId),
      _activity
          .listActivityLogs(groupId, limit: activityLimit, offset: 0)
          .catchError((_) {
        activityError = true;
        return <ActivityLogModel>[];
      }),
    ]);
    final activities = results[1] as List<ActivityLogModel>;
    await _db.transaction(() async {
      if (_answers.takes(GroupRepository.homeKey(groupId), asked)) {
        final group =
            await GroupRepository.withPendingEdits(_db, results[0] as Group);
        await _db.upsertHubGroup(
            groupId: groupId, groupJson: jsonEncode(group.toJson()));
      }
      if (!_answers.takes('home:$groupId', asked)) return;
      await _db.upsertHubActivities(
        groupId: groupId,
        activitiesJson: jsonEncode(activities.map((a) => a.toJson()).toList()),
        hadError: activityError,
      );
    });
  }

  Future<void> _cacheSnapshot(
    String groupId,
    String today,
    HomeSnapshot snapshot,
    Asked asked,
  ) async {
    await _db.transaction(() async {
      if (!_answers.takes('home:$groupId', asked, answer: [
        snapshot.group,
        snapshot.activities,
        snapshot.pinwallPosts,
        [for (final meal in snapshot.todayMeals) meal.plan],
      ])) {
        return;
      }
      // Writes still queued offline (a household rename, notes pinned or
      // moved) go back on top of the server's answer; see
      // [PinwallRepository.withPendingWrites].
      if (_answers.takes(GroupRepository.homeKey(groupId), asked)) {
        final group =
            await GroupRepository.withPendingEdits(_db, snapshot.group);
        await _db.upsertHubGroup(
          groupId: groupId,
          groupJson: jsonEncode(group.toJson()),
        );
      }
      await _db.upsertHubActivities(
        groupId: groupId,
        activitiesJson:
            jsonEncode(snapshot.activities.map((a) => a.toJson()).toList()),
        hadError: snapshot.activityError,
      );
      if (!snapshot.pinwallError &&
          _answers.takes(PinwallRepository.answerKey(groupId), asked)) {
        // Home carries only the newest notes; the board's older ones stay.
        final cached = await _db.getPinwallPostsOnce(groupId);
        final merged = PinwallRepository.mergeNewestPosts(
          [
            if (cached != null)
              for (final e in jsonDecode(cached.postsJson) as List)
                (e as Map).cast<String, dynamic>(),
          ],
          [for (final post in snapshot.pinwallPosts) post.toJson()],
          complete: snapshot.pinwallPosts.length < homePinwallLimit,
        );
        await _db.upsertPinwallPosts(
          groupId: groupId,
          postsJson: jsonEncode(
              await PinwallRepository.withPendingWrites(_db, groupId, merged)),
        );
      }
      if (!snapshot.todayMealError &&
          _answers.takes(
              MealPlanRepository.answerKey(groupId, '${today}_$today'),
              asked)) {
        await _db.upsertMealPlanRange(
          groupId: groupId,
          rangeKey: '${today}_$today',
          plansJson: jsonEncode(
              snapshot.todayMeals.map((meal) => meal.plan.toJson()).toList()),
        );
      }
    });
    await _recipes.cacheRecipes(
      snapshot.todayMeals.map((meal) => meal.recipe).whereType<Recipe>(),
      asked: asked,
    );
  }

  Group? _decodeGroup(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      return Group.fromJson((jsonDecode(raw) as Map).cast<String, dynamic>());
    } catch (_) {
      return null;
    }
  }

  List<ActivityLogModel> _decodeActivities(String raw) {
    if (raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((m) => ActivityLogModel.fromJson(m.cast<String, dynamic>()))
          .toList();
    } catch (_) {
      return const [];
    }
  }
}
