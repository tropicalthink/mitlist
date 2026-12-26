package jobs

import (
	"context"
	"fmt"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/mitlist-app/mitlist/internal/householdtime"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

type listNotificationBatch struct {
	ID           uuid.UUID
	GroupID      uuid.UUID
	ActorID      uuid.UUID
	ListID       uuid.UUID
	ActorName    string
	ListName     string
	LastItemName string
	GroupName    string
	ItemCount    int
	// TimeZone is the household's zone.
	TimeZone  string
	ItemNames []string
	UpdatedAt time.Time
	// MemberCount is the household's current members; past models.BigHouseholdMembers
	// the list's digests merge and go to its followers only.
	MemberCount int
	// DigestSentAt is when the list's last digest went out in a big house.
	DigestSentAt *time.Time
}

// digestMaxNames caps the item names a merged digest lists, as the queue
// caps a batch's (repositories.listNotificationBatchMaxNames).
const digestMaxNames = 8

// bigHouseDigestGap is how long a big house's list waits between digests.
const bigHouseDigestGap = time.Hour

type listNotificationBatchRepo interface {
	ClaimDueListNotificationBatches(ctx context.Context, now time.Time, limit int) ([]listNotificationBatch, error)
	DeleteClaimedListNotificationBatch(ctx context.Context, id uuid.UUID, updatedAt time.Time) error
	// DeferListNotificationBatch releases a claimed batch to be delivered at until.
	DeferListNotificationBatch(ctx context.Context, id uuid.UUID, updatedAt, until time.Time) error
	// ListFollowers is who hears about a big house's list: current members
	// who turned its "Notify me" on, or left it unset and have opened it.
	// who have not opened the list after since.
	ListFollowers(ctx context.Context, listID uuid.UUID, since time.Time) ([]uuid.UUID, error)
	// OpenedSince is who opened a list after since.
	OpenedSince(ctx context.Context, listID uuid.UUID, since time.Time) ([]uuid.UUID, error)
	// HeardToday is who was told about a list within the day, and has left
	// that and the one before it unopened.
	HeardToday(ctx context.Context, groupID, listID uuid.UUID, now time.Time) ([]uuid.UUID, error)
	// MarkListDigestSent remembers when a big house's list digest went out.
	MarkListDigestSent(ctx context.Context, listID uuid.UUID, at time.Time) error
}

type postgresListNotificationBatchRepo struct{ db repositories.DBTX }

func (r *postgresListNotificationBatchRepo) ClaimDueListNotificationBatches(ctx context.Context, now time.Time, limit int) ([]listNotificationBatch, error) {
	rows, err := r.db.Query(ctx, `
		WITH due AS (
			SELECT id
			FROM list_notification_batches
			WHERE deliver_after <= $1
			  AND (claimed_at IS NULL OR claimed_at < NOW() - INTERVAL '5 minutes')
			ORDER BY deliver_after, id
			FOR UPDATE SKIP LOCKED
			LIMIT $2
		), claimed AS (
			UPDATE list_notification_batches b
			SET claimed_at = NOW()
			FROM due
			WHERE b.id = due.id
			RETURNING b.id, b.group_id, b.actor_id, b.list_id, b.actor_name,
				b.list_name, b.last_item_name, b.item_count, b.item_names, b.updated_at
		)
		SELECT c.id, c.group_id, c.actor_id, c.list_id, c.actor_name,
			c.list_name, c.last_item_name, c.item_count, c.item_names, c.updated_at, g.name,
			household_time_zone(c.group_id),
			(SELECT COUNT(*) FROM group_memberships gm WHERE gm.group_id = c.group_id AND gm.left_at IS NULL),
			l.digest_sent_at
		FROM claimed c
		JOIN groups g ON g.id = c.group_id
		LEFT JOIN lists l ON l.id = c.list_id
		ORDER BY c.updated_at, c.id
	`, now, limit)
	if err != nil {
		return nil, fmt.Errorf("claim list notification batches: %w", err)
	}
	defer rows.Close()

	var batches []listNotificationBatch
	for rows.Next() {
		var batch listNotificationBatch
		if err := rows.Scan(
			&batch.ID, &batch.GroupID, &batch.ActorID, &batch.ListID,
			&batch.ActorName, &batch.ListName, &batch.LastItemName,
			&batch.ItemCount, &batch.ItemNames, &batch.UpdatedAt, &batch.GroupName,
			&batch.TimeZone, &batch.MemberCount, &batch.DigestSentAt,
		); err != nil {
			return nil, err
		}
		batches = append(batches, batch)
	}
	return batches, rows.Err()
}

func (r *postgresListNotificationBatchRepo) DeleteClaimedListNotificationBatch(ctx context.Context, id uuid.UUID, updatedAt time.Time) error {
	_, err := r.db.Exec(ctx, `
		DELETE FROM list_notification_batches
		WHERE id = $1 AND updated_at = $2 AND claimed_at IS NOT NULL
	`, id, updatedAt)
	return err
}

func (r *postgresListNotificationBatchRepo) DeferListNotificationBatch(ctx context.Context, id uuid.UUID, updatedAt, until time.Time) error {
	_, err := r.db.Exec(ctx, `
		UPDATE list_notification_batches
		SET deliver_after = GREATEST(deliver_after, $3), claimed_at = NULL
		WHERE id = $1 AND updated_at = $2
	`, id, updatedAt, until)
	return err
}

func (r *postgresListNotificationBatchRepo) ListFollowers(ctx context.Context, listID uuid.UUID, since time.Time) ([]uuid.UUID, error) {
	rows, err := r.db.Query(ctx, `
		SELECT gm.user_id
		FROM lists l
		JOIN group_memberships gm ON gm.group_id = l.group_id AND gm.left_at IS NULL
		LEFT JOIN list_notification_follows f ON f.list_id = l.id AND f.user_id = gm.user_id
		WHERE l.id = $1 AND COALESCE(f.notify, f.opened_at IS NOT NULL)
		  AND (f.opened_at IS NULL OR f.opened_at <= $2)
		ORDER BY gm.user_id
	`, listID, since)
	if err != nil {
		return nil, fmt.Errorf("list followers: %w", err)
	}
	defer rows.Close()
	var ids []uuid.UUID
	for rows.Next() {
		var id uuid.UUID
		if err := rows.Scan(&id); err != nil {
			return nil, err
		}
		ids = append(ids, id)
	}
	return ids, rows.Err()
}

func (r *postgresListNotificationBatchRepo) OpenedSince(ctx context.Context, listID uuid.UUID, since time.Time) ([]uuid.UUID, error) {
	rows, err := r.db.Query(ctx, `
		SELECT user_id FROM list_notification_follows WHERE list_id = $1 AND opened_at > $2 ORDER BY user_id
	`, listID, since)
	if err != nil {
		return nil, fmt.Errorf("who opened the list: %w", err)
	}
	return pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
}

func (r *postgresListNotificationBatchRepo) HeardToday(ctx context.Context, groupID, listID uuid.UUID, now time.Time) ([]uuid.UUID, error) {
	rows, err := r.db.Query(ctx, `
		SELECT gm.user_id
		FROM group_memberships gm
		LEFT JOIN list_notification_follows f ON f.list_id = $2::uuid AND f.user_id = gm.user_id
		CROSS JOIN LATERAL (
			SELECT COUNT(*) AS times, MAX(n.created_at) AS last
			FROM notifications n
			WHERE n.user_id = gm.user_id AND n.created_at > GREATEST(f.opened_at, $3::timestamptz - INTERVAL '7 days')
			  AND n.group_id = $1 AND n.type = $4 AND n.data->>'id' = $2::uuid::text
			  AND NOT n.is_read AND NOT n.data ? 'quiet'
		) told
		WHERE gm.group_id = $1 AND gm.left_at IS NULL AND f.notify IS NOT TRUE
		  AND told.times >= 2 AND told.last > $3::timestamptz - INTERVAL '20 hours'
		ORDER BY gm.user_id
	`, groupID, listID, now, models.NotificationTypeListItemsAddedDigest)
	if err != nil {
		return nil, fmt.Errorf("who leaves the list unopened: %w", err)
	}
	return pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
}

func (r *postgresListNotificationBatchRepo) MarkListDigestSent(ctx context.Context, listID uuid.UUID, at time.Time) error {
	_, err := r.db.Exec(ctx, `UPDATE lists SET digest_sent_at = $2 WHERE id = $1`, listID, at)
	return err
}

// joinDigestItemNames renders the remembered item names for the digest body.
// The batch stores at most the first few names; when the count outgrew that
// cap an ellipsis marks the truncation.
func joinDigestItemNames(names []string, itemCount int) string {
	if len(names) == 0 {
		return ""
	}
	joined := strings.Join(names, ", ")
	if itemCount > len(names) {
		joined += ", …"
	}
	return joined
}

// ListNotificationDigest turns rapid list-item additions into one useful inbox
// entry and push instead of notifying once per item.
type ListNotificationDigest struct {
	repo       listNotificationBatchRepo
	dispatcher NotificationDispatcher
	log        *logger.Logger
}

func NewListNotificationDigest(db repositories.DBTX, dispatcher NotificationDispatcher, log *logger.Logger) *ListNotificationDigest {
	return &ListNotificationDigest{
		repo:       &postgresListNotificationBatchRepo{db: db},
		dispatcher: dispatcher,
		log:        log,
	}
}

func (j *ListNotificationDigest) Run() { j.RunAt(time.Now()) }

// RunAt runs the job as if the time were now.
func (j *ListNotificationDigest) RunAt(now time.Time) {
	ctx, cancel := jobContext()
	defer cancel()
	batches, err := j.repo.ClaimDueListNotificationBatches(ctx, now.UTC(), 200)
	if err != nil {
		j.log.Error().Err(err).Msg("failed to claim list notification batches")
		return
	}
	merged := map[uuid.UUID]bool{}
	for i, batch := range batches {
		// A housemate's evening shop reaches the others in the morning.
		if local := now.In(householdtime.Location(batch.TimeZone)); householdtime.Quiet(local) {
			j.deferBatch(ctx, batch, householdtime.QuietEnd(local))
			continue
		}
		if batch.MemberCount > models.BigHouseholdMembers {
			// A big house's sittings on one list go out together, once an
			// hour at most, to the people who follow the list.
			if merged[batch.ListID] {
				continue
			}
			merged[batch.ListID] = true
			var list []listNotificationBatch
			for _, b := range batches[i:] {
				if b.ListID == batch.ListID {
					list = append(list, b)
				}
			}
			j.sendToFollowers(ctx, now, list)
			continue
		}
		payload, body := listDigest([]listNotificationBatch{batch})
		// Whoever opened the list since has seen what was added.
		if payload.Except, err = j.repo.OpenedSince(ctx, batch.ListID, batch.UpdatedAt); err != nil {
			j.log.Warn().Err(err).Str("batch_id", batch.ID.String()).Msg("list digest goes to those who saw it too")
		}
		payload.Quiet = j.heardToday(ctx, batch, now)
		if err := j.dispatcher.DispatchToGroup(
			ctx, batch.GroupID, batch.ActorID,
			models.NotificationTypeListItemsAddedDigest, batch.ListName+" updated", body, payload,
		); err != nil {
			j.log.Error().Err(err).Str("batch_id", batch.ID.String()).Msg("failed to dispatch list notification digest")
			continue
		}
		j.finish(ctx, batch)
	}
}

// heardToday are the people for whom a list's news goes to the inbox alone. A
// list someone has not opened for two of its pushes in a row speaks to them
// once a day from then on, until they open it, or say "Notify me".
func (j *ListNotificationDigest) heardToday(ctx context.Context, batch listNotificationBatch, now time.Time) []uuid.UUID {
	quiet, err := j.repo.HeardToday(ctx, batch.GroupID, batch.ListID, now.UTC())
	if err != nil {
		j.log.Warn().Err(err).Str("batch_id", batch.ID.String()).Msg("list digest is a push for those who leave the list unopened too")
	}
	return quiet
}

// sendToFollowers delivers one big-house list's due batches as one digest to
// the list's followers who did not add to it, unless the list had a digest
// within the hour, when they wait for the hour to pass.
func (j *ListNotificationDigest) sendToFollowers(ctx context.Context, now time.Time, list []listNotificationBatch) {
	first := list[0]
	if first.DigestSentAt != nil && now.Sub(*first.DigestSentAt) < bigHouseDigestGap {
		for _, b := range list {
			j.deferBatch(ctx, b, first.DigestSentAt.Add(bigHouseDigestGap))
		}
		return
	}
	latest := first.UpdatedAt
	for _, b := range list {
		if b.UpdatedAt.After(latest) {
			latest = b.UpdatedAt
		}
	}
	followers, err := j.repo.ListFollowers(ctx, first.ListID, latest)
	if err != nil {
		j.log.Error().Err(err).Str("list_id", first.ListID.String()).Msg("failed to read list followers")
		return
	}
	actors := map[uuid.UUID]bool{}
	for _, b := range list {
		actors[b.ActorID] = true
	}
	// Everyone who follows the list hears of the hour once; someone who added
	// to it too hears of the others' additions only.
	sends := []struct {
		to    []uuid.UUID
		about []listNotificationBatch
	}{{}}
	for _, id := range followers {
		if !actors[id] {
			sends[0].to = append(sends[0].to, id)
			continue
		}
		var others []listNotificationBatch
		for _, b := range list {
			if b.ActorID != id {
				others = append(others, b)
			}
		}
		if len(others) > 0 {
			sends = append(sends, struct {
				to    []uuid.UUID
				about []listNotificationBatch
			}{[]uuid.UUID{id}, others})
		}
	}
	if len(sends[0].to) > 0 {
		sends[0].about = list
	} else {
		sends = sends[1:]
	}
	quiet := j.heardToday(ctx, first, now)
	for _, s := range sends {
		payload, body := listDigest(s.about)
		payload.Quiet = quiet
		if err := j.dispatcher.DispatchToUsers(
			ctx, s.to, first.GroupID,
			models.NotificationTypeListItemsAddedDigest, first.ListName+" updated", body, payload,
		); err != nil {
			j.log.Error().Err(err).Str("list_id", first.ListID.String()).Msg("failed to dispatch list notification digest")
			return
		}
	}
	if len(sends) > 0 {
		if err := j.repo.MarkListDigestSent(ctx, first.ListID, now.UTC()); err != nil {
			j.log.Error().Err(err).Str("list_id", first.ListID.String()).Msg("failed to note the list digest")
		}
	}
	for _, b := range list {
		j.finish(ctx, b)
	}
}

func (j *ListNotificationDigest) deferBatch(ctx context.Context, batch listNotificationBatch, until time.Time) {
	if err := j.repo.DeferListNotificationBatch(ctx, batch.ID, batch.UpdatedAt, until); err != nil {
		j.log.Error().Err(err).Str("batch_id", batch.ID.String()).Msg("failed to defer list notification digest")
	}
}

func (j *ListNotificationDigest) finish(ctx context.Context, batch listNotificationBatch) {
	if err := j.repo.DeleteClaimedListNotificationBatch(ctx, batch.ID, batch.UpdatedAt); err != nil {
		j.log.Error().Err(err).Str("batch_id", batch.ID.String()).Msg("failed to finish list notification digest")
	}
}

// listDigest words one list's batches (one sitting, or a big house's hour of
// them): "Sam added 3 items to Groceries in Flat 4B: milk, eggs, bread", or
// with several people "Sam and 2 others added 9 items to ...". other_actors
// is new; older apps show "Sam added 9 items".
func listDigest(list []listNotificationBatch) (models.NotificationPayload, string) {
	first := list[0]
	actors := map[uuid.UUID]bool{}
	count := 0
	var names []string
	for _, b := range list {
		actors[b.ActorID] = true
		count += b.ItemCount
		for _, n := range b.ItemNames {
			if len(names) < digestMaxNames {
				names = append(names, n)
			}
		}
	}
	last := list[len(list)-1].LastItemName
	others := len(actors) - 1
	itemNames := joinDigestItemNames(names, count)
	who := first.ActorName
	switch others {
	case 0:
	case 1:
		who = fmt.Sprintf("%s and 1 other", first.ActorName)
	default:
		who = fmt.Sprintf("%s and %d others", first.ActorName, others)
	}
	body := fmt.Sprintf("%s added %s to %s in %s.", who, last, first.ListName, first.GroupName)
	if count > 1 {
		body = fmt.Sprintf("%s added %d items to %s in %s.", who, count, first.ListName, first.GroupName)
		if itemNames != "" {
			body = fmt.Sprintf("%s added %d items to %s in %s: %s", who, count, first.ListName, first.GroupName, itemNames)
		}
	}
	params := map[string]string{
		"actor_name":     first.ActorName,
		"item_count":     fmt.Sprintf("%d", count),
		"last_item_name": last,
		"item_names":     itemNames,
		"list_name":      first.ListName,
		"group_name":     first.GroupName,
	}
	if others > 0 {
		params["other_actors"] = fmt.Sprintf("%d", others)
	}
	return models.NotificationPayload{
		Screen:     models.ScreenListDetail,
		EntityType: models.EntityTypeList,
		ID:         first.ListID.String(),
		GroupID:    first.GroupID.String(),
		ActorName:  first.ActorName,
		EntityName: first.ListName,
		ItemName:   last,
		Copy:       models.NewNotificationCopy(models.NotificationTemplateListItemsAdded, params),
	}, body
}
