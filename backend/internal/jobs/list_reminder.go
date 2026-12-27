package jobs

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"strconv"
	"time"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// ListReminder sends one-time reminders for lists with remind_at set.
// Runs every minute. It mirrors PinwallReminder: the whole household receives
// the reminder (the person who set it included), gated by the shared
// "reminders" notification preference.
type ListReminder struct {
	repo       listReminderRepo
	log        *logger.Logger
	push       Pusher
	dispatcher NotificationDispatcher // preferred; manual batch+push used as fallback
}

// dueListReminder is one claimed reminder plus the context the notification needs.
type dueListReminder struct {
	List      models.List
	OpenItems int
	// ClaimedAt is this run's claim on the reminder; only this run's claim
	// marks it sent.
	ClaimedAt time.Time
}

type listReminderRepo interface {
	ListDueReminders(ctx context.Context, before time.Time, limit int) ([]dueListReminder, error)
	ListGroupMembers(ctx context.Context, groupID uuid.UUID) ([]uuid.UUID, error)
	GetPreferencesByGroup(ctx context.Context, groupID uuid.UUID) (map[uuid.UUID]*models.NotificationPreference, error)
	CreateNotificationsBatch(ctx context.Context, notifications []models.Notification) error
	// MarkReminderSent records the reminder for remindAt as delivered. It
	// marks nothing when the list's reminder has since moved or been
	// cleared (the new time is still to be sent), or when the claim this run
	// took at claimedAt has gone to another run.
	MarkReminderSent(ctx context.Context, listID uuid.UUID, remindAt, sentAt, claimedAt time.Time) (bool, error)
	RenewClaim(ctx context.Context, listID uuid.UUID, claimedAt, now time.Time) (bool, error)
}

func NewListReminder(db repositories.DBTX, push Pusher, log *logger.Logger) *ListReminder {
	return &ListReminder{repo: &listReminderRepoImpl{db: db}, log: log, push: push}
}

// NewListReminderWithDispatcher creates a ListReminder that routes through the dispatcher.
func NewListReminderWithDispatcher(db repositories.DBTX, dispatcher NotificationDispatcher, log *logger.Logger) *ListReminder {
	return &ListReminder{repo: &listReminderRepoImpl{db: db}, log: log, dispatcher: dispatcher}
}

func (r *ListReminder) Run() {
	ctx, cancel := jobContext()
	defer cancel()
	// Microseconds, as Postgres keeps it: this run's claim is this time.
	now := time.Now().UTC().Truncate(time.Microsecond)
	r.log.Info().Time("now", now).Msg("list reminder job started")

	due, err := r.repo.ListDueReminders(ctx, now, 200)
	if err != nil {
		r.log.Error().Err(err).Msg("failed to list due list reminders")
		return
	}
	if len(due) == 0 {
		return
	}

	groupCache := make(map[uuid.UUID]*groupReminderCache)
	for _, d := range due {
		cache, ok := groupCache[d.List.GroupID]
		if !ok {
			members, err := r.repo.ListGroupMembers(ctx, d.List.GroupID)
			if err != nil {
				r.log.Error().Err(err).Str("group_id", d.List.GroupID.String()).Msg("failed to list group members")
				continue
			}
			prefs, err := r.repo.GetPreferencesByGroup(ctx, d.List.GroupID)
			if err != nil {
				r.log.Warn().Err(err).Str("group_id", d.List.GroupID.String()).Msg("failed to load group preferences")
				prefs = map[uuid.UUID]*models.NotificationPreference{}
			}
			cache = &groupReminderCache{members: members, prefs: prefs}
			groupCache[d.List.GroupID] = cache
		}
		// A slow batch can outlast its lease and another server claim the
		// rest: send only what is still this run's.
		d.ClaimedAt = time.Now().UTC().Truncate(time.Microsecond)
		if mine, err := r.repo.RenewClaim(ctx, d.List.ID, now, d.ClaimedAt); err != nil {
			r.log.Error().Err(err).Msg("a reminder's claim could not be renewed; it goes out on a later run")
			continue
		} else if !mine {
			continue
		}
		if err := r.sendForList(ctx, d, cache); err != nil {
			r.log.Error().Err(err).Str("list_id", d.List.ID.String()).Msg("failed to process list reminder")
		}
	}
}

