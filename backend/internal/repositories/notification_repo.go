package repositories

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/trip"
)

// NotificationRepository provides data access for notifications and preferences.
type NotificationRepository struct {
	db DBTX
}

// NewNotificationRepository creates a new NotificationRepository.
func NewNotificationRepository(db DBTX) *NotificationRepository {
	return &NotificationRepository{db: db}
}

// CreateNotification inserts a new notification and returns it with generated fields.
func (r *NotificationRepository) CreateNotification(ctx context.Context, n *models.Notification) error {
	query := `
		INSERT INTO notifications (id, user_id, group_id, type, title, body, data, is_read, read_at, created_at)
		VALUES ($1, $2, NULLIF($3, '00000000-0000-0000-0000-000000000000'::uuid), $4, $5, $6, $7, $8, $9, $10)
		RETURNING id, user_id, COALESCE(group_id, '00000000-0000-0000-0000-000000000000'::uuid), type, title, body, data, is_read, read_at, created_at
	`
	return r.db.QueryRow(ctx, query,
		n.ID, n.UserID, n.GroupID, n.Type, n.Title, n.Body, n.Data, n.IsRead, n.ReadAt, n.CreatedAt,
	).Scan(&n.ID, &n.UserID, &n.GroupID, &n.Type, &n.Title, &n.Body, &n.Data, &n.IsRead, &n.ReadAt, &n.CreatedAt)
}

// GetNotificationByID retrieves a notification by its ID.
func (r *NotificationRepository) GetNotificationByID(ctx context.Context, id uuid.UUID) (*models.Notification, error) {
	query := `
		SELECT id, user_id, COALESCE(group_id, '00000000-0000-0000-0000-000000000000'::uuid), type, title, body, data, is_read, read_at, created_at
		FROM notifications
		WHERE id = $1
	`
	var n models.Notification
	err := r.db.QueryRow(ctx, query, id).Scan(
		&n.ID, &n.UserID, &n.GroupID, &n.Type, &n.Title, &n.Body, &n.Data, &n.IsRead, &n.ReadAt, &n.CreatedAt,
	)
	if err != nil {
		if err == pgx.ErrNoRows {
			return nil, fmt.Errorf("notification not found: %w", err)
		}
		return nil, err
	}
	return &n, nil
}

// inCurrentHousehold keeps a notification of the reader ($1) when it belongs
// to no household or to one they still live in: a household they left is no
// longer theirs to open. A household deleted before its notifications went
// with it (DeleteGroup) left them with no group_id, still named in data.
const inCurrentHousehold = `(CASE WHEN notifications.group_id IS NULL
			THEN COALESCE(notifications.data->>'group_id', '') IN ('', '00000000-0000-0000-0000-000000000000')
			ELSE EXISTS (
				SELECT 1 FROM group_memberships gm
				WHERE gm.group_id = notifications.group_id AND gm.user_id = $1 AND gm.left_at IS NULL) END)`

