package jobs

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"strconv"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/householdtime"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// ChoreReminder reminds assignees of their pending turns, once per turn, at
// 09:00 in the turn's household. Run hourly. A turn is reminded on its day as
// due today (the day-of preference), or the day before as due soon when it
// falls before the next 09:00 (the due-soon preference). A day-only turn is
// due all its day, so it is always reminded on its day.
type ChoreReminder struct {
	repo       choreReminderRepo
	push       Pusher
	dispatcher NotificationDispatcher // preferred; push used as fallback
	log        *logger.Logger
	now        func() time.Time
}

// NewChoreReminder creates a new ChoreReminder.
func NewChoreReminder(db repositories.DBTX, push Pusher, log *logger.Logger) *ChoreReminder {
	return &ChoreReminder{repo: &choreReminderRepoImpl{db: db}, push: push, log: log, now: time.Now}
}

// NewChoreReminderWithDispatcher creates a ChoreReminder that persists feed rows via the dispatcher.
func NewChoreReminderWithDispatcher(db repositories.DBTX, dispatcher NotificationDispatcher, log *logger.Logger) *ChoreReminder {
	return &ChoreReminder{repo: &choreReminderRepoImpl{db: db}, dispatcher: dispatcher, log: log, now: time.Now}
}

func newChoreReminder(repo choreReminderRepo, push Pusher, log *logger.Logger) *ChoreReminder {
	return &ChoreReminder{repo: repo, push: push, log: log, now: time.Now}
}

type pushPayload struct {
	Title string                     `json:"title"`
	Body  string                     `json:"body"`
	Data  models.NotificationPayload `json:"data"`
}

// Run executes the chore reminder job.
func (r *ChoreReminder) Run() {
	ctx := context.Background()
	r.log.Info().Msg("chore reminder job started")

	now := r.now()
	// 25 hours covers a day the clocks go back; each household's own cut-off,
	// the next 09:00 there, is applied below.
	turns, err := r.repo.ListUnremindedTurns(ctx, now.UTC().Add(25*time.Hour))
	if err != nil {
		r.log.Error().Err(err).Msg("failed to list pending assignments")
		return
	}
	var morning []uuid.UUID
	dayOnly := map[uuid.UUID]bool{}
	for _, t := range turns {
		dayOnly[t.ID] = t.DayOnly
		local := now.In(householdtime.Location(t.TimeZone))
		if local.Hour() != morningHour || t.DueDate.After(local.AddDate(0, 0, 1)) {
			continue
		}
		if !t.DayOnly || dueBeforeTomorrow(t.DueDate, local) {
			morning = append(morning, t.ID)
		}
	}
	if len(morning) == 0 {
		return
	}
	assignments, err := r.repo.ClaimReminders(ctx, morning)
	if err != nil {
		r.log.Error().Err(err).Msg("failed to claim chore reminders")
		return
	}

	for _, a := range assignments {
		if err := r.remindAssignment(ctx, a, dayOnly[a.ID]); err != nil {
			r.log.Error().Err(err).Str("assignment_id", a.ID.String()).Msg("failed to send chore reminder")
		}
	}
}