// reminderBody is the language-neutral fallback body; clients render the
// localized copy from the payload template.
func reminderBody(list models.List, openItems int) string {
	switch openItems {
	case 0:
		return list.Name
	case 1:
		return list.Name + " · 1 item left"
	default:
		return fmt.Sprintf("%s · %d items left", list.Name, openItems)
	}
}

// reminderRetryWindow is how long a reminder whose push reached nobody is
// tried again (every few minutes); after that its inbox entry is all it gets,
// so a phone that never takes a push does not keep it going off.
const reminderRetryWindow = 30 * time.Minute

func reminderOverdueForRetry(remindAt, now time.Time) bool {
	return now.Sub(remindAt) > reminderRetryWindow
}

func (r *ListReminder) sendForList(ctx context.Context, d dueListReminder, cache *groupReminderCache) error {
	list := d.List
	if list.RemindAt == nil {
		return nil
	}

	sentAt := time.Now().UTC()
	// Past BigHouseholdMembers a list's pushes reach the people who use it
	// (D-59, D-62), as its digests do: its followers.
	audience, followersOnly := cache.members, false
	if len(cache.members) > models.BigHouseholdMembers {
		if reader, ok := r.repo.(listFollowerReader); ok {
			followers, err := reader.ListFollowers(ctx, list.ID)
			if err != nil {
				return fmt.Errorf("list followers: %w", err)
			}
			audience, followersOnly = followers, true
		}
	}
	title := "List reminder"
	body := reminderBody(list, d.OpenItems)

	notifPayload := models.NotificationPayload{
		Screen:     models.ScreenListDetail,
		EntityType: models.EntityTypeList,
		ID:         list.ID.String(),
		GroupID:    list.GroupID.String(),
		EntityName: list.Name,
		DedupeKey:  "list-reminder:" + list.ID.String() + ":" + strconv.FormatInt(list.RemindAt.UTC().Unix(), 10),
		Copy: models.NewNotificationCopy(models.NotificationTemplateListReminder, map[string]string{
			"list_name":  list.Name,
			"item_count": strconv.Itoa(d.OpenItems),
		}),
	}

	if r.dispatcher != nil {
		// uuid.Nil actor: the person who set the reminder must receive it too.
		var dispatchErr error
		if followersOnly {
			if len(audience) == 0 {
				_, err := r.repo.MarkReminderSent(ctx, list.ID, *list.RemindAt, sentAt, d.ClaimedAt)
				return err
			}
			if reliable, ok := r.dispatcher.(ReliableNotificationDispatcher); ok {
				dispatchErr = reliable.DispatchToUsersAndWait(ctx, audience, list.GroupID, models.NotificationTypeListReminder,
					title, body, notifPayload)
			} else {
				dispatchErr = r.dispatcher.DispatchToUsers(ctx, audience, list.GroupID, models.NotificationTypeListReminder,
					title, body, notifPayload)
			}
		} else if reliable, ok := r.dispatcher.(ReliableNotificationDispatcher); ok {
			dispatchErr = reliable.DispatchToGroupAndWait(ctx, list.GroupID, uuid.Nil, models.NotificationTypeListReminder,
				title, body, notifPayload)
		} else {
			dispatchErr = r.dispatcher.DispatchToGroup(ctx, list.GroupID, uuid.Nil, models.NotificationTypeListReminder,
				title, body, notifPayload)
		}
		if dispatchErr != nil && (!errors.Is(dispatchErr, models.ErrPushUndelivered) || !reminderOverdueForRetry(*list.RemindAt, sentAt)) {
			return fmt.Errorf("dispatch list reminder: %w", dispatchErr)
		}
		if dispatchErr != nil {
			r.log.Warn().Err(dispatchErr).Str("list_id", list.ID.String()).
				Msg("list reminder push undeliverable; left to the inbox")
		}
		ok, err := r.repo.MarkReminderSent(ctx, list.ID, *list.RemindAt, sentAt, d.ClaimedAt)
		if err != nil {
			return fmt.Errorf("mark reminder sent: %w", err)
		}
		if ok {
			r.log.Info().
				Str("list_id", list.ID.String()).
				Time("remind_at", list.RemindAt.UTC()).
				Msg("list reminder dispatched")
		}
		return nil
	}

	// Fallback: manual batch+push (used when no dispatcher is injected).
	data, _ := json.Marshal(notifPayload)

	toDeliver := make([]models.Notification, 0, len(audience))
	for _, userID := range audience {
		pref := cache.prefs[userID]
		if pref == nil {
			pref = models.DefaultNotificationPreference(userID, list.GroupID)
		}
		if !pref.PushEnabled || !pref.PinwallReminder {
			continue
		}
		toDeliver = append(toDeliver, models.Notification{
			ID:        uuid.New(),
			UserID:    userID,
			GroupID:   list.GroupID,
			Type:      models.NotificationTypeListReminder,
			Title:     title,
			Body:      body,
			Data:      data,
			CreatedAt: sentAt,
		})
	}

	if len(toDeliver) == 0 {
		return nil
	}

	if err := r.createNotificationBatch(ctx, toDeliver); err != nil {
		return fmt.Errorf("create notifications batch: %w", err)
	}

	pushPayload := map[string]interface{}{
		"title": title,
		"body":  body,
		"data":  notifPayload,
	}
	pushBytes, _ := json.Marshal(pushPayload)
	pushStr := string(pushBytes)

	delivered := 0
	for _, n := range toDeliver {
		if r.push != nil {
			if err := r.push.SendToUser(n.UserID, pushStr); err != nil {
				r.log.Warn().Err(err).Str("user_id", n.UserID.String()).Str("list_id", list.ID.String()).Msg("failed to send reminder push")
				continue
			}
		}
		delivered++
	}

	// Only mark sent once at least one member got it, so a transient failure
	// leaves the reminder for the next tick instead of losing it.
	if delivered == 0 {
		return nil
	}

	ok, err := r.repo.MarkReminderSent(ctx, list.ID, *list.RemindAt, sentAt, d.ClaimedAt)
	if err != nil {
		return fmt.Errorf("mark reminder sent: %w", err)
	}
	if !ok {
		return nil
	}

	r.log.Info().
		Str("list_id", list.ID.String()).
		Int("delivered", delivered).
		Time("remind_at", list.RemindAt.UTC()).
		Msg("list reminder delivered")
	return nil
}