// ListNotificationsByUser lists notifications for a user, newest first.
func (r *NotificationRepository) ListNotificationsByUser(ctx context.Context, userID uuid.UUID, limit, offset int) ([]models.Notification, error) {
	if limit <= 0 {
		limit = 50
	}
	if limit > 500 {
		limit = 500
	}
	query := `
		SELECT id, user_id, COALESCE(group_id, '00000000-0000-0000-0000-000000000000'::uuid), type, title, body, data, is_read, read_at, created_at
		FROM notifications
		WHERE user_id = $1 AND ` + inCurrentHousehold + `
		ORDER BY created_at DESC, id DESC
		LIMIT $2 OFFSET $3
	`
	rows, err := r.db.Query(ctx, query, userID, limit, offset)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var notifications []models.Notification
	for rows.Next() {
		var n models.Notification
		if err := rows.Scan(
			&n.ID, &n.UserID, &n.GroupID, &n.Type, &n.Title, &n.Body, &n.Data, &n.IsRead, &n.ReadAt, &n.CreatedAt,
		); err != nil {
			return nil, err
		}
		notifications = append(notifications, n)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	return notifications, nil
}

// ListNotificationsByUserAndGroups applies the household allow-list carried by
// a long-lived integration credential at the query boundary.
func (r *NotificationRepository) ListNotificationsByUserAndGroups(ctx context.Context, userID uuid.UUID, groupIDs []uuid.UUID, limit, offset int) ([]models.Notification, error) {
	if limit <= 0 {
		limit = 50
	}
	if limit > 500 {
		limit = 500
	}
	rows, err := r.db.Query(ctx, `
		SELECT id, user_id, COALESCE(group_id, '00000000-0000-0000-0000-000000000000'::uuid), type, title, body, data, is_read, read_at, created_at
		FROM notifications
		WHERE user_id = $1 AND group_id = ANY($2::uuid[])
		ORDER BY created_at DESC, id DESC
		LIMIT $3 OFFSET $4
	`, userID, groupIDs, limit, offset)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var notifications []models.Notification
	for rows.Next() {
		var n models.Notification
		if err := rows.Scan(
			&n.ID, &n.UserID, &n.GroupID, &n.Type, &n.Title, &n.Body, &n.Data, &n.IsRead, &n.ReadAt, &n.CreatedAt,
		); err != nil {
			return nil, err
		}
		notifications = append(notifications, n)
	}
	return notifications, rows.Err()
}

// ListNotificationsByUserBefore performs stable keyset pagination. The ID
// tie-breaker prevents skips when multiple rows have the same created_at.
func (r *NotificationRepository) ListNotificationsByUserBefore(ctx context.Context, userID uuid.UUID, before time.Time, beforeID uuid.UUID, limit int) ([]models.Notification, error) {
	if limit <= 0 {
		limit = 50
	}
	if limit > 500 {
		limit = 500
	}
	rows, err := r.db.Query(ctx, `
		SELECT id, user_id, COALESCE(group_id, '00000000-0000-0000-0000-000000000000'::uuid), type, title, body, data, is_read, read_at, created_at
		FROM notifications
		WHERE user_id = $1 AND (created_at, id) < ($2, $3) AND `+inCurrentHousehold+`
		ORDER BY created_at DESC, id DESC
		LIMIT $4
	`, userID, before, beforeID, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var notifications []models.Notification
	for rows.Next() {
		var n models.Notification
		if err := rows.Scan(
			&n.ID, &n.UserID, &n.GroupID, &n.Type, &n.Title, &n.Body, &n.Data, &n.IsRead, &n.ReadAt, &n.CreatedAt,
		); err != nil {
			return nil, err
		}
		notifications = append(notifications, n)
	}
	return notifications, rows.Err()
}

func (r *NotificationRepository) ListNotificationsByUserAndGroupsBefore(ctx context.Context, userID uuid.UUID, groupIDs []uuid.UUID, before time.Time, beforeID uuid.UUID, limit int) ([]models.Notification, error) {
	if limit <= 0 {
		limit = 50
	}
	if limit > 500 {
		limit = 500
	}
	rows, err := r.db.Query(ctx, `
		SELECT id, user_id, COALESCE(group_id, '00000000-0000-0000-0000-000000000000'::uuid), type, title, body, data, is_read, read_at, created_at
		FROM notifications
		WHERE user_id = $1 AND group_id = ANY($2::uuid[]) AND (created_at, id) < ($3, $4)
		ORDER BY created_at DESC, id DESC
		LIMIT $5
	`, userID, groupIDs, before, beforeID, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var notifications []models.Notification
	for rows.Next() {
		var n models.Notification
		if err := rows.Scan(
			&n.ID, &n.UserID, &n.GroupID, &n.Type, &n.Title, &n.Body, &n.Data, &n.IsRead, &n.ReadAt, &n.CreatedAt,
		); err != nil {
			return nil, err
		}
		notifications = append(notifications, n)
	}
	return notifications, rows.Err()
}

// CountUnreadNotifications returns the canonical unread inbox count for a user.
func (r *NotificationRepository) CountUnreadNotifications(ctx context.Context, userID uuid.UUID) (int, error) {
	var count int
	err := r.db.QueryRow(ctx, `
		SELECT COUNT(*)
		FROM notifications
		WHERE user_id = $1 AND is_read = false AND `+inCurrentHousehold+`
	`, userID).Scan(&count)
	return count, err
}

func (r *NotificationRepository) CountUnreadNotificationsByGroups(ctx context.Context, userID uuid.UUID, groupIDs []uuid.UUID) (int, error) {
	var count int
	err := r.db.QueryRow(ctx, `
		SELECT COUNT(*)
		FROM notifications
		WHERE user_id = $1 AND group_id = ANY($2::uuid[]) AND is_read = false
	`, userID, groupIDs).Scan(&count)
	return count, err
}

// MarkAsRead marks a single notification as read.
func (r *NotificationRepository) MarkAsRead(ctx context.Context, id uuid.UUID) error {
	query := `
		UPDATE notifications
		SET is_read = true, read_at = NOW()
		WHERE id = $1
	`
	cmd, err := r.db.Exec(ctx, query, id)
	if err != nil {
		return err
	}
	if cmd.RowsAffected() == 0 {
		return notFound("notification")
	}
	return nil
}

// MarkAllAsRead marks a user's notifications read: those created at or
// before before, or all of them when before is nil.
func (r *NotificationRepository) MarkAllAsRead(ctx context.Context, userID uuid.UUID, before *time.Time) error {
	query := `
		UPDATE notifications
		SET is_read = true, read_at = NOW()
		WHERE user_id = $1 AND is_read = false
		  AND ($2::timestamptz IS NULL OR created_at <= $2)
	`
	_, err := r.db.Exec(ctx, query, userID, before)
	return err
}

func (r *NotificationRepository) MarkAllAsReadByGroups(ctx context.Context, userID uuid.UUID, groupIDs []uuid.UUID, before *time.Time) error {
	_, err := r.db.Exec(ctx, `
		UPDATE notifications
		SET is_read = true, read_at = NOW()
		WHERE user_id = $1 AND group_id = ANY($2::uuid[]) AND is_read = false
		  AND ($3::timestamptz IS NULL OR created_at <= $3)
	`, userID, groupIDs, before)
	return err
}

// DeleteNotification removes a notification by ID.
func (r *NotificationRepository) DeleteNotification(ctx context.Context, id uuid.UUID) error {
	query := `DELETE FROM notifications WHERE id = $1`
	cmd, err := r.db.Exec(ctx, query, id)
	if err != nil {
		return err
	}
	if cmd.RowsAffected() == 0 {
		return notFound("notification")
	}
	return nil
}

// GetPreference retrieves notification preferences for a user and group.
func (r *NotificationRepository) GetPreference(ctx context.Context, userID, groupID uuid.UUID) (*models.NotificationPreference, error) {
	query := `
		SELECT id, user_id, group_id, chore_due, chore_due_day_of, list_item_added,
			expense_created, meal_plan_changed, weekly_digest, pinwall_reminder, push_enabled, email_enabled, created_at, updated_at
		FROM notification_preferences
		WHERE user_id = $1 AND group_id = $2
	`
	var p models.NotificationPreference
	err := r.db.QueryRow(ctx, query, userID, groupID).Scan(
		&p.ID, &p.UserID, &p.GroupID, &p.ChoreDue, &p.ChoreDueDayOf, &p.ListItemAdded,
		&p.ExpenseCreated, &p.MealPlanChanged, &p.WeeklyDigest, &p.PinwallReminder, &p.PushEnabled, &p.EmailEnabled,
		&p.CreatedAt, &p.UpdatedAt,
	)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return nil, fmt.Errorf("notification preference not found: %w", err)
		}
		return nil, err
	}
	return &p, nil
}

// GetPreferencesByUser retrieves all notification preferences for a user across groups.
func (r *NotificationRepository) GetPreferencesByUser(ctx context.Context, userID uuid.UUID) ([]models.NotificationPreference, error) {
	query := `
		SELECT id, user_id, group_id, chore_due, chore_due_day_of, list_item_added,
			expense_created, meal_plan_changed, weekly_digest, pinwall_reminder, push_enabled, email_enabled, created_at, updated_at
		FROM notification_preferences
		WHERE user_id = $1
		ORDER BY group_id ASC
	`
	rows, err := r.db.Query(ctx, query, userID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var prefs []models.NotificationPreference
	for rows.Next() {
		var p models.NotificationPreference
		if err := rows.Scan(
			&p.ID, &p.UserID, &p.GroupID, &p.ChoreDue, &p.ChoreDueDayOf, &p.ListItemAdded,
			&p.ExpenseCreated, &p.MealPlanChanged, &p.WeeklyDigest, &p.PinwallReminder, &p.PushEnabled, &p.EmailEnabled,
			&p.CreatedAt, &p.UpdatedAt,
		); err != nil {
			return nil, err
		}
		prefs = append(prefs, p)
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	return prefs, nil
}

// GetPreferencesByGroup retrieves notification preferences for all members of a group.
func (r *NotificationRepository) GetPreferencesByGroup(ctx context.Context, groupID uuid.UUID) (map[uuid.UUID]*models.NotificationPreference, error) {
	query := `
		SELECT id, user_id, group_id, chore_due, chore_due_day_of, list_item_added,
			expense_created, meal_plan_changed, weekly_digest, pinwall_reminder, push_enabled, email_enabled, created_at, updated_at
		FROM notification_preferences
		WHERE group_id = $1
	`
	rows, err := r.db.Query(ctx, query, groupID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	out := make(map[uuid.UUID]*models.NotificationPreference)
	for rows.Next() {
		var p models.NotificationPreference
		if err := rows.Scan(
			&p.ID, &p.UserID, &p.GroupID, &p.ChoreDue, &p.ChoreDueDayOf, &p.ListItemAdded,
			&p.ExpenseCreated, &p.MealPlanChanged, &p.WeeklyDigest, &p.PinwallReminder, &p.PushEnabled, &p.EmailEnabled,
			&p.CreatedAt, &p.UpdatedAt,
		); err != nil {
			return nil, err
		}
		pCopy := p
		out[p.UserID] = &pCopy
	}
	return out, rows.Err()
}

// CreateNotificationsBatch inserts multiple notifications.
func (r *NotificationRepository) CreateNotificationsBatch(ctx context.Context, notifications []models.Notification) error {
	if len(notifications) == 0 {
		return nil
	}
	ids := make([]uuid.UUID, len(notifications))
	userIDs := make([]uuid.UUID, len(notifications))
	groupIDs := make([]uuid.UUID, len(notifications))
	types := make([]string, len(notifications))
	titles := make([]string, len(notifications))
	bodies := make([]string, len(notifications))
	data := make([][]byte, len(notifications))
	isRead := make([]bool, len(notifications))
	createdAt := make([]time.Time, len(notifications))
	for i := range notifications {
		n := &notifications[i]
		if n.ID == uuid.Nil {
			n.ID = uuid.New()
		}
		if n.CreatedAt.IsZero() {
			n.CreatedAt = time.Now().UTC()
		}
		n.IsRead = false
		ids[i] = n.ID
		userIDs[i] = n.UserID
		groupIDs[i] = n.GroupID
		types[i] = n.Type
		titles[i] = n.Title
		bodies[i] = n.Body
		data[i] = n.Data
		isRead[i] = n.IsRead
		createdAt[i] = n.CreatedAt
	}
	_, err := r.db.Exec(ctx, `
		INSERT INTO notifications (id, user_id, group_id, type, title, body, data, is_read, read_at, created_at)
		SELECT id, user_id, NULLIF(group_id, '00000000-0000-0000-0000-000000000000'::uuid), type, title, body, data, is_read, NULL::timestamptz, created_at
		FROM unnest($1::uuid[], $2::uuid[], $3::uuid[], $4::text[], $5::text[], $6::text[], $7::jsonb[], $8::bool[], $9::timestamptz[]) AS t(
			id, user_id, group_id, type, title, body, data, is_read, created_at
		)
	`, ids, userIDs, groupIDs, types, titles, bodies, data, isRead, createdAt)
	if err != nil {
		return fmt.Errorf("create notification batch: %w", err)
	}
	return nil
}

// CreateNotificationsBatchIdempotent persists scheduled notification rows by
// their user/type/dedupe_key tuple. Existing rows are updated with the latest
// copy/body and their canonical IDs are copied back into notifications so a
// retry can deliver the same inbox item instead of creating another one.
func (r *NotificationRepository) CreateNotificationsBatchIdempotent(ctx context.Context, notifications []models.Notification) error {
	if len(notifications) == 0 {
		return nil
	}
	ids := make([]uuid.UUID, len(notifications))
	userIDs := make([]uuid.UUID, len(notifications))
	groupIDs := make([]uuid.UUID, len(notifications))
	types := make([]string, len(notifications))
	titles := make([]string, len(notifications))
	bodies := make([]string, len(notifications))
	data := make([][]byte, len(notifications))
	isRead := make([]bool, len(notifications))
	createdAt := make([]time.Time, len(notifications))
	for i := range notifications {
		n := &notifications[i]
		if n.ID == uuid.Nil {
			n.ID = uuid.New()
		}
		if n.CreatedAt.IsZero() {
			n.CreatedAt = time.Now().UTC()
		}
		n.IsRead = false
		ids[i], userIDs[i], groupIDs[i] = n.ID, n.UserID, n.GroupID
		types[i], titles[i], bodies[i], data[i] = n.Type, n.Title, n.Body, n.Data
		isRead[i], createdAt[i] = n.IsRead, n.CreatedAt
	}
	rows, err := r.db.Query(ctx, `
		INSERT INTO notifications (id, user_id, group_id, type, title, body, data, is_read, read_at, created_at)
		SELECT id, user_id, NULLIF(group_id, '00000000-0000-0000-0000-000000000000'::uuid), type, title, body, data, is_read, NULL::timestamptz, created_at
		FROM unnest($1::uuid[], $2::uuid[], $3::uuid[], $4::text[], $5::text[], $6::text[], $7::jsonb[], $8::bool[], $9::timestamptz[]) AS t(
			id, user_id, group_id, type, title, body, data, is_read, created_at
		)
		ON CONFLICT (user_id, type, (data->>'dedupe_key'))
			WHERE data->>'dedupe_key' IS NOT NULL
		-- A retry within the hour is the same notification; sent again later
		-- (a turn handed away and back) it is new again.
		DO UPDATE SET title = EXCLUDED.title, body = EXCLUDED.body, data = EXCLUDED.data,
			is_read = notifications.is_read AND notifications.created_at > EXCLUDED.created_at - interval '1 hour',
			read_at = CASE WHEN notifications.created_at > EXCLUDED.created_at - interval '1 hour'
				THEN notifications.read_at END,
			created_at = CASE WHEN notifications.created_at > EXCLUDED.created_at - interval '1 hour'
				THEN notifications.created_at ELSE EXCLUDED.created_at END
		RETURNING id, user_id
	`, ids, userIDs, groupIDs, types, titles, bodies, data, isRead, createdAt)
	if err != nil {
		return fmt.Errorf("create idempotent notification batch: %w", err)
	}
	defer rows.Close()
	canonicalIDs := make(map[uuid.UUID]uuid.UUID, len(notifications))
	for rows.Next() {
		var id, userID uuid.UUID
		if err := rows.Scan(&id, &userID); err != nil {
			return fmt.Errorf("scan idempotent notification: %w", err)
		}
		canonicalIDs[userID] = id
	}
	if err := rows.Err(); err != nil {
		return fmt.Errorf("idempotent notification rows: %w", err)
	}
	for i := range notifications {
		if id, ok := canonicalIDs[notifications[i].UserID]; ok {
			notifications[i].ID = id
		}
	}
	return nil
}

// listNotificationBatchMaxNames caps how many item names a batch remembers for
// the digest body; the count keeps growing past it.
const listNotificationBatchMaxNames = 8

// QueueListItemNotification coalesces additions by the same person to the same
// list into one pending digest. The app flushes the batch when the person
// leaves the list screen (or the app goes to the background), so a visit yields
// exactly one notification. Each add still pushes delivery out by ten minutes
// and a thirty-minute cap guarantees delivery: that sliding window is only the
// fallback for sessions that never end cleanly (app killed, offline sync).
// itemNames are what was added, in order, one at least.
func (r *NotificationRepository) QueueListItemNotification(ctx context.Context, groupID, actorID, listID uuid.UUID, actorName, listName string, itemNames []string) error {
	// Adding to a list follows it, for a big household's digests (000111).
	_, err := r.db.Exec(ctx, `
		WITH follow AS (
			INSERT INTO list_notification_follows (list_id, user_id, opened_at)
			SELECT l.id, $2, NOW() FROM lists l WHERE l.id = $3
			ON CONFLICT (list_id, user_id) DO UPDATE SET opened_at = EXCLUDED.opened_at
		)
		INSERT INTO list_notification_batches (
			group_id, actor_id, list_id, actor_name, list_name, last_item_name, item_count, item_names
		) VALUES ($1, $2, $3, $4, $5, ($6::TEXT[])[cardinality($6)], cardinality($6), ($6::TEXT[])[1:$7])
		ON CONFLICT (group_id, actor_id, list_id) DO UPDATE SET
			actor_name = EXCLUDED.actor_name,
			list_name = EXCLUDED.list_name,
			last_item_name = EXCLUDED.last_item_name,
			item_count = CASE
				WHEN list_notification_batches.claimed_at IS NULL THEN list_notification_batches.item_count + EXCLUDED.item_count
				ELSE EXCLUDED.item_count
			END,
			item_names = CASE
				WHEN list_notification_batches.claimed_at IS NULL THEN (list_notification_batches.item_names || EXCLUDED.item_names)[1:$7]
				ELSE EXCLUDED.item_names
			END,
			first_at = CASE
				WHEN list_notification_batches.claimed_at IS NULL THEN list_notification_batches.first_at
				ELSE NOW()
			END,
			updated_at = NOW(),
			deliver_after = CASE
				WHEN list_notification_batches.claimed_at IS NULL THEN LEAST(
					list_notification_batches.first_at + INTERVAL '30 minutes',
					NOW() + INTERVAL '10 minutes'
				)
				ELSE NOW() + INTERVAL '10 minutes'
			END,
			claimed_at = NULL
	`, groupID, actorID, listID, actorName, listName, itemNames, listNotificationBatchMaxNames)
	if err != nil {
		return fmt.Errorf("queue list notification: %w", err)
	}
	return nil
}

// FlushListNotificationBatches makes any pending list digest for this actor and
// list deliverable immediately. Called when the person leaves the list screen so
// the household gets one summary right after the adding session ends.
// updated_at is intentionally left untouched: the digest job deletes a claimed
// batch only when updated_at is unchanged, and a flush must not make a batch
// that is mid-delivery look freshly modified.
func (r *NotificationRepository) FlushListNotificationBatches(ctx context.Context, actorID, listID uuid.UUID) error {
	_, err := r.db.Exec(ctx, `
		UPDATE list_notification_batches
		SET deliver_after = NOW()
		WHERE actor_id = $1 AND list_id = $2 AND claimed_at IS NULL
		  AND ($3::uuid[] IS NULL OR EXISTS (SELECT 1 FROM lists l WHERE l.id = list_id AND l.group_id = ANY($3)))
	`, actorID, listID, groupScopeArg(ctx))
	if err != nil {
		return fmt.Errorf("flush list notification batches: %w", err)
	}
	return nil
}

// activityNotificationBatchMaxNames caps how many item names an activity batch
// remembers for the digest body; the count keeps growing past it.
const activityNotificationBatchMaxNames = 8

// QueueActivityNotification coalesces interactive events by the same person, of
// the same type, in the same scope into one pending digest. The app flushes
// the batch when the person leaves the screen where the burst happened (or the
// app goes to the background), so a visit yields exactly one notification. Each
// event still pushes delivery out by ten minutes and a thirty-minute cap from
// the first event guarantees delivery; that window is only the fallback for
// sessions that never end cleanly. The stored title, body,
// and payload are always the latest event's, so a single-event batch replays
// exactly the notification that would have been sent immediately.
func (r *NotificationRepository) QueueActivityNotification(ctx context.Context, batch models.ActivityNotificationBatch) error {
	payload := batch.Payload
	if len(payload) == 0 {
		payload = json.RawMessage(`{}`)
	}
	_, err := r.db.Exec(ctx, `
		INSERT INTO activity_notification_batches (
			group_id, actor_id, n_type, scope_key, actor_name, last_item_name, item_names,
			title, body, payload, deliver_after, recipient_ids
		) VALUES (
			$1, $2, $3, $4, $5, $6,
			CASE WHEN $6 = '' THEN '{}'::TEXT[] ELSE ARRAY[$6::TEXT] END,
			$7, $8, $9, NOW() + INTERVAL '10 minutes', $11
		)
		ON CONFLICT (group_id, actor_id, n_type, scope_key) DO UPDATE SET
			recipient_ids = CASE
				WHEN activity_notification_batches.claimed_at IS NOT NULL THEN EXCLUDED.recipient_ids
				WHEN activity_notification_batches.recipient_ids IS NULL OR EXCLUDED.recipient_ids IS NULL THEN NULL
				ELSE ARRAY(SELECT DISTINCT unnest(activity_notification_batches.recipient_ids || EXCLUDED.recipient_ids))
			END,
			actor_name = EXCLUDED.actor_name,
			last_item_name = EXCLUDED.last_item_name,
			title = EXCLUDED.title,
			body = EXCLUDED.body,
			-- What the burst was about, for the digest to read as it is by then.
			payload = EXCLUDED.payload || jsonb_build_object('ids', CASE
				WHEN activity_notification_batches.claimed_at IS NOT NULL THEN '[]'::jsonb
				ELSE COALESCE(activity_notification_batches.payload->'ids', jsonb_build_array(activity_notification_batches.payload->'id'))
			END || jsonb_build_array(EXCLUDED.payload->'id')),
			item_count = CASE
				WHEN activity_notification_batches.claimed_at IS NULL THEN activity_notification_batches.item_count + 1
				ELSE 1
			END,
			item_names = CASE
				WHEN activity_notification_batches.claimed_at IS NOT NULL THEN EXCLUDED.item_names
				WHEN $6 = '' THEN activity_notification_batches.item_names
				WHEN COALESCE(array_length(activity_notification_batches.item_names, 1), 0) >= $10 THEN activity_notification_batches.item_names
				ELSE activity_notification_batches.item_names || $6::TEXT
			END,
			first_at = CASE
				WHEN activity_notification_batches.claimed_at IS NULL THEN activity_notification_batches.first_at
				ELSE NOW()
			END,
			updated_at = NOW(),
			deliver_after = CASE
				WHEN activity_notification_batches.claimed_at IS NULL THEN LEAST(
					activity_notification_batches.first_at + INTERVAL '30 minutes',
					NOW() + INTERVAL '10 minutes'
				)
				ELSE NOW() + INTERVAL '10 minutes'
			END,
			claimed_at = NULL
	`, batch.GroupID, batch.ActorID, batch.Type, batch.ScopeKey, batch.ActorName, batch.ItemName,
		batch.Title, batch.Body, payload, activityNotificationBatchMaxNames, batch.RecipientIDs)
	if err != nil {
		return fmt.Errorf("queue activity notification: %w", err)
	}
	return nil
}

// FlushActivityNotificationBatches makes every pending batch of one type by this
// actor in this group deliverable immediately. Called when the person leaves the
// screen where the burst happened. updated_at is left untouched for the same
// reason as FlushListNotificationBatches: a claimed batch is deleted only when
// updated_at is unchanged, and a flush must not look like a fresh edit.
func (r *NotificationRepository) FlushActivityNotificationBatches(ctx context.Context, actorID, groupID uuid.UUID, nType string) error {
	_, err := r.db.Exec(ctx, `
		UPDATE activity_notification_batches
		SET deliver_after = NOW()
		WHERE actor_id = $1 AND group_id = $2 AND n_type = $3 AND claimed_at IS NULL
		  AND ($4::uuid[] IS NULL OR group_id = ANY($4))
	`, actorID, groupID, nType, groupScopeArg(ctx))
	if err != nil {
		return fmt.Errorf("flush activity notification batches: %w", err)
	}
	return nil
}

// FlushAllNotificationBatches makes every pending batch of this actor, of any
// type, list, or group, deliverable immediately. Called when the app goes to the
// background, which ends whatever editing session was open. Same updated_at
// caveat as the narrower flushes.
func (r *NotificationRepository) FlushAllNotificationBatches(ctx context.Context, actorID uuid.UUID) error {
	err := trip.Save(ctx, r.db, trip.Statement{SQL: `
		UPDATE list_notification_batches
		SET deliver_after = NOW()
		WHERE actor_id = $1 AND claimed_at IS NULL
		  AND ($2::uuid[] IS NULL OR EXISTS (SELECT 1 FROM lists l WHERE l.id = list_id AND l.group_id = ANY($2)))
	`, Args: []any{actorID, groupScopeArg(ctx)}}, trip.Statement{SQL: `
		UPDATE activity_notification_batches
		SET deliver_after = NOW()
		WHERE actor_id = $1 AND claimed_at IS NULL
		  AND ($2::uuid[] IS NULL OR group_id = ANY($2))
	`, Args: []any{actorID, groupScopeArg(ctx)}})
	if err != nil {
		return fmt.Errorf("flush all notification batches: %w", err)
	}
	return nil
}

// UpsertPreference saves a person's switches for a household. Of switches saved
// before, only those named in changed are written (their column's name; none
// named, all of them), so one turned on another phone at the same moment stays.
func (r *NotificationRepository) UpsertPreference(ctx context.Context, pref *models.NotificationPreference, changed ...string) error {
	query := `
		INSERT INTO notification_preferences AS p (
			id, user_id, group_id, chore_due, chore_due_day_of, list_item_added,
			expense_created, meal_plan_changed, weekly_digest, pinwall_reminder, push_enabled, email_enabled, created_at, updated_at
		)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, NOW(), NOW())
		ON CONFLICT (user_id, group_id)
		DO UPDATE SET
			chore_due = CASE WHEN $13::text[] IS NULL OR 'chore_due' = ANY($13) THEN EXCLUDED.chore_due ELSE p.chore_due END,
			chore_due_day_of = CASE WHEN $13::text[] IS NULL OR 'chore_due_day_of' = ANY($13) THEN EXCLUDED.chore_due_day_of ELSE p.chore_due_day_of END,
			list_item_added = CASE WHEN $13::text[] IS NULL OR 'list_item_added' = ANY($13) THEN EXCLUDED.list_item_added ELSE p.list_item_added END,
			expense_created = CASE WHEN $13::text[] IS NULL OR 'expense_created' = ANY($13) THEN EXCLUDED.expense_created ELSE p.expense_created END,
			meal_plan_changed = CASE WHEN $13::text[] IS NULL OR 'meal_plan_changed' = ANY($13) THEN EXCLUDED.meal_plan_changed ELSE p.meal_plan_changed END,
			weekly_digest = CASE WHEN $13::text[] IS NULL OR 'weekly_digest' = ANY($13) THEN EXCLUDED.weekly_digest ELSE p.weekly_digest END,
			pinwall_reminder = CASE WHEN $13::text[] IS NULL OR 'pinwall_reminder' = ANY($13) THEN EXCLUDED.pinwall_reminder ELSE p.pinwall_reminder END,
			push_enabled = CASE WHEN $13::text[] IS NULL OR 'push_enabled' = ANY($13) THEN EXCLUDED.push_enabled ELSE p.push_enabled END,
			email_enabled = CASE WHEN $13::text[] IS NULL OR 'email_enabled' = ANY($13) THEN EXCLUDED.email_enabled ELSE p.email_enabled END,
			updated_at = NOW()
		RETURNING id, created_at, updated_at
	`
	pref.ID = uuid.New()
	return r.db.QueryRow(ctx, query,
		pref.ID, pref.UserID, pref.GroupID, pref.ChoreDue, pref.ChoreDueDayOf, pref.ListItemAdded,
		pref.ExpenseCreated, pref.MealPlanChanged, pref.WeeklyDigest, pref.PinwallReminder, pref.PushEnabled, pref.EmailEnabled, changed,
	).Scan(&pref.ID, &pref.CreatedAt, &pref.UpdatedAt)
}
