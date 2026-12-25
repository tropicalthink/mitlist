package jobs

import (
	"context"
	"encoding/json"
	"errors"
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

// WeeklySummary aggregates each household's past week and sends its members a
// summary on Monday at the household's MorningHour. Runs hourly.
type WeeklySummary struct {
	repo       weeklySummaryRepo
	push       Pusher
	dispatcher NotificationDispatcher // preferred; push used as fallback
	log        *logger.Logger
	now        func() time.Time
	// started is when this server came up: a household whose nine o'clock
	// was before that may have missed its summary.
	started time.Time
}

const weeklySummaryAdvisoryLockKey int64 = 0x6d69746c697374

type weeklySummaryClaimer interface {
	TryClaim(context.Context) (release func() error, acquired bool, err error)
}

// weeklySummaryLedger tells which households already had their digest. The
// claim only covers a run in progress: another node can claim right after the
// first one finished or died partway (clock drift, a slow tick, a restart at
// 09:00).
type weeklySummaryLedger interface {
	HouseholdsSentSince(context.Context, time.Time) (map[uuid.UUID]bool, error)
}

// NewWeeklySummary creates a new WeeklySummary job.
func NewWeeklySummary(db repositories.DBTX, push Pusher, log *logger.Logger) *WeeklySummary {
	return &WeeklySummary{repo: &weeklySummaryRepoImpl{db: db}, push: push, log: log, now: time.Now, started: time.Now()}
}

// NewWeeklySummaryWithDispatcher creates a WeeklySummary that persists feed rows via the dispatcher.
func NewWeeklySummaryWithDispatcher(db repositories.DBTX, dispatcher NotificationDispatcher, log *logger.Logger) *WeeklySummary {
	return &WeeklySummary{repo: &weeklySummaryRepoImpl{db: db}, dispatcher: dispatcher, log: log, now: time.Now, started: time.Now()}
}

// WithClock makes the job read the time from now (tests).
func (s *WeeklySummary) WithClock(now func() time.Time) *WeeklySummary {
	s.now, s.started = now, now()
	return s
}

func newWeeklySummary(repo weeklySummaryRepo, push Pusher, log *logger.Logger) *WeeklySummary {
	return &WeeklySummary{repo: repo, push: push, log: log, now: time.Now}
}

// Run executes the weekly summary job.
func (s *WeeklySummary) Run() { s.RunAt(s.now()) }

// RunAt runs the job as if the time were now.
func (s *WeeklySummary) RunAt(now time.Time) {
	// Most hours it is Monday morning nowhere: skip the week's scan.
	if !mondayMorningSomewhere(now) {
		return
	}
	// Done before the next hour's run.
	ctx, cancel := context.WithTimeout(context.Background(), 50*time.Minute)
	defer cancel()
	s.log.Info().Msg("weekly summary job started")
	if claimer, ok := s.repo.(weeklySummaryClaimer); ok {
		release, acquired, err := claimer.TryClaim(ctx)
		if err != nil {
			s.log.Error().Err(err).Msg("failed to claim weekly summary job")
			return
		}
		if !acquired {
			s.log.Info().Msg("weekly summary already running on another replica")
			return
		}
		defer func() {
			if err := release(); err != nil && !errors.Is(err, pgx.ErrTxClosed) {
				s.log.Error().Err(err).Msg("failed to release weekly summary claim")
			}
		}()
	}

	var sent map[uuid.UUID]bool
	if ledger, ok := s.repo.(weeklySummaryLedger); ok {
		var err error
		sent, err = ledger.HouseholdsSentSince(ctx, now.UTC().Add(-24*time.Hour))
		if err != nil {
			s.log.Error().Err(err).Msg("failed to check for an earlier weekly summary")
			return
		}
	}

	since := now.UTC().Add(-7 * 24 * time.Hour)

	activities, err := s.repo.ListWeeklyActivity(ctx, since)
	if err != nil {
		s.log.Error().Err(err).Msg("failed to query weekly activity")
		return
	}

	for _, act := range activities {
		if sent[act.GroupID] {
			continue // sent by another replica or an earlier run
		}
		if !s.dueIn(now.In(householdtime.Location(act.TimeZone))) {
			continue
		}
		story, err := s.repo.WeekStory(ctx, act.GroupID, now, act.TimeZone)
		if err != nil {
			s.log.Error().Err(err).Str("group_id", act.GroupID.String()).Msg("failed to read the week's story")
			continue
		}
		// A week with nothing done and nothing coming says nothing.
		if !story.Done() && !story.Ahead() {
			continue
		}
		s.log.Info().
			Str("group_id", act.GroupID.String()).
			Int("activity_count", act.Count).
			Msg("weekly activity summary")

		if err := s.notifyMembers(ctx, act.GroupID, act.Name, story, now.In(householdtime.Location(act.TimeZone))); err != nil {
			s.log.Error().Err(err).Str("group_id", act.GroupID.String()).Msg("failed to notify members")
		}
	}
}

// dueIn reports whether a household's summary goes out at local, its time:
// at nine, or later that morning when this server was not up at nine. Only
// then, as HouseholdsSentSince cannot see a summary the people it reached
// have since dismissed.
func (s *WeeklySummary) dueIn(local time.Time) bool {
	if !mondayMorning(local) {
		return false
	}
	nine := time.Date(local.Year(), local.Month(), local.Day(), householdtime.MorningHour, 0, 0, 0, local.Location())
	return local.Hour() == householdtime.MorningHour || s.started.After(nine)
}

// mondayMorning reports whether local (a household's time) is in the hours
// its weekly summary can go out.
func mondayMorning(local time.Time) bool {
	h := local.Hour()
	return local.Weekday() == time.Monday && h >= householdtime.MorningHour && h < householdtime.MorningHour+choreReminderWindow
}

// mondayMorningSomewhere reports whether some zone (UTC-12 to UTC+14, in
// quarter hours) is in its Monday summary hours now.
func mondayMorningSomewhere(now time.Time) bool {
	for off := -12 * time.Hour; off <= 14*time.Hour; off += 15 * time.Minute {
		if mondayMorning(now.UTC().Add(off)) {
			return true
		}
	}
	return false
}

// weekStoryTitle heads the Monday push; the app says it in its own language.
const weekStoryTitle = "Your week at home"

// weekStoryText says the week in English, as the app's template does in each
// language: "Last week: 6 chores done, 14 things bought. This week: Rent due
// Friday, 4 meals planned." Older apps show it as sent.
func weekStoryText(s models.WeekStory, local time.Time) string {
	plural := func(n int, one, many string) string {
		if n == 1 {
			return "1 " + one
		}
		return fmt.Sprintf("%d %s", n, many)
	}
	var done []string
	if s.ChoresDone > 0 {
		done = append(done, plural(s.ChoresDone, "chore done", "chores done"))
	}
	if s.ItemsBought > 0 {
		done = append(done, plural(s.ItemsBought, "thing bought", "things bought"))
	}
	if s.MealsHad > 0 {
		done = append(done, plural(s.MealsHad, "meal on the plan", "meals on the plan"))
	}
	var ahead []string
	today := time.Date(local.Year(), local.Month(), local.Day(), 0, 0, 0, 0, time.UTC)
	for _, bill := range s.BillsAhead {
		due, err := time.Parse("2006-01-02", bill.Due)
		if err != nil {
			continue
		}
		switch days := int(due.Sub(today).Hours() / 24); days {
		case 0:
			ahead = append(ahead, bill.Name+" due today")
		case 1:
			ahead = append(ahead, bill.Name+" due tomorrow")
		default:
			ahead = append(ahead, bill.Name+" due "+due.Weekday().String())
		}
	}
	if s.ChoresAhead > 0 {
		ahead = append(ahead, plural(s.ChoresAhead, "chore due", "chores due"))
	}
	if s.MealsAhead > 0 {
		ahead = append(ahead, plural(s.MealsAhead, "meal planned", "meals planned"))
	}
	var parts []string
	if len(done) > 0 {
		parts = append(parts, "Last week: "+strings.Join(done, ", ")+".")
	}
	if len(ahead) > 0 {
		parts = append(parts, "This week: "+strings.Join(ahead, ", ")+".")
	}
	return strings.Join(parts, " ")
}

// weekStoryParams are the weekly_week template's parameters: the counts as
// numbers and the bills as JSON [{"name","due"}].
func weekStoryParams(s models.WeekStory) map[string]string {
	bills := s.BillsAhead
	if bills == nil {
		bills = []models.WeekBill{}
	}
	billsJSON, _ := json.Marshal(bills)
	return map[string]string{
		"chores_done":  fmt.Sprintf("%d", s.ChoresDone),
		"items_bought": fmt.Sprintf("%d", s.ItemsBought),
		"meals_had":    fmt.Sprintf("%d", s.MealsHad),
		"chores_ahead": fmt.Sprintf("%d", s.ChoresAhead),
		"meals_ahead":  fmt.Sprintf("%d", s.MealsAhead),
		"bills":        string(billsJSON),
	}
}

func (s *WeeklySummary) notifyMembers(ctx context.Context, groupID uuid.UUID, name string, story models.WeekStory, local time.Time) error {
	members, err := s.repo.ListGroupMembers(ctx, groupID)
	if err != nil {
		return fmt.Errorf("query members: %w", err)
	}

	// The email subject and body; the app and web push draw their own copy
	// from the template. The title names the household: someone in two gets
	// two.
	title := weekStoryTitle
	if name != "" {
		title = "Your week in " + name
	}
	params := weekStoryParams(story)
	params["group_name"] = name
	body := weekStoryText(story, local)
	notifPayload := models.NotificationPayload{
		Screen:  models.ScreenWeeklySummary,
		GroupID: groupID.String(),
		Copy:    models.NewNotificationCopy(models.NotificationTemplateWeeklyWeek, params),
	}

	// Someone away gets no summary that week.
	var away map[uuid.UUID]bool
	if reader, ok := s.repo.(weeklySummaryAwayReader); ok {
		if away, err = reader.MembersAwayToday(ctx, groupID); err != nil {
			s.log.Warn().Err(err).Str("group_id", groupID.String()).Msg("failed to read who is away")
		}
	}
	home := make([]uuid.UUID, 0, len(members))
	for _, id := range members {
		if !away[id] {
			home = append(home, id)
		}
	}
	members = home

	if s.dispatcher != nil {
		if len(away) > 0 {
			if len(members) == 0 {
				return nil
			}
			if err := s.dispatcher.DispatchToUsers(ctx, members, groupID, models.NotificationTypeWeeklyDigest,
				title, body, notifPayload); err != nil {
				s.log.Error().Err(err).Str("group_id", groupID.String()).Msg("failed to dispatch weekly summary")
			}
			return nil
		}
		if err := s.dispatcher.DispatchToGroup(ctx, groupID, uuid.Nil, models.NotificationTypeWeeklyDigest,
			title, body, notifPayload); err != nil {
			s.log.Error().Err(err).Str("group_id", groupID.String()).Msg("failed to dispatch weekly summary")
		}
		return nil
	}

	pushPayload := map[string]interface{}{
		"title": title,
		"body":  body,
		"data":  notifPayload,
	}
	payloadBytes, _ := json.Marshal(pushPayload)
	payload := string(payloadBytes)

	for _, userID := range members {
		pref, err := s.repo.GetUserPreference(ctx, userID, groupID)
		if err != nil {
			s.log.Warn().Err(err).Str("user_id", userID.String()).Msg("failed to load preference")
			continue
		}
		if !pref.PushEnabled || !pref.WeeklyDigest {
			s.log.Debug().
				Str("user_id", userID.String()).
				Str("group_id", groupID.String()).
				Msg("skipping weekly digest: user opted out")
			continue
		}

		if err := s.push.SendToUser(userID, payload); err != nil {
			s.log.Warn().Err(err).Str("user_id", userID.String()).Msg("failed to send weekly summary push")
		}
	}
	return nil
}

// weeklySummaryAwayReader is the part of the repository that knows who is
// away; a repository without it (a test double) has nobody away.
type weeklySummaryAwayReader interface {
	MembersAwayToday(ctx context.Context, groupID uuid.UUID) (map[uuid.UUID]bool, error)
}

// MembersAwayToday returns the household's current members away today, in
// its own time zone.
func (r *weeklySummaryRepoImpl) MembersAwayToday(ctx context.Context, groupID uuid.UUID) (map[uuid.UUID]bool, error) {
	rows, err := r.db.Query(ctx, `
		SELECT ma.user_id FROM member_away ma
		INNER JOIN group_memberships gm
			ON gm.group_id = ma.group_id AND gm.user_id = ma.user_id AND gm.left_at IS NULL
		WHERE ma.group_id = $1
		  AND (NOW() AT TIME ZONE household_time_zone(ma.group_id))::date BETWEEN ma.starts_on AND ma.ends_on
	`, groupID)
	if err != nil {
		return nil, fmt.Errorf("query members away: %w", err)
	}
	defer rows.Close()
	away := map[uuid.UUID]bool{}
	for rows.Next() {
		var id uuid.UUID
		if err := rows.Scan(&id); err != nil {
			return nil, fmt.Errorf("scan member away: %w", err)
		}
		away[id] = true
	}
	return away, rows.Err()
}

type weeklySummaryRepoImpl struct {
	db repositories.DBTX
}

// TryClaim holds a transaction-scoped PostgreSQL advisory lock for the whole
// run. Only one API replica can produce the weekly digest at a time.
func (r *weeklySummaryRepoImpl) TryClaim(ctx context.Context) (func() error, bool, error) {
	tx, err := r.db.Begin(ctx)
	if err != nil {
		return nil, false, fmt.Errorf("begin weekly summary claim: %w", err)
	}
	var acquired bool
	// The transaction only holds the lock while the job works elsewhere, so the
	// pool's limit on idle transactions must not end it.
	if err := tx.QueryRow(ctx, `SELECT pg_try_advisory_xact_lock($1) FROM set_config('idle_in_transaction_session_timeout', '0', true)`, weeklySummaryAdvisoryLockKey).Scan(&acquired); err != nil {
		_ = tx.Rollback(ctx)
		return nil, false, fmt.Errorf("acquire weekly summary claim: %w", err)
	}
	if !acquired {
		_ = tx.Rollback(ctx)
		return func() error { return nil }, false, nil
	}
	return func() error { return tx.Rollback(ctx) }, true, nil
}

// HouseholdsSentSince returns the households whose weekly digest landed in
// an inbox since t.
func (r *weeklySummaryRepoImpl) HouseholdsSentSince(ctx context.Context, t time.Time) (map[uuid.UUID]bool, error) {
	rows, err := r.db.Query(ctx, `SELECT DISTINCT group_id FROM notifications WHERE type = $1 AND created_at >= $2 AND group_id IS NOT NULL`,
		models.NotificationTypeWeeklyDigest, t)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	sent := map[uuid.UUID]bool{}
	for rows.Next() {
		var groupID uuid.UUID
		if err := rows.Scan(&groupID); err != nil {
			return nil, err
		}
		sent[groupID] = true
	}
	return sent, rows.Err()
}

func (r *weeklySummaryRepoImpl) ListWeeklyActivity(ctx context.Context, since time.Time) ([]groupActivity, error) {
	rows, err := r.db.Query(ctx, `
		SELECT events.group_id, household_time_zone(events.group_id), g.name, COUNT(*) as count FROM (
			SELECT l.group_id FROM list_items li JOIN lists l ON l.id = li.list_id WHERE li.created_at >= $1
			UNION ALL
			SELECT group_id FROM expenses WHERE created_at >= $1
			UNION ALL
			SELECT ch.group_id FROM chore_completions cc JOIN chore_assignments ca ON ca.id = cc.assignment_id JOIN chores ch ON ch.id = ca.chore_id WHERE cc.completed_at >= $1
			UNION ALL
			SELECT group_id FROM meal_plans WHERE created_at >= $1
			UNION ALL
			SELECT rcp.group_id FROM recipes rcp WHERE rcp.visibility = $2 AND rcp.created_at >= $1
		) events
		JOIN groups g ON g.id = events.group_id
		GROUP BY events.group_id, g.name
	`, since, models.RecipeVisibilityHousehold)
	if err != nil {
		return nil, fmt.Errorf("query weekly activity: %w", err)
	}
	defer rows.Close()

	var activities []groupActivity
	for rows.Next() {
		var ga groupActivity
		if err := rows.Scan(&ga.GroupID, &ga.TimeZone, &ga.Name, &ga.Count); err != nil {
			return nil, fmt.Errorf("scan activity: %w", err)
		}
		activities = append(activities, ga)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("rows error: %w", err)
	}
	return activities, nil
}

func (r *weeklySummaryRepoImpl) ListGroupMembers(ctx context.Context, groupID uuid.UUID) ([]uuid.UUID, error) {
	rows, err := r.db.Query(ctx, `
		SELECT user_id FROM group_memberships WHERE group_id = $1 AND left_at IS NULL
	`, groupID)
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
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("rows error: %w", err)
	}
	return members, nil
}