func (r *ListReminder) createNotificationBatch(ctx context.Context, notifications []models.Notification) error {
	if idempotent, ok := r.repo.(interface {
		CreateNotificationsBatchIdempotent(context.Context, []models.Notification) error
	}); ok {
		return idempotent.CreateNotificationsBatchIdempotent(ctx, notifications)
	}
	return r.repo.CreateNotificationsBatch(ctx, notifications)
}

// listFollowerReader reads who follows a list: current members who turned
// its "Notify me" on, or left it unset and have opened it.
type listFollowerReader interface {
	ListFollowers(ctx context.Context, listID uuid.UUID) ([]uuid.UUID, error)
}

type listReminderRepoImpl struct {
	db repositories.DBTX
}

func (r *listReminderRepoImpl) ListFollowers(ctx context.Context, listID uuid.UUID) ([]uuid.UUID, error) {
	return (&postgresListNotificationBatchRepo{db: r.db}).ListFollowers(ctx, listID, time.Now())
}

// ListDueReminders claims up to limit due reminders with a 5-minute lease so
// concurrent runs never double-send, and returns each list with its count of
// unchecked items for the notification body.
func (r *listReminderRepoImpl) ListDueReminders(ctx context.Context, before time.Time, limit int) ([]dueListReminder, error) {
	if limit <= 0 {
		limit = 200
	}
	rows, err := r.db.Query(ctx, `
		WITH due AS (
			SELECT id
			FROM lists
			WHERE remind_at IS NOT NULL
			  AND reminder_sent_at IS NULL
			  AND archived_at IS NULL
			  AND remind_at <= $1
			  AND (reminder_claimed_at IS NULL OR reminder_claimed_at < NOW() - INTERVAL '5 minutes')
			ORDER BY remind_at ASC
			FOR UPDATE SKIP LOCKED
			LIMIT $2
		), claimed AS (
			UPDATE lists AS l
			SET reminder_claimed_at = $1
			FROM due
			WHERE l.id = due.id
			RETURNING l.id, l.group_id, l.name, l.type, l.remind_at, l.reminder_sent_at
		)
		SELECT c.id, c.group_id, c.name, c.type, c.remind_at, c.reminder_sent_at,
			(SELECT COUNT(*) FROM list_items li
			 WHERE li.list_id = c.id AND li.deleted_at IS NULL AND li.checked = FALSE) AS open_items
		FROM claimed c
		ORDER BY c.remind_at ASC
	`, before, limit)
	if err != nil {
		return nil, fmt.Errorf("query due list reminders: %w", err)
	}
	defer rows.Close()

	var out []dueListReminder
	for rows.Next() {
		var d dueListReminder
		if err := rows.Scan(&d.List.ID, &d.List.GroupID, &d.List.Name, &d.List.Type, &d.List.RemindAt, &d.List.ReminderSentAt, &d.OpenItems); err != nil {
			return nil, fmt.Errorf("scan due list reminder: %w", err)
		}
		out = append(out, d)
	}
	return out, rows.Err()
}

