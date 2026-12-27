package jobs

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"slices"
	"strconv"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/mitlist-app/mitlist/internal/householdtime"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

type activityNotificationBatch struct {
	ID           uuid.UUID
	GroupID      uuid.UUID
	ActorID      uuid.UUID
	Type         string
	ActorName    string
	LastItemName string
	ItemNames    []string
	ItemCount    int
	Title        string
	Body         string
	Payload      json.RawMessage
	GroupName    string
	UpdatedAt    time.Time
	RecipientIDs []uuid.UUID
	// TimeZone is the household's zone.
	TimeZone string
}

type activityNotificationBatchRepo interface {
	ClaimDueActivityNotificationBatches(ctx context.Context, now time.Time, limit int) ([]activityNotificationBatch, error)
	DeleteClaimedActivityNotificationBatch(ctx context.Context, id uuid.UUID, updatedAt time.Time) error
	// DeferActivityNotificationBatch releases a claimed batch to be delivered at until.
	DeferActivityNotificationBatch(ctx context.Context, id uuid.UUID, updatedAt, until time.Time) error
	// SettlementStatus reads a payment's state now; found is false once it
	// is deleted.
	SettlementStatus(ctx context.Context, id uuid.UUID) (status models.SettlementStatus, found bool, err error)
	// LivesThere reports whether someone is a member of a household now.
	LivesThere(ctx context.Context, groupID, userID uuid.UUID) (bool, error)
	// Expenses reads the expenses of a batch that still stand, oldest first.
	Expenses(ctx context.Context, ids []uuid.UUID) ([]digestExpense, error)
	// Dinners reads the planned meals of a batch that still stand, by day.
	Dinners(ctx context.Context, groupID uuid.UUID, ids []uuid.UUID) ([]digestDinner, error)
}

// digestExpense is an expense as its news tells it, in the household's
// currency.
type digestExpense struct {
	ID       uuid.UUID
	Name     string
	Amount   int64
	Currency string
	Payer    uuid.UUID
	PaidBy   string
	Shares   map[uuid.UUID]int64
}

// digestDinner is a planned meal: a recipe the household shares.
type digestDinner struct {
	Name string
	Date time.Time
}

type postgresActivityNotificationBatchRepo struct{ db repositories.DBTX }

func (r *postgresActivityNotificationBatchRepo) ClaimDueActivityNotificationBatches(ctx context.Context, now time.Time, limit int) ([]activityNotificationBatch, error) {
	rows, err := r.db.Query(ctx, `
		WITH due AS (
			SELECT id
			FROM activity_notification_batches
			WHERE deliver_after <= $1
			  AND (claimed_at IS NULL OR claimed_at < NOW() - INTERVAL '5 minutes')
			ORDER BY deliver_after, id
			FOR UPDATE SKIP LOCKED
			LIMIT $2
		), claimed AS (
			UPDATE activity_notification_batches b
			SET claimed_at = NOW()
			FROM due
			WHERE b.id = due.id
			RETURNING b.id, b.group_id, b.actor_id, b.n_type, b.actor_name,
				b.last_item_name, b.item_names, b.item_count, b.title, b.body, b.payload, b.updated_at, b.recipient_ids
		)
		SELECT c.id, c.group_id, c.actor_id, c.n_type, c.actor_name,
			c.last_item_name, c.item_names, c.item_count, c.title, c.body, c.payload, c.updated_at, g.name,
			household_time_zone(c.group_id), c.recipient_ids
		FROM claimed c
		JOIN groups g ON g.id = c.group_id
		ORDER BY c.updated_at, c.id
	`, now, limit)
	if err != nil {
		return nil, fmt.Errorf("claim activity notification batches: %w", err)
	}
	defer rows.Close()

	var batches []activityNotificationBatch
	for rows.Next() {
		var batch activityNotificationBatch
		if err := rows.Scan(
			&batch.ID, &batch.GroupID, &batch.ActorID, &batch.Type, &batch.ActorName,
			&batch.LastItemName, &batch.ItemNames, &batch.ItemCount, &batch.Title, &batch.Body,
			&batch.Payload, &batch.UpdatedAt, &batch.GroupName, &batch.TimeZone, &batch.RecipientIDs,
		); err != nil {
			return nil, err
		}
		batches = append(batches, batch)
	}
	return batches, rows.Err()
}

