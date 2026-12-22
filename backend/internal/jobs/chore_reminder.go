package jobs

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/mitlist-app/mitlist/internal/householdtime"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// choreReminderWindow is how long after MorningHour a household's chores
// still go out, so a run the server missed is made up within the morning. A
// turn added later in its day is not pushed: the person sees it on Home.
const choreReminderWindow = 3

// ChoreReminder tells each person, once, on the morning a chore turn of theirs
// is due, which chores are theirs that day: one push per person and
// household at the household's MorningHour, listing them all. Runs hourly.
type ChoreReminder struct {
	repo       choreReminderRepo
	push       Pusher
	dispatcher NotificationDispatcher // preferred; push used as fallback
	log        *logger.Logger
}

// NewChoreReminder creates a new ChoreReminder.
func NewChoreReminder(db repositories.DBTX, push Pusher, log *logger.Logger) *ChoreReminder {
	return &ChoreReminder{repo: &choreReminderRepoImpl{db: db}, push: push, log: log}
}

// NewChoreReminderWithDispatcher creates a ChoreReminder that persists feed rows via the dispatcher.
func NewChoreReminderWithDispatcher(db repositories.DBTX, dispatcher NotificationDispatcher, log *logger.Logger) *ChoreReminder {
	return &ChoreReminder{repo: &choreReminderRepoImpl{db: db}, dispatcher: dispatcher, log: log}
}

func newChoreReminder(repo choreReminderRepo, push Pusher, log *logger.Logger) *ChoreReminder {
	return &ChoreReminder{repo: repo, push: push, log: log}
}

type pushPayload struct {
	Title string                     `json:"title"`
	Body  string                     `json:"body"`
	Data  models.NotificationPayload `json:"data"`
}

// choreTurn is a pending turn nobody has been reminded of, with what the
// reminder needs.
type choreTurn struct {
	AssignmentID uuid.UUID
	ChoreID      uuid.UUID
	UserID       uuid.UUID
	GroupID      uuid.UUID
	ChoreName    string
	DueDate      time.Time
	TimeZone     string
	// DayOnly marks a "log when done" turn (track_date_only), due on a day,
	// stored as that day's household midnight.
	DayOnly bool
}

// choreMorning is one person's reminder in one household: their turns due
// that day or before, earliest first.
type choreMorning struct {
	UserID  uuid.UUID
	GroupID uuid.UUID
	Turns   []choreTurn
	// Late is true when a turn is past due: a timed turn after its time, a
	// day-only turn after its day.
	Late bool
}

// Run executes the chore reminder job.
func (r *ChoreReminder) Run() { r.RunAt(time.Now()) }

// RunAt runs the job as if the time were now.
func (r *ChoreReminder) RunAt(now time.Time) {
	ctx, cancel := jobContext()
	defer cancel()
	// Every household's tomorrow starts within a day of now.
	turns, err := r.repo.ListUnremindedTurns(ctx, now.Add(24*time.Hour))
	if err != nil {
		r.log.Error().Err(err).Msg("failed to list pending chore turns")
		return
	}
	for _, m := range choreMornings(turns, now) {
		if err := r.remind(ctx, m, now); err != nil {
			r.log.Error().Err(err).Str("user_id", m.UserID.String()).Msg("failed to send chore reminder")
		}
	}
}

// choreMornings picks the turns whose household is in its reminder morning
// and that are due by the end of its day, one reminder per person and
// household.
func choreMornings(turns []choreTurn, now time.Time) []choreMorning {
	type key struct{ user, group uuid.UUID }
	byKey := map[key]*choreMorning{}
	var order []key
	for _, t := range turns {
		local := now.In(householdtime.Location(t.TimeZone))
		h := local.Hour()
		if h < householdtime.MorningHour || h >= householdtime.MorningHour+choreReminderWindow {
			continue
		}
		if !dueBeforeTomorrow(t.DueDate, local) {
			continue
		}
		k := key{t.UserID, t.GroupID}
		m, ok := byKey[k]
		if !ok {
			m = &choreMorning{UserID: t.UserID, GroupID: t.GroupID}
			byKey[k] = m
			order = append(order, k)
		}
		m.Turns = append(m.Turns, t)
		// First reminded after its time (a day-only turn: after its day):
		// handed on, reassigned or moved there, or due early this morning.
		lateAfter := local
		if t.DayOnly {
			lateAfter = time.Date(local.Year(), local.Month(), local.Day(), 0, 0, 0, 0, local.Location())
		}
		if t.DueDate.Before(lateAfter) {
			m.Late = true
		}
	}
	out := make([]choreMorning, 0, len(order))
	for _, k := range order {
		m := byKey[k]
		sort.SliceStable(m.Turns, func(i, j int) bool { return m.Turns[i].DueDate.Before(m.Turns[j].DueDate) })
		out = append(out, *m)
	}
	return out
}