func (r *ChoreReminder) remindAssignment(ctx context.Context, a models.ChoreAssignment, dayOnly bool) error {
	groupID, zone, err := r.repo.GetChoreHousehold(ctx, a.ChoreID)
	if err != nil {
		return fmt.Errorf("get chore group: %w", err)
	}

	pref, err := r.repo.GetUserPreference(ctx, a.UserID, groupID)
	if err != nil {
		r.log.Warn().Err(err).Str("user_id", a.UserID.String()).Msg("failed to load notification preference")
		// Conservative: skip push if we can't verify preferences.
		return nil
	}
	nType := models.NotificationTypeChoreDue
	title := "Chore due soon"
	bodySuffix := " is due soon"
	template := models.NotificationTemplateChoreDueSoon
	enabled := pref.ChoreDue
	if a.DueDate != nil {
		local := r.now().In(householdtime.Location(zone))
		if dueBeforeTomorrow(*a.DueDate, local) {
			nType = models.NotificationTypeChoreDueDayOf
			title = "Chore due today"
			bodySuffix = " is due today"
			template = models.NotificationTemplateChoreDueToday
			enabled = pref.ChoreDueDayOf
		}
		// First reminded after its time (a day-only turn: after its day):
		// handed on, reassigned or moved there, or due early this morning.
		lateAfter := local
		if dayOnly {
			lateAfter = time.Date(local.Year(), local.Month(), local.Day(), 0, 0, 0, 0, local.Location())
		}
		if a.DueDate.Before(lateAfter) {
			title = "Chore overdue"
			bodySuffix = " is overdue"
			template = models.NotificationTemplateChoreOverdue
		}
	}
	if !enabled && nType == models.NotificationTypeChoreDue {
		// Not wanted the day before: tomorrow's run reminds it as due today.
		return nil
	}
	if !enabled {
		r.log.Debug().
			Str("user_id", a.UserID.String()).
			Str("chore_id", a.ChoreID.String()).
			Msg("skipping chore reminder: user opted out")
		return r.repo.MarkReminderSent(ctx, a.ID, time.Now().UTC())
	}

	choreName, err := r.repo.GetChoreName(ctx, a.ChoreID)
	if err != nil {
		return fmt.Errorf("get chore name: %w", err)
	}

	notifPayload := models.NotificationPayload{
		Screen:     models.ScreenChoreDetail,
		EntityType: models.EntityTypeChore,
		ID:         a.ChoreID.String(),
		GroupID:    groupID.String(),
		// A turn moved to another time is reminded again, as a new notification.
		DedupeKey: "chore-reminder:" + a.ID.String() + ":" + strconv.FormatInt(a.DueDate.Unix(), 10),
	}
	notifPayload.Copy = models.NewNotificationCopy(template, map[string]string{
		"chore_name": choreName,
	})

	if r.dispatcher != nil {
		var dispatchErr error
		if reliable, ok := r.dispatcher.(ReliableNotificationDispatcher); ok {
			dispatchErr = reliable.DispatchToUsersAndWait(ctx, []uuid.UUID{a.UserID}, groupID, nType,
				title, choreName+bodySuffix, notifPayload)
		} else {
			dispatchErr = r.dispatcher.DispatchToUsers(ctx, []uuid.UUID{a.UserID}, groupID, nType,
				title, choreName+bodySuffix, notifPayload)
		}
		// Its inbox entry is saved: the next try would be tomorrow's 09:00,
		// pushing a phone that refuses it every day the turn stays open.
		if errors.Is(dispatchErr, models.ErrPushUndelivered) {
			r.log.Warn().Err(dispatchErr).Str("assignment_id", a.ID.String()).
				Msg("chore reminder push undeliverable; left to the inbox")
			dispatchErr = nil
		}
		if dispatchErr != nil {
			err := fmt.Errorf("dispatch chore reminder: %w", dispatchErr)
			r.log.Warn().Err(err).Str("assignment_id", a.ID.String()).Msg("failed to dispatch chore reminder")
			return err
		}
		if err := r.repo.MarkReminderSent(ctx, a.ID, time.Now().UTC()); err != nil {
			return fmt.Errorf("mark reminder sent: %w", err)
		}
		r.log.Info().Str("assignment_id", a.ID.String()).Str("user_id", a.UserID.String()).Msg("chore reminder dispatched")
		return nil
	}
	if !pref.PushEnabled {
		return r.repo.MarkReminderSent(ctx, a.ID, time.Now().UTC())
	}

	pushPayload := pushPayload{
		Title: title,
		Body:  choreName + bodySuffix,
		Data:  notifPayload,
	}
	data, _ := json.Marshal(pushPayload)
	pushErr := r.push.SendToUser(a.UserID, string(data))
	if pushErr != nil {
		r.log.Warn().Err(pushErr).Str("assignment_id", a.ID.String()).Msg("failed to send chore reminder push")
	} else {
		if err := r.repo.MarkReminderSent(ctx, a.ID, time.Now().UTC()); err != nil {
			return fmt.Errorf("mark reminder sent: %w", err)
		}
		r.log.Info().Str("assignment_id", a.ID.String()).Str("user_id", a.UserID.String()).Msg("chore reminder sent")
	}
	return nil
}

type choreReminderRepoImpl struct {
	db repositories.DBTX
}

// unremindedTurn is a pending turn whose reminder has not gone out, with its
// household's time zone.
type unremindedTurn struct {
	ID       uuid.UUID
	TimeZone string
	DueDate  time.Time
	// DayOnly marks a "log when done" turn (track_date_only), due on a day,
	// stored as that day's household midnight.
	DayOnly bool
}

func (r *choreReminderRepoImpl) ListUnremindedTurns(ctx context.Context, cutoff time.Time) ([]unremindedTurn, error) {
	rows, err := r.db.Query(ctx, `
		SELECT a.id, household_time_zone(c.group_id), a.due_date, c.track_date_only
		FROM chore_assignments a
		JOIN chores c ON c.id = a.chore_id
		WHERE a.status = 'pending'
		  AND c.is_active
		  AND a.due_date IS NOT NULL
		  AND a.due_date <= $1
		  AND a.reminder_sent_at IS NULL
	`, cutoff)
	if err != nil {
		return nil, fmt.Errorf("query unreminded turns: %w", err)
	}
	defer rows.Close()
	var turns []unremindedTurn
	for rows.Next() {
		var t unremindedTurn
		if err := rows.Scan(&t.ID, &t.TimeZone, &t.DueDate, &t.DayOnly); err != nil {
			return nil, fmt.Errorf("scan unreminded turn: %w", err)
		}
		turns = append(turns, t)
	}
	return turns, rows.Err()
}