// RenewClaim keeps a claimed reminder for the run that claimed it at
// claimedAt, and reports false when another run has claimed it since.
func (r *listReminderRepoImpl) RenewClaim(ctx context.Context, listID uuid.UUID, claimedAt, now time.Time) (bool, error) {
	ct, err := r.db.Exec(ctx, `
		UPDATE lists SET reminder_claimed_at = $3
		WHERE id = $1 AND reminder_claimed_at = $2 AND reminder_sent_at IS NULL
	`, listID, claimedAt, now)
	if err != nil {
		return false, err
	}
	return ct.RowsAffected() == 1, nil
}

func (r *listReminderRepoImpl) ListGroupMembers(ctx context.Context, groupID uuid.UUID) ([]uuid.UUID, error) {
	rows, err := r.db.Query(ctx, `SELECT user_id FROM group_memberships WHERE group_id = $1 AND left_at IS NULL`, groupID)
	if err != nil {
		return nil, fmt.Errorf("query members: %w", err)
	}
	defer rows.Close()

	var members []uuid.UUID
	for rows.Next() {
		var userID uuid.UUID
		if err := rows.Scan(&userID); err != nil {
			return nil, fmt.Errorf("scan member: %w", err)
		}
		members = append(members, userID)
	}
	return members, rows.Err()
}

func (r *listReminderRepoImpl) GetPreferencesByGroup(ctx context.Context, groupID uuid.UUID) (map[uuid.UUID]*models.NotificationPreference, error) {
	return repositories.NewNotificationRepository(r.db).GetPreferencesByGroup(ctx, groupID)
}

func (r *listReminderRepoImpl) CreateNotificationsBatch(ctx context.Context, notifications []models.Notification) error {
	return repositories.NewNotificationRepository(r.db).CreateNotificationsBatch(ctx, notifications)
}

func (r *listReminderRepoImpl) CreateNotificationsBatchIdempotent(ctx context.Context, notifications []models.Notification) error {
	return repositories.NewNotificationRepository(r.db).CreateNotificationsBatchIdempotent(ctx, notifications)
}

func (r *listReminderRepoImpl) MarkReminderSent(ctx context.Context, listID uuid.UUID, remindAt, sentAt, claimedAt time.Time) (bool, error) {
	ct, err := r.db.Exec(ctx, `
		UPDATE lists
		SET reminder_sent_at = $2, reminder_claimed_at = NULL
		WHERE id = $1 AND reminder_sent_at IS NULL AND remind_at = $3
		  -- Still this run's claim: a reminder set again while this one went
		  -- out lost it (and may be the next run's), and goes off at its new
		  -- time.
		  AND reminder_claimed_at = $4
	`, listID, sentAt, remindAt, claimedAt)
	if err != nil {
		return false, err
	}
	return ct.RowsAffected() > 0, nil
}