func (r *ChoreReminder) remind(ctx context.Context, m choreMorning, now time.Time) error {
	ids := make([]uuid.UUID, len(m.Turns))
	for i, t := range m.Turns {
		ids[i] = t.AssignmentID
	}
	// Another replica (or an earlier run) may hold some of them.
	won, err := r.repo.ClaimTurns(ctx, ids)
	if err != nil {
		return fmt.Errorf("claim chore turns: %w", err)
	}
	m.Turns = keepTurns(m.Turns, won)
	if len(m.Turns) == 0 {
		return nil
	}
	ids = ids[:0]
	for _, t := range m.Turns {
		ids = append(ids, t.AssignmentID)
	}

	pref, err := r.repo.GetUserPreference(ctx, m.UserID, m.GroupID)
	if err != nil {
		r.log.Warn().Err(err).Str("user_id", m.UserID.String()).Msg("failed to load notification preference")
		// Conservative: skip push if we can't verify preferences.
		return nil
	}
	if !pref.ChoreDueDayOf {
		return r.repo.MarkRemindersSent(ctx, ids, now.UTC())
	}

	title, body, payload := choreMorningCopy(m)
	nType := models.NotificationTypeChoreDueDayOf
	if r.dispatcher != nil {
		var dispatchErr error
		if reliable, ok := r.dispatcher.(ReliableNotificationDispatcher); ok {
			dispatchErr = reliable.DispatchToUsersAndWait(ctx, []uuid.UUID{m.UserID}, m.GroupID, nType, title, body, payload)
		} else {
			dispatchErr = r.dispatcher.DispatchToUsers(ctx, []uuid.UUID{m.UserID}, m.GroupID, nType, title, body, payload)
		}
		// Its inbox entry is saved: the next try would be tomorrow's morning,
		// pushing a phone that refuses it every day the turn stays open.
		if errors.Is(dispatchErr, models.ErrPushUndelivered) {
			r.log.Warn().Err(dispatchErr).Str("user_id", m.UserID.String()).
				Msg("chore reminder push undeliverable; left to the inbox")
			dispatchErr = nil
		}
		if dispatchErr != nil {
			return fmt.Errorf("dispatch chore reminder: %w", dispatchErr)
		}
		return r.repo.MarkRemindersSent(ctx, ids, now.UTC())
	}
	if !pref.PushEnabled {
		return r.repo.MarkRemindersSent(ctx, ids, now.UTC())
	}
	data, _ := json.Marshal(pushPayload{Title: title, Body: body, Data: payload})
	if err := r.push.SendToUser(m.UserID, string(data)); err != nil {
		r.log.Warn().Err(err).Str("user_id", m.UserID.String()).Msg("failed to send chore reminder push")
		return nil
	}
	return r.repo.MarkRemindersSent(ctx, ids, now.UTC())
}

func keepTurns(turns []choreTurn, ids []uuid.UUID) []choreTurn {
	keep := make(map[uuid.UUID]bool, len(ids))
	for _, id := range ids {
		keep[id] = true
	}
	out := turns[:0:0]
	for _, t := range turns {
		if keep[t.AssignmentID] {
			out = append(out, t)
		}
	}
	return out
}

