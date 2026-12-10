import 'dart:convert';

import 'package:intl/intl.dart';

import '../models/activity_models.dart';
import '../models/group_models.dart';
import '../models/home_models.dart';
import '../models/recipe_models.dart';
import '../repositories/recipe_repository.dart';
import 'group_repository.dart';
import 'outbox_error_classifier.dart';
import 'pinwall_repository.dart';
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
      final snapshot = await ResponseCacheInterceptor.liveOnly(
          () => _home.getSnapshot(groupId, date: today));
      await _cacheSnapshot(groupId, today, snapshot);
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
    final group =
        await GroupRepository.withPendingEdits(_db, results[0] as Group);
    final activities = results[1] as List<ActivityLogModel>;
    await _db.upsertHubGroup(
        groupId: groupId, groupJson: jsonEncode(group.toJson()));
    await _db.upsertHubActivities(
      groupId: groupId,
      activitiesJson: jsonEncode(activities
          .map((a) => {
                'id': a.id,
                'group_id': a.groupId,
                'user_id': a.userId,
                'user_name': a.userName,
                'action': a.action,
                'entity_type': a.entityType,
                'entity_id': a.entityId,
                'title': a.title,
                'context': a.context,
                'metadata': a.metadata,
                'created_at': a.createdAt.toIso8601String(),
              })
          .toList()),
      hadError: activityError,
    );
  }

  Future<void> _cacheSnapshot(
    String groupId,
    String today,
    HomeSnapshot snapshot,
  ) async {
    await _db.transaction(() async {
      // Writes still queued offline (a household rename, notes pinned or
      // moved) go back on top of the server's answer; see
      // [PinwallRepository.withPendingWrites].
      final group = await GroupRepository.withPendingEdits(_db, snapshot.group);
      await _db.upsertHubGroup(
        groupId: groupId,
        groupJson: jsonEncode(group.toJson()),
      );
      await _db.upsertHubActivities(
        groupId: groupId,
        activitiesJson:
            jsonEncode(snapshot.activities.map(_activityToJson).toList()),
        hadError: snapshot.activityError,
      );
      if (!snapshot.pinwallError) {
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
      if (!snapshot.todayMealError) {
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
    );
  }

  Map<String, dynamic> _activityToJson(ActivityLogModel activity) => {
        'id': activity.id,
        'group_id': activity.groupId,
        'user_id': activity.userId,
        'user_name': activity.userName,
        'action': activity.action,
        'entity_type': activity.entityType,
        'entity_id': activity.entityId,
        'title': activity.title,
        'context': activity.context,
        'metadata': activity.metadata,
        'created_at': activity.createdAt.toIso8601String(),
      };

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