func (r *postgresActivityNotificationBatchRepo) DeleteClaimedActivityNotificationBatch(ctx context.Context, id uuid.UUID, updatedAt time.Time) error {
	_, err := r.db.Exec(ctx, `
		DELETE FROM activity_notification_batches
		WHERE id = $1 AND updated_at = $2 AND claimed_at IS NOT NULL
	`, id, updatedAt)
	return err
}

func (r *postgresActivityNotificationBatchRepo) SettlementStatus(ctx context.Context, id uuid.UUID) (models.SettlementStatus, bool, error) {
	var status models.SettlementStatus
	err := r.db.QueryRow(ctx, `SELECT status FROM settlements WHERE id = $1`, id).Scan(&status)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", false, nil
	}
	if err != nil {
		return "", false, err
	}
	return status, true, nil
}

func (r *postgresActivityNotificationBatchRepo) LivesThere(ctx context.Context, groupID, userID uuid.UUID) (bool, error) {
	var there bool
	err := r.db.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM group_memberships WHERE group_id = $1 AND user_id = $2 AND left_at IS NULL)`, groupID, userID).Scan(&there)
	return there, err
}

func (r *postgresActivityNotificationBatchRepo) Expenses(ctx context.Context, ids []uuid.UUID) ([]digestExpense, error) {
	rows, err := r.db.Query(ctx, `
		SELECT e.id, e.description, e.base_amount, g.currency, e.payer_id, trim(u.first_name || ' ' || u.last_name),
			ARRAY(SELECT s.user_id FROM splits s WHERE s.expense_id = e.id ORDER BY s.user_id),
			ARRAY(SELECT s.amount FROM splits s WHERE s.expense_id = e.id ORDER BY s.user_id)
		FROM expenses e
		JOIN groups g ON g.id = e.group_id
		JOIN users u ON u.id = e.payer_id
		WHERE e.id = ANY($1)
		ORDER BY e.created_at, e.id
	`, ids)
	if err != nil {
		return nil, fmt.Errorf("expenses of a digest: %w", err)
	}
	defer rows.Close()
	var out []digestExpense
	for rows.Next() {
		var e digestExpense
		var people []uuid.UUID
		var amounts []int64
		if err := rows.Scan(&e.ID, &e.Name, &e.Amount, &e.Currency, &e.Payer, &e.PaidBy, &people, &amounts); err != nil {
			return nil, err
		}
		e.Shares = make(map[uuid.UUID]int64, len(people))
		for i, id := range people {
			e.Shares[id] = amounts[i]
		}
		out = append(out, e)
	}
	return out, rows.Err()
}

func (r *postgresActivityNotificationBatchRepo) Dinners(ctx context.Context, groupID uuid.UUID, ids []uuid.UUID) ([]digestDinner, error) {
	// Everyone gets this, so it names only recipes the household shares.
	rows, err := r.db.Query(ctx, `
		SELECT r.title, mp.date
		FROM meal_plans mp JOIN recipes r ON r.id = mp.recipe_id
		WHERE mp.id = ANY($1) AND mp.group_id = $2 AND mp.kind = 'recipe'
		  AND r.group_id = $2 AND r.visibility = 'household' AND r.title <> ''
		ORDER BY mp.date, mp.created_at
		LIMIT 8
	`, ids, groupID)
	if err != nil {
		return nil, fmt.Errorf("dinners of a digest: %w", err)
	}
	return pgx.CollectRows(rows, func(row pgx.CollectableRow) (d digestDinner, err error) {
		err = row.Scan(&d.Name, &d.Date)
		return d, err
	})
}

func (r *postgresActivityNotificationBatchRepo) DeferActivityNotificationBatch(ctx context.Context, id uuid.UUID, updatedAt, until time.Time) error {
	_, err := r.db.Exec(ctx, `
		UPDATE activity_notification_batches
		SET deliver_after = GREATEST(deliver_after, $3), claimed_at = NULL
		WHERE id = $1 AND updated_at = $2
	`, id, updatedAt, until)
	return err
}

// ActivityNotificationDigest delivers coalesced interactive notifications once
// the actor's burst of edits has gone quiet. A batch holding a single event is
// replayed exactly as it would have been sent immediately; a larger batch
// becomes one summary notification per type.
type ActivityNotificationDigest struct {
	repo       activityNotificationBatchRepo
	dispatcher ImmediateNotificationDispatcher
	log        *logger.Logger
}

func NewActivityNotificationDigest(db repositories.DBTX, dispatcher ImmediateNotificationDispatcher, log *logger.Logger) *ActivityNotificationDigest {
	return &ActivityNotificationDigest{
		repo:       &postgresActivityNotificationBatchRepo{db: db},
		dispatcher: dispatcher,
		log:        log,
	}
}

func (j *ActivityNotificationDigest) Run() { j.RunAt(time.Now()) }

// RunAt runs the job as if the time were now.
func (j *ActivityNotificationDigest) RunAt(now time.Time) {
	ctx, cancel := jobContext()
	defer cancel()
	batches, err := j.repo.ClaimDueActivityNotificationBatches(ctx, now.UTC(), 200)
	if err != nil {
		j.log.Error().Err(err).Msg("failed to claim activity notification batches")
		return
	}
	for _, batch := range batches {
		// Expenses and meal plans entered late at night reach the household in the morning.
		if local := now.In(householdtime.Location(batch.TimeZone)); householdtime.Quiet(local) {
			if err := j.repo.DeferActivityNotificationBatch(ctx, batch.ID, batch.UpdatedAt, householdtime.QuietEnd(local)); err != nil {
				j.log.Error().Err(err).Str("batch_id", batch.ID.String()).Msg("failed to defer activity notification digest")
			}
			continue
		}
		if current, err := j.stillTrue(ctx, batch); err != nil {
			// Released after the claim times out, and checked again then.
			j.log.Error().Err(err).Str("batch_id", batch.ID.String()).Msg("failed to check held notification")
			continue
		} else if !current {
			if err := j.repo.DeleteClaimedActivityNotificationBatch(ctx, batch.ID, batch.UpdatedAt); err != nil {
				j.log.Error().Err(err).Str("batch_id", batch.ID.String()).Msg("failed to drop outdated notification")
			}
			continue
		}
		nType, title, body, payload := renderActivityDigest(batch)
		if tellAsItIs := j.detail(ctx, batch, &payload, now); !tellAsItIs {
			if err := j.repo.DeleteClaimedActivityNotificationBatch(ctx, batch.ID, batch.UpdatedAt); err != nil {
				j.log.Error().Err(err).Str("batch_id", batch.ID.String()).Msg("failed to drop outdated notification")
			}
			continue
		}
		if err := j.dispatcher.DispatchToGroupNow(ctx, batch.GroupID, batch.ActorID, nType, title, body, payload); err != nil {
			j.log.Error().Err(err).
				Str("batch_id", batch.ID.String()).
				Str("notification_type", batch.Type).
				Msg("failed to dispatch activity notification digest")
			continue
		}
		if err := j.repo.DeleteClaimedActivityNotificationBatch(ctx, batch.ID, batch.UpdatedAt); err != nil {
			j.log.Error().Err(err).Str("batch_id", batch.ID.String()).Msg("failed to finish activity notification digest")
		}
	}
}

// heldSettlementStatus is the state a payment must still be in for news
// about it held overnight (services.heldOvernightTypes) to go out in the
// morning: "confirm this payment" only while it waits, an answer only while
// it stands. A payment cancelled, answered or deleted in the night is not
// announced at 07:00.
var heldSettlementStatus = map[string]models.SettlementStatus{
	models.NotificationTypeSettlementRequested: models.SettlementStatusPending,
	models.NotificationTypeSettlementConfirmed: models.SettlementStatusConfirmed,
	models.NotificationTypeSettlementDeclined:  models.SettlementStatusDeclined,
}

// stillTrue reports whether a batch's news still holds as it goes out.
func (j *ActivityNotificationDigest) stillTrue(ctx context.Context, batch activityNotificationBatch) (bool, error) {
	want, isSettlement := heldSettlementStatus[batch.Type]
	if !isSettlement && batch.Type != models.NotificationTypeMemberJoined {
		return true, nil
	}
	var payload models.NotificationPayload
	if json.Unmarshal(batch.Payload, &payload) != nil {
		return true, nil
	}
	id, err := uuid.Parse(payload.ID)
	if err != nil {
		return true, nil
	}
	if !isSettlement {
		// Joined in the night, and out again by the morning.
		return j.repo.LivesThere(ctx, batch.GroupID, id)
	}
	status, found, err := j.repo.SettlementStatus(ctx, id)
	if err != nil {
		return false, err
	}
	return found && status == want, nil
}

// renderActivityDigest turns a claimed batch into the notification to send. The
// stored payload is always the latest event's, so its deep link stays valid for
// the single-event replay and points at the most recent entity otherwise.
func renderActivityDigest(batch activityNotificationBatch) (string, string, string, models.NotificationPayload) {
	var payload models.NotificationPayload
	if len(batch.Payload) > 0 {
		_ = json.Unmarshal(batch.Payload, &payload)
	}
	payload.GroupID = batch.GroupID.String()
	payload.ActorName = batch.ActorName
	payload.Recipients = batch.RecipientIDs
	if batch.ItemCount <= 1 {
		return batch.Type, batch.Title, batch.Body, payload
	}

	names := joinDigestItemNames(batch.ItemNames, batch.ItemCount)
	count := fmt.Sprintf("%d", batch.ItemCount)
	switch batch.Type {
	case models.NotificationTypeMealPlanChanged:
		body := fmt.Sprintf("%s made %d changes to the meal plan in %s.", batch.ActorName, batch.ItemCount, batch.GroupName)
		if names != "" {
			body = fmt.Sprintf("%s made %d changes to the meal plan in %s: %s", batch.ActorName, batch.ItemCount, batch.GroupName, names)
		}
		payload.Screen = models.ScreenMealPlan
		payload.EntityType = models.EntityTypeMealPlan
		payload.EntityName = "Meal plan"
		payload.ItemName = batch.LastItemName
		payload.Copy = models.NewNotificationCopy(models.NotificationTemplateMealPlanChangedDigest, map[string]string{
			"actor_name":   batch.ActorName,
			"group_name":   batch.GroupName,
			"change_count": count,
			"item_names":   names,
		})
		return batch.Type, "Meal plan updated", body, payload
	case models.NotificationTypeExpenseCreated:
		body := fmt.Sprintf("%s added %d expenses in %s.", batch.ActorName, batch.ItemCount, batch.GroupName)
		if names != "" {
			body = fmt.Sprintf("%s added %d expenses in %s: %s", batch.ActorName, batch.ItemCount, batch.GroupName, names)
		}
		payload.Screen = models.ScreenExpenseDetail
		payload.EntityType = models.EntityTypeExpense
		payload.EntityName = batch.LastItemName
		payload.Copy = models.NewNotificationCopy(models.NotificationTemplateExpensesCreatedDigest, map[string]string{
			"actor_name":    batch.ActorName,
			"group_name":    batch.GroupName,
			"expense_count": count,
			"expense_names": names,
		})
		return batch.Type, "Expenses added", body, payload
	default:
		// Unknown coalesced type: fall back to the latest event's own copy with a
		// count so nothing is silently lost.
		body := fmt.Sprintf("%s (%d updates)", batch.Body, batch.ItemCount)
		return batch.Type, batch.Title, body, payload
	}
}

// batchIDs are the things a batch is about, as QueueActivityNotification
// collects them; a batch of one has only its own. None when a server of an
// older version queued part of it.
func batchIDs(batch activityNotificationBatch) []uuid.UUID {
	var about struct {
		ID  string   `json:"id"`
		IDs []string `json:"ids"`
	}
	_ = json.Unmarshal(batch.Payload, &about)
	if len(about.IDs) == 0 {
		about.IDs = []string{about.ID}
	}
	if len(about.IDs) != max(batch.ItemCount, 1) {
		return nil
	}
	var ids []uuid.UUID
	for _, s := range about.IDs {
		if id, err := uuid.Parse(s); err == nil && !slices.Contains(ids, id) {
			ids = append(ids, id)
		}
	}
	return ids
}

// detail adds to the news what it means to each person, read as it is now
// and not as it was when the burst began: whose dinner on which day, who paid
// how much and what the reader's share of it is. It answers false when
// everything the news was about is gone again, so there is nothing to tell.
func (j *ActivityNotificationDigest) detail(ctx context.Context, batch activityNotificationBatch, payload *models.NotificationPayload, now time.Time) bool {
	ids := batchIDs(batch)
	if len(ids) == 0 {
		return true
	}
	failed := func(err error) bool {
		// The news still goes out, in the words it was queued with.
		j.log.Warn().Err(err).Str("batch_id", batch.ID.String()).Msg("notification goes out without its details")
		return true
	}
	switch batch.Type {
	case models.NotificationTypeExpenseCreated:
		expenses, err := j.repo.Expenses(ctx, ids)
		if err != nil {
			return failed(err)
		}
		if len(expenses) == 0 {
			// Added and deleted again before anyone heard of it.
			return false
		}
		tellExpenses(payload, batch, expenses)
	case models.NotificationTypeMealPlanChanged:
		dinners, err := j.repo.Dinners(ctx, batch.GroupID, ids)
		if err != nil {
			return failed(err)
		}
		if len(dinners) == 0 || payload.Copy == nil {
			return true
		}
		today := householdtime.Midnight(now.In(householdtime.Location(batch.TimeZone)), 0)
		meals := make([]map[string]string, 0, len(dinners))
		for _, d := range dinners {
			meal := map[string]string{"name": d.Name}
			// A weekday says which day only for the week ahead.
			if days := int(d.Date.Sub(time.Date(today.Year(), today.Month(), today.Day(), 0, 0, 0, 0, time.UTC)).Hours() / 24); days >= 0 && days < 7 {
				meal["date"] = d.Date.Format(time.DateOnly)
			}
			meals = append(meals, meal)
		}
		sent, _ := json.Marshal(meals)
		payload.Copy.Params["meals"] = string(sent)
	}
	return true
}

// tellExpenses says of one expense who paid what, of several what the
// reader's share of them comes to.
func tellExpenses(payload *models.NotificationPayload, batch activityNotificationBatch, expenses []digestExpense) {
	payload.Each = map[uuid.UUID]map[string]string{}
	payload.ID = expenses[len(expenses)-1].ID.String()
	if len(expenses) == 1 {
		e := expenses[0]
		payload.Copy = models.NewNotificationCopy(models.NotificationTemplateExpenseCreated, map[string]string{
			"actor_name":   batch.ActorName,
			"expense_name": e.Name,
			"group_name":   batch.GroupName,
		})
		for id := range e.Shares {
			payload.Each[id] = models.ShareParams(id, e.Payer, e.PaidBy, e.Amount, e.Shares, e.Currency)
		}
		payload.Each[e.Payer] = models.ShareParams(e.Payer, e.Payer, e.PaidBy, e.Amount, e.Shares, e.Currency)
		return
	}
	var names []string
	shares := map[uuid.UUID]int64{}
	for _, e := range expenses {
		if len(names) < digestMaxNames {
			names = append(names, e.Name)
		}
		for id, share := range e.Shares {
			if id != e.Payer {
				shares[id] += share
			}
		}
	}
	payload.Copy.Params["expense_count"] = strconv.Itoa(len(expenses))
	payload.Copy.Params["expense_names"] = joinDigestItemNames(names, len(expenses))
	for id, share := range shares {
		payload.Each[id] = map[string]string{"share_minor": strconv.FormatInt(share, 10), "currency": expenses[0].Currency}
	}
}