// choreMorningCopy is the reminder's words: one chore keeps the
// single-chore copy older apps know (due today, or overdue when it is
// late); several list the names, which the app localizes from the
// chores_today template.
func choreMorningCopy(m choreMorning) (string, string, models.NotificationPayload) {
	first := m.Turns[0]
	payload := models.NotificationPayload{
		Screen:     models.ScreenChoreDetail,
		EntityType: models.EntityTypeChore,
		ID:         first.ChoreID.String(),
		GroupID:    m.GroupID.String(),
		// A turn moved to another time is reminded again, as a new notification.
		DedupeKey: "chore-reminder:" + first.AssignmentID.String() + ":" + strconv.FormatInt(first.DueDate.Unix(), 10),
	}
	if len(m.Turns) == 1 {
		params := map[string]string{"chore_name": first.ChoreName}
		if m.Late {
			payload.Copy = models.NewNotificationCopy(models.NotificationTemplateChoreOverdue, params)
			return "Chore overdue", first.ChoreName + " is overdue", payload
		}
		payload.Copy = models.NewNotificationCopy(models.NotificationTemplateChoreDueToday, params)
		return "Chore due today", first.ChoreName + " is due today", payload
	}
	names := make([]string, len(m.Turns))
	for i, t := range m.Turns {
		names[i] = t.ChoreName
	}
	payload.Copy = models.NewNotificationCopy(models.NotificationTemplateChoresToday, map[string]string{
		"chore_names": strings.Join(names, ", "),
		"chore_count": fmt.Sprintf("%d", len(names)),
	})
	return "Your chores today", strings.Join(names, ", "), payload
}

type choreReminderRepoImpl struct {
	db repositories.DBTX
}

func (r *choreReminderRepoImpl) ListUnremindedTurns(ctx context.Context, cutoff time.Time) ([]choreTurn, error) {
	rows, err := r.db.Query(ctx, `
		SELECT a.id, a.chore_id, a.user_id, c.group_id, c.name, a.due_date, household_time_zone(c.group_id), c.track_date_only
		FROM chore_assignments a
		JOIN chores c ON c.id = a.chore_id
		WHERE a.status = 'pending'
		  -- A paused chore keeps its turn, but nobody is reminded of it.
		  AND c.is_active
		  AND a.due_date IS NOT NULL
		  AND a.due_date <= $1
		  AND a.reminder_sent_at IS NULL
		  AND (a.reminder_claimed_at IS NULL OR a.reminder_claimed_at < NOW() - INTERVAL '5 minutes')
		  -- Someone away hears nothing about chores until they are back.
		  AND NOT EXISTS (
			SELECT 1
			FROM member_away ma
			WHERE ma.group_id = c.group_id
			  AND ma.user_id = a.user_id
			  AND (NOW() AT TIME ZONE household_time_zone(c.group_id))::date BETWEEN ma.starts_on AND ma.ends_on
		  )
		ORDER BY a.due_date ASC
	`, cutoff)
	if err != nil {
		return nil, fmt.Errorf("query pending chore turns: %w", err)
	}
	defer rows.Close()
	var turns []choreTurn
	for rows.Next() {
		var t choreTurn
		if err := rows.Scan(&t.AssignmentID, &t.ChoreID, &t.UserID, &t.GroupID, &t.ChoreName, &t.DueDate, &t.TimeZone, &t.DayOnly); err != nil {
			return nil, fmt.Errorf("scan chore turn: %w", err)
		}
		turns = append(turns, t)
	}
	return turns, rows.Err()
}

func (r *choreReminderRepoImpl) ClaimTurns(ctx context.Context, ids []uuid.UUID) ([]uuid.UUID, error) {
	rows, err := r.db.Query(ctx, `
		UPDATE chore_assignments
		SET reminder_claimed_at = NOW()
		WHERE id = ANY($1)
		  AND status = 'pending'
		  AND reminder_sent_at IS NULL
		  AND (reminder_claimed_at IS NULL OR reminder_claimed_at < NOW() - INTERVAL '5 minutes')
		RETURNING id
	`, ids)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var won []uuid.UUID
	for rows.Next() {
		var id uuid.UUID
		if err := rows.Scan(&id); err != nil {
			return nil, err
		}
		won = append(won, id)
	}
	return won, rows.Err()
}

func (r *choreReminderRepoImpl) MarkRemindersSent(ctx context.Context, ids []uuid.UUID, sentAt time.Time) error {
	_, err := r.db.Exec(ctx, `
		UPDATE chore_assignments
		SET reminder_sent_at = $2, reminder_claimed_at = NULL
		WHERE id = ANY($1) AND reminder_sent_at IS NULL
		  -- Still claimed: a turn handed on or moved while its reminder went
		  -- out lost the claim, and is reminded again as it is now.
		  AND reminder_claimed_at IS NOT NULL
	`, ids, sentAt)
	return err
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