func (r *weeklySummaryRepoImpl) GetUserPreference(ctx context.Context, userID, groupID uuid.UUID) (*models.NotificationPreference, error) {
	var p models.NotificationPreference
	err := r.db.QueryRow(ctx, `
		SELECT id, user_id, group_id, chore_due, chore_due_day_of, list_item_added,
			expense_created, meal_plan_changed, weekly_digest, pinwall_reminder, push_enabled, email_enabled, created_at, updated_at
		FROM notification_preferences
		WHERE user_id = $1 AND group_id = $2
	`, userID, groupID).Scan(
		&p.ID, &p.UserID, &p.GroupID, &p.ChoreDue, &p.ChoreDueDayOf, &p.ListItemAdded,
		&p.ExpenseCreated, &p.MealPlanChanged, &p.WeeklyDigest, &p.PinwallReminder, &p.PushEnabled, &p.EmailEnabled,
		&p.CreatedAt, &p.UpdatedAt,
	)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return models.DefaultNotificationPreference(userID, groupID), nil
		}
		return nil, err
	}
	return &p, nil
}

func (r *weeklySummaryRepoImpl) WeekStory(ctx context.Context, groupID uuid.UUID, now time.Time, zone string) (models.WeekStory, error) {
	return repositories.LoadWeekStory(ctx, r.db, groupID, now, zone)
}