// ClaimReminders claims the reminders of the given turns that are still
// pending and unsent, skipping any another node holds, so two nodes never
// remind the same turn.
func (r *choreReminderRepoImpl) ClaimReminders(ctx context.Context, ids []uuid.UUID) ([]models.ChoreAssignment, error) {
	query := `
		WITH due AS (
			SELECT id
			FROM chore_assignments
			WHERE id = ANY($1)
			  AND status = 'pending'
			  AND due_date IS NOT NULL
			  AND reminder_sent_at IS NULL
			  AND (reminder_claimed_at IS NULL OR reminder_claimed_at < NOW() - INTERVAL '5 minutes')
			ORDER BY due_date ASC
			FOR UPDATE SKIP LOCKED
		), claimed AS (
			UPDATE chore_assignments AS assignment
			SET reminder_claimed_at = NOW()
			FROM due
			WHERE assignment.id = due.id
			RETURNING assignment.id, assignment.chore_id, assignment.user_id,
				assignment.status, assignment.due_date, assignment.assigned_at,
				assignment.completed_at, assignment.reminder_sent_at
		)
		SELECT id, chore_id, user_id, status, due_date, assigned_at, completed_at, reminder_sent_at
		FROM claimed
	`
	rows, err := r.db.Query(ctx, query, ids)
	if err != nil {
		return nil, fmt.Errorf("query pending assignments: %w", err)
	}
	defer rows.Close()

	var assignments []models.ChoreAssignment
	for rows.Next() {
		var a models.ChoreAssignment
		if err := rows.Scan(
			&a.ID, &a.ChoreID, &a.UserID, &a.Status,
			&a.DueDate, &a.AssignedAt, &a.CompletedAt, &a.ReminderSentAt,
		); err != nil {
			return nil, fmt.Errorf("scan assignment: %w", err)
		}
		assignments = append(assignments, a)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("rows error: %w", err)
	}
	return assignments, nil
}

func (r *choreReminderRepoImpl) MarkReminderSent(ctx context.Context, assignmentID uuid.UUID, sentAt time.Time) error {
	_, err := r.db.Exec(ctx, `
		UPDATE chore_assignments
		SET reminder_sent_at = $2, reminder_claimed_at = NULL
		WHERE id = $1 AND reminder_sent_at IS NULL
		  -- Still claimed: a turn handed on or moved while its reminder went
		  -- out lost the claim, and is reminded again as it is now.
		  AND reminder_claimed_at IS NOT NULL
	`, assignmentID, sentAt)
	return err
}

func (r *choreReminderRepoImpl) GetChoreName(ctx context.Context, choreID uuid.UUID) (string, error) {
	var name string
	err := r.db.QueryRow(ctx, `SELECT name FROM chores WHERE id = $1`, choreID).Scan(&name)
	if err != nil {
		return "", err
	}
	return name, nil
}

func (r *choreReminderRepoImpl) GetChoreHousehold(ctx context.Context, choreID uuid.UUID) (uuid.UUID, string, error) {
	var groupID uuid.UUID
	var zone string
	err := r.db.QueryRow(ctx, `SELECT group_id, household_time_zone(group_id) FROM chores WHERE id = $1`, choreID).Scan(&groupID, &zone)
	return groupID, zone, err
}

// dueBeforeTomorrow reports whether due falls before the next midnight of
// now's calendar (the household's), i.e. the turn is due today.
func dueBeforeTomorrow(due, now time.Time) bool {
	tomorrow := time.Date(now.Year(), now.Month(), now.Day()+1, 0, 0, 0, 0, now.Location())
	return due.Before(tomorrow)
}

func (r *choreReminderRepoImpl) GetUserPreference(ctx context.Context, userID, groupID uuid.UUID) (*models.NotificationPreference, error) {
	var p models.NotificationPreference
	err := r.db.QueryRow(ctx, `
		SELECT id, user_id, group_id, chore_due, chore_due_day_of, list_item_added,
			expense_created, meal_plan_changed, weekly_digest, pinwall_reminder, push_enabled, created_at, updated_at
		FROM notification_preferences
		WHERE user_id = $1 AND group_id = $2
	`, userID, groupID).Scan(
		&p.ID, &p.UserID, &p.GroupID, &p.ChoreDue, &p.ChoreDueDayOf, &p.ListItemAdded,
		&p.ExpenseCreated, &p.MealPlanChanged, &p.WeeklyDigest, &p.PinwallReminder, &p.PushEnabled,
		&p.CreatedAt, &p.UpdatedAt,
	)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			// Return defaults when no preference row exists.
			return models.DefaultNotificationPreference(userID, groupID), nil
		}
		return nil, err
	}
	return &p, nil
}
