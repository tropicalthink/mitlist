package jobs

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"maps"
	"slices"
	"time"

	"github.com/google/uuid"

	"github.com/mitlist-app/mitlist/internal/householdtime"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/internal/recurringschedule"
	"github.com/mitlist-app/mitlist/internal/repositories"
	"github.com/mitlist-app/mitlist/internal/services"
	"github.com/mitlist-app/mitlist/internal/sse"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// RecurringExpenseJob processes due recurring expenses by creating expense
// copies with auto-settled payer splits and advancing the next due date.
// Run hourly.
type RecurringExpenseJob struct {
	repo       recurringExpenseRepo
	push       Pusher
	dispatcher NotificationDispatcher // preferred; push used as fallback
	log        *logger.Logger
	// hub tells open apps about the charges written and the rules paused;
	// nil publishes nothing.
	hub *sse.Hub
}

// SetHub gives the job the SSE hub open apps listen on.
func (j *RecurringExpenseJob) SetHub(h *sse.Hub) { j.hub = h }

// NewRecurringExpenseJob creates a new RecurringExpenseJob.
func NewRecurringExpenseJob(db repositories.DBTX, push Pusher, log *logger.Logger) *RecurringExpenseJob {
	return &RecurringExpenseJob{repo: &recurringExpenseRepoImpl{db: db}, push: push, log: log}
}

// NewRecurringExpenseJobWithDispatcher creates a RecurringExpenseJob that persists feed rows via the dispatcher.
func NewRecurringExpenseJobWithDispatcher(db repositories.DBTX, dispatcher NotificationDispatcher, log *logger.Logger) *RecurringExpenseJob {
	return &RecurringExpenseJob{repo: &recurringExpenseRepoImpl{db: db}, dispatcher: dispatcher, log: log}
}

func newRecurringExpenseJob(repo recurringExpenseRepo, push Pusher, log *logger.Logger) *RecurringExpenseJob {
	return &RecurringExpenseJob{repo: repo, push: push, log: log}
}

type recurringPushPayload struct {
	Title string                     `json:"title"`
	Body  string                     `json:"body"`
	Data  models.NotificationPayload `json:"data"`
}

// maxRecurringCatchUp is how many missed periods of one rule a run writes
// after the job has not run for a while: a month of a daily rule, over two
// years of a monthly one. Older missed periods are skipped with a warning
// rather than flooding the household with expenses at once.
const maxRecurringCatchUp = 31

// dueRecurringExpense is a recurring expense with at least one period due.
type dueRecurringExpense struct {
	models.RecurringExpense
	// AnchorDay is the day of the month a monthly, quarterly or yearly rule
	// keeps to, which next_due forgets once a short month clamps it (the 31st
	// becomes the 28th). Zero until the job first records it, from the due
	// date someone set.
	AnchorDay int
	// TimeZone is the household's: a rule's day of the month is a day of the
	// household's calendar.
	TimeZone string
}

// Run executes the recurring expense processing job.
func (j *RecurringExpenseJob) Run() { j.RunAt(time.Now()) }

// RunAt runs the job as if the time were now.
func (j *RecurringExpenseJob) RunAt(now time.Time) {
	ctx, cancel := jobContext()
	defer cancel()
	now = now.UTC()
	j.log.Info().Msg("recurring expense job started")

	expenses, err := j.repo.ListDueRecurringExpenses(ctx, now)
	if err != nil {
		j.log.Error().Err(err).Msg("failed to list due recurring expenses")
		return
	}

	for _, re := range expenses {
		if err := j.processRecurringExpense(ctx, re, now); err != nil {
			j.log.Error().Err(err).Str("expense_id", re.ID.String()).Msg("failed to process recurring expense")
		}
	}
}

// processRecurringExpense writes one expense for every period of re that has
// fallen due by now, oldest first, each dated to its period. Each write
// commits together with moving next_due past its period, so a run that stops
// part way leaves next_due on the first period still unwritten, and an
// overlapping run writes no period twice.
func (j *RecurringExpenseJob) processRecurringExpense(ctx context.Context, re dueRecurringExpense, now time.Time) error {
	// Periods are stepped in the household's calendar, so a rule on the 31st
	// east of UTC (stored as the 30th, 22:00 UTC) stays on the 31st and does
	// not land on the 1st of a short month.
	zone := householdtime.Location(re.TimeZone)
	// A bill dated in the last hour of the evening, or any after the server
	// was down, falls to a run at night: it and its push wait for the end of
	// the household's quiet hours.
	if j.dispatcher != nil && householdtime.Quiet(now.In(zone)) {
		return nil
	}
	firstDue := re.NextDue.In(zone)
	anchorDay := re.AnchorDay
	if anchorDay == 0 {
		anchorDay = firstDue.Day()
	}
	due, next, skipped, err := duePeriods(re.Frequency, firstDue, anchorDay, now)
	if err != nil {
		return err
	}
	if skipped > 0 {
		j.log.Warn().Str("recurring_expense_id", re.ID.String()).Int("skipped", skipped).
			Msgf("recurring expense missed more than %d periods; writing only the most recent", maxRecurringCatchUp)
	}

	// Who lives there decides who a run splits the bill between. Unknown,
	// the rule is written as it stands and the write checks its parties.
	var members []householdMember
	if re.SplitMode != "" && re.SplitMode != "payer_only" && len(re.SplitInputs) > 0 {
		if members, err = j.repo.ListHouseholdMembers(ctx, re.GroupID); err != nil {
			j.log.Warn().Err(err).Str("recurring_expense_id", re.ID.String()).Msg("household members unknown; writing the rule's split as it stands")
			members = nil
		}
	}

	stored := re.NextDue
	written := 0
	// The people in the bills written: the news is theirs.
	people := []uuid.UUID{re.PayerID}
	var shares map[uuid.UUID]map[string]string
	for i, period := range due {
		after := next
		if i+1 < len(due) {
			after = due[i+1]
		}
		expenseID := uuid.New()
		expense := models.Expense{
			ID:          expenseID,
			GroupID:     re.GroupID,
			PayerID:     re.PayerID,
			Amount:      re.Amount,
			BaseAmount:  re.Amount, // recurring expenses are base-currency; fx_rate=1
			FxRate:      1,
			Description: re.Description,
			Category:    re.Category,
			Currency:    re.Currency,
			Date:        billDate(period),
			CreatedAt:   now,
			UpdatedAt:   now,
		}
		rule := re.RecurringExpense
		rule.SplitMode, rule.SplitInputs = splitAt(rule, members, period)
		splits := j.buildSplitsForRecurring(rule, expenseID, now)
		if err := j.repo.ProcessRecurringExpense(ctx, &expense, splits, re.ID, stored, after, anchorDay); err != nil {
			if errors.Is(err, errRecurringAlreadyProcessed) {
				break
			}
			if errors.Is(err, errRecurringPartyLeft) || errors.Is(err, errRecurringForeignCurrency) {
				j.log.Warn().Err(err).Str("recurring_expense_id", re.ID.String()).Msg("recurring expense paused")
				j.notifyPaused(ctx, re.RecurringExpense, err)
				j.publish("recurring_expense:updated", re.GroupID, "recurring_expense_id", re.ID)
				break
			}
			return fmt.Errorf("process recurring expense: %w", err)
		}
		stored = after
		written++
		for _, s := range splits {
			if !slices.Contains(people, s.UserID) {
				people = append(people, s.UserID)
			}
		}
		shares = nil
		if day := now.In(zone); written == 1 && len(due) == 1 && period.In(zone).YearDay() == day.YearDay() {
			shares = billShares(re.RecurringExpense, splits, members)
		}
		j.publish("expense:created", re.GroupID, "expense_id", expense.ID)
		j.log.Info().
			Str("recurring_expense_id", re.ID.String()).
			Str("expense_id", expense.ID.String()).
			Time("due", period).
			Time("next_due", after).
			Msg("recurring expense processed")
	}
	if written > 0 {
		// Its next due date moved on.
		j.publish("recurring_expense:updated", re.GroupID, "recurring_expense_id", re.ID)
		j.notify(ctx, re.RecurringExpense, people, shares)
	}
	return nil
}

// publish tells the household's open apps that the entity id changed, in
// the shape the finance service's events have ({key: id}).
func (j *RecurringExpenseJob) publish(eventType string, groupID uuid.UUID, key string, id uuid.UUID) {
	if j.hub == nil {
		return
	}
	payload, err := json.Marshal(map[string]string{key: id.String()})
	if err != nil {
		return
	}
	j.hub.Publish(groupID.String(), sse.Event{Type: eventType, GroupID: groupID.String(), Payload: payload})
}

// billShares says what a bill due today means to each person in it. Nil when
// who pays it is not known by name.
func billShares(re models.RecurringExpense, splits []models.Split, members []householdMember) map[uuid.UUID]map[string]string {
	i := slices.IndexFunc(members, func(m householdMember) bool { return m.UserID == re.PayerID })
	if i < 0 || members[i].Name == "" {
		return nil
	}
	owes := make(map[uuid.UUID]int64, len(splits))
	for _, s := range splits {
		owes[s.UserID] += s.Amount
	}
	each := map[uuid.UUID]map[string]string{}
	for _, id := range append(slices.Collect(maps.Keys(owes)), re.PayerID) {
		each[id] = models.ShareParams(id, re.PayerID, members[i].Name, re.Amount, owes, re.Currency)
	}
	return each
}

// notify tells the people in a written recurring expense (its payer and
// everyone in its split) that it was written, as a one-off expense does,
// with shares what it means to each of them.
// The email says what the app says for the same template: a charge was
// added, not a new rule.
func (j *RecurringExpenseJob) notify(ctx context.Context, re models.RecurringExpense, people []uuid.UUID, shares map[uuid.UUID]map[string]string) {
	title, body := "Recurring expense added", re.Description+" was added."
	notifPayload := models.NotificationPayload{
		Screen:     models.ScreenRecurringExpenses,
		EntityType: models.EntityTypeRecurringExpense,
		ID:         re.ID.String(),
		GroupID:    re.GroupID.String(),
		Copy: models.NewNotificationCopy(models.NotificationTemplateRecurringExpenseCreated, map[string]string{
			"expense_name": re.Description,
		}),
		Recipients: people,
		Each:       shares,
	}

	if j.dispatcher != nil {
		if err := j.dispatcher.DispatchToGroup(ctx, re.GroupID, uuid.Nil, models.NotificationTypeRecurringExpenseCreated,
			title, body, notifPayload); err != nil {
			j.log.Warn().Err(err).Str("group_id", re.GroupID.String()).Msg("failed to dispatch recurring expense notification")
		}
	} else if j.push != nil {
		recurringPushPayload := recurringPushPayload{
			Title: title,
			Body:  body,
			Data:  notifPayload,
		}
		data, _ := json.Marshal(recurringPushPayload)
		if err := j.push.BroadcastToGroup(re.GroupID, string(data)); err != nil {
			j.log.Warn().Err(err).Str("group_id", re.GroupID.String()).Msg("failed to send recurring expense push")
		}
	}
}

// notifyPaused tells the household the job paused a recurring expense
// instead of writing it, and why, so someone knows to fix and resume it;
// otherwise the bill silently stops.
func (j *RecurringExpenseJob) notifyPaused(ctx context.Context, re models.RecurringExpense, reason error) {
	if j.dispatcher == nil {
		return
	}
	// A rule drops people who leave from its split (splitAt), so only the
	// payer leaving pauses it.
	why := "the person who pays it has left the household. Choose who pays now to resume it."
	reasonKey := "member_left"
	if errors.Is(reason, errRecurringForeignCurrency) {
		why = "it is not in the household's currency. Change it to the household's to resume it."
		reasonKey = "currency"
	}
	payload := models.NotificationPayload{
		Screen:     models.ScreenRecurringExpenses,
		EntityType: models.EntityTypeRecurringExpense,
		ID:         re.ID.String(),
		GroupID:    re.GroupID.String(),
		DedupeKey:  "recurring-paused:" + re.ID.String() + ":" + re.NextDue.UTC().Format(time.RFC3339),
		Copy: models.NewNotificationCopy(models.NotificationTemplateRecurringExpensePaused, map[string]string{
			"expense_name": re.Description,
			"reason":       reasonKey,
		}),
	}
	if err := j.dispatcher.DispatchToGroup(ctx, re.GroupID, uuid.Nil, models.NotificationTypeRecurringExpensePaused,
		"Recurring expense paused", re.Description+" was paused: "+why, payload); err != nil {
		j.log.Warn().Err(err).Str("group_id", re.GroupID.String()).Msg("failed to dispatch recurring expense paused notification")
	}
}

// buildSplitsForRecurring returns splits for a recurring expense materialisation.
// For legacy / payer_only rows it returns a single settled payer split.
// For configured split modes it delegates to BuildExpenseSplits with a fallback on error.
func (j *RecurringExpenseJob) buildSplitsForRecurring(re models.RecurringExpense, expenseID uuid.UUID, now time.Time) []models.Split {
	payerOnlySplit := []models.Split{{
		ID:        uuid.New(),
		ExpenseID: expenseID,
		UserID:    re.PayerID,
		Amount:    re.Amount,
		IsSettled: true,
		CreatedAt: now,
	}}

	if re.SplitMode == "" || re.SplitMode == "payer_only" || len(re.SplitInputs) == 0 {
		return payerOnlySplit
	}

	inputs := make([]services.ExpenseSplitInput, len(re.SplitInputs))
	for i, si := range re.SplitInputs {
		inputs[i] = services.ExpenseSplitInput{
			UserID:     si.UserID,
			Amount:     si.Amount,
			Shares:     si.Shares,
			Percentage: si.Percentage,
		}
	}

	builtSplits, err := services.BuildExpenseSplits(re.Amount, re.PayerID, re.SplitMode, inputs)
	if err != nil {
		j.log.Error().Err(err).
			Str("recurring_expense_id", re.ID.String()).
			Str("split_mode", re.SplitMode).
			Msg("split build failed for recurring expense; falling back to payer-only split")
		return payerOnlySplit
	}

	for i := range builtSplits {
		builtSplits[i].ID = uuid.New()
		builtSplits[i].ExpenseID = expenseID
		builtSplits[i].CreatedAt = now
	}
	return builtSplits
}

// duePeriods lists the due dates of a rule from first up to now, oldest
// first, keeping the maxRecurringCatchUp most recent, and the due date after
// them. A period falls due on the household's morning of its day
// (householdtime.MorningOf; first is in the household's zone), so a bill
// dated midnight is not written and pushed in the night.
func duePeriods(frequency string, first time.Time, anchorDay int, now time.Time) (due []time.Time, next time.Time, skipped int, err error) {
	next = first
	for !householdtime.MorningOf(next).After(now) {
		if len(due) == maxRecurringCatchUp {
			due = due[1:]
			skipped++
		}
		due = append(due, next)
		if next, err = recurringschedule.Next(frequency, next, anchorDay); err != nil {
			return nil, time.Time{}, 0, err
		}
	}
	return due, next, skipped, nil
}

// billDate is the date an expense for the period due at due carries: its
// day's morning for one due before it. A rule's usual midnight is still the
// day before, and on the 1st the month before, for a housemate further west.
func billDate(due time.Time) time.Time {
	if due.Hour() < householdtime.MorningHour {
		return householdtime.MorningOf(due)
	}
	return due
}

// splitAt is who the period of rule due at period is split between (D-62).
// A rule split equally between everyone is split between whoever lives
// there and had moved in by that period's morning, so a newcomer joins
// from their first bill and never pays for one before it. A rule naming
// people keeps to them: someone who moved out is dropped and the rest keep
// their proportions (shares; percentages and exact amounts become shares
// in the same ratio), and nobody else is added. members nil (unknown), or
// nobody named still living there, leaves the rule as it stands, which the
// write then pauses.
func splitAt(rule models.RecurringExpense, members []householdMember, period time.Time) (string, []models.RecurringSplitInput) {
	mode := rule.SplitMode
	if members == nil || mode == "" || mode == "payer_only" || len(rule.SplitInputs) == 0 {
		return mode, rule.SplitInputs
	}
	equal := mode == "equal" || mode == "evenly"
	if rule.SplitEveryone && equal {
		morning := householdtime.MorningOf(period)
		var people []models.RecurringSplitInput
		for _, m := range members {
			if !m.JoinedAt.After(morning) {
				people = append(people, models.RecurringSplitInput{UserID: m.UserID})
			}
		}
		if len(people) == 0 {
			return mode, rule.SplitInputs
		}
		return "equal", people
	}
	living := make(map[uuid.UUID]bool, len(members))
	for _, m := range members {
		living[m.UserID] = true
	}
	var kept []models.RecurringSplitInput
	for _, in := range rule.SplitInputs {
		if living[in.UserID] {
			kept = append(kept, in)
		}
	}
	if len(kept) == len(rule.SplitInputs) || len(kept) == 0 {
		return mode, rule.SplitInputs
	}
	switch mode {
	case "percentage":
		for i := range kept {
			kept[i] = models.RecurringSplitInput{UserID: kept[i].UserID, Shares: kept[i].Percentage}
		}
		return "shares", kept
	case "amount", "exact":
		for i := range kept {
			kept[i] = models.RecurringSplitInput{UserID: kept[i].UserID, Shares: kept[i].Amount}
		}
		return "shares", kept
	}
	return mode, kept
}

// errRecurringPartyLeft reports a due recurring expense whose payer or split
// user is no longer a member of its household. Writing it would leave a debt
// to or from someone gone, so it is paused instead, where the household sees
// it and anyone can name a current member and resume it.
var errRecurringPartyLeft = errors.New("recurring expense names someone who left the household")

// errRecurringForeignCurrency reports a due recurring expense kept in a
// currency other than its household's, left from before such rules were
// refused. Written at rate 1 it would count as the household's own money,
// so it is paused for someone to move to the household currency.
var errRecurringForeignCurrency = errors.New("recurring expense is not in its household's currency")

// errRecurringAlreadyProcessed: another run (the other server) moved the
// rule on or paused it first; nothing is left to do.
var errRecurringAlreadyProcessed = errors.New("recurring expense already processed or inactive")

type recurringExpenseRepoImpl struct {
	db repositories.DBTX
}

func (r *recurringExpenseRepoImpl) ListDueRecurringExpenses(ctx context.Context, now time.Time) ([]dueRecurringExpense, error) {
	query := `
		SELECT id, group_id, payer_id, amount, description, category, currency, frequency, next_due, is_active, created_at,
		       COALESCE(split_mode, 'payer_only'), COALESCE(split_inputs, '[]'::jsonb)::text, COALESCE(anchor_day, 0),
		       household_time_zone(group_id), split_everyone
		FROM recurring_expenses
		WHERE is_active = true AND next_due <= $1
	`
	rows, err := r.db.Query(ctx, query, now)
	if err != nil {
		return nil, fmt.Errorf("query due recurring expenses: %w", err)
	}
	defer rows.Close()

	var expenses []dueRecurringExpense
	for rows.Next() {
		var re dueRecurringExpense
		var splitInputsJSON string
		if err := rows.Scan(
			&re.ID, &re.GroupID, &re.PayerID, &re.Amount,
			&re.Description, &re.Category, &re.Currency,
			&re.Frequency, &re.NextDue, &re.IsActive, &re.CreatedAt,
			&re.SplitMode, &splitInputsJSON, &re.AnchorDay, &re.TimeZone, &re.SplitEveryone,
		); err != nil {
			return nil, fmt.Errorf("scan recurring expense: %w", err)
		}
		if err := json.Unmarshal([]byte(splitInputsJSON), &re.SplitInputs); err != nil {
			re.SplitInputs = []models.RecurringSplitInput{}
		}
		expenses = append(expenses, re)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("rows error: %w", err)
	}
	return expenses, nil
}

func (r *recurringExpenseRepoImpl) ListHouseholdMembers(ctx context.Context, groupID uuid.UUID) ([]householdMember, error) {
	// The same people the write below accepts as parties.
	rows, err := r.db.Query(ctx, `
		SELECT gm.user_id, gm.joined_at, trim(u.first_name || ' ' || u.last_name)
		FROM group_memberships gm JOIN users u ON u.id = gm.user_id
		WHERE gm.group_id = $1 AND gm.left_at IS NULL AND gm.role IN ('admin', 'member')
	`, groupID)
	if err != nil {
		return nil, fmt.Errorf("query household members: %w", err)
	}
	defer rows.Close()
	var members []householdMember
	for rows.Next() {
		var m householdMember
		if err := rows.Scan(&m.UserID, &m.JoinedAt, &m.Name); err != nil {
			return nil, fmt.Errorf("scan household member: %w", err)
		}
		members = append(members, m)
	}
	return members, rows.Err()
}

func (r *recurringExpenseRepoImpl) ProcessRecurringExpense(ctx context.Context, expense *models.Expense, splits []models.Split, reID uuid.UUID, oldNextDue, nextDue time.Time, anchorDay int) error {
	tx, err := r.db.Begin(ctx)
	if err != nil {
		return fmt.Errorf("begin tx: %w", err)
	}
	defer tx.Rollback(ctx)

	parties := []uuid.UUID{expense.PayerID}
	for _, s := range splits {
		parties = append(parties, s.UserID)
	}
	var partyLeft bool
	if err := tx.QueryRow(ctx, `
		SELECT EXISTS (
			SELECT 1 FROM unnest($2::uuid[]) AS p(user_id)
			WHERE NOT EXISTS (
				SELECT 1 FROM group_memberships gm
				WHERE gm.group_id = $1 AND gm.user_id = p.user_id
				  AND gm.left_at IS NULL AND gm.role IN ('admin', 'member')
			)
		)
	`, expense.GroupID, parties).Scan(&partyLeft); err != nil {
		return fmt.Errorf("check members: %w", err)
	}
	var householdCurrency string
	if err := tx.QueryRow(ctx, `SELECT currency FROM groups WHERE id = $1`, expense.GroupID).Scan(&householdCurrency); err != nil {
		return fmt.Errorf("household currency: %w", err)
	}
	if expense.Currency == "" {
		expense.Currency = householdCurrency
	}
	var pauseReason error
	switch {
	case partyLeft:
		pauseReason = errRecurringPartyLeft
	case expense.Currency != householdCurrency:
		pauseReason = errRecurringForeignCurrency
	}
	if pauseReason != nil {
		res, err := tx.Exec(ctx, `
			UPDATE recurring_expenses SET is_active = false
			WHERE id = $1 AND is_active = true AND next_due = $2
		`, reID, oldNextDue)
		if err != nil {
			return fmt.Errorf("pause recurring expense: %w", err)
		}
		if err := tx.Commit(ctx); err != nil {
			return fmt.Errorf("commit tx: %w", err)
		}
		if res.RowsAffected() == 0 {
			// The other server paused it, and told the household.
			return errRecurringAlreadyProcessed
		}
		return pauseReason
	}

	_, err = tx.Exec(ctx, `
		INSERT INTO expenses (id, group_id, payer_id, amount, base_amount, fx_rate, description, category, currency, notes, date, created_at, updated_at)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13)
	`, expense.ID, expense.GroupID, expense.PayerID, expense.Amount, expense.BaseAmount, expense.FxRate, expense.Description, expense.Category, expense.Currency, "", expense.Date, expense.CreatedAt, expense.UpdatedAt)
	if err != nil {
		return fmt.Errorf("create expense: %w", err)
	}

	if err := repositories.InsertSplits(ctx, tx, splits); err != nil {
		return fmt.Errorf("create splits: %w", err)
	}

	res, err := tx.Exec(ctx, `
		UPDATE recurring_expenses
		SET next_due = $1, anchor_day = $4
		WHERE id = $2 AND is_active = true AND next_due = $3
	`, nextDue, reID, oldNextDue, anchorDay)
	if err != nil {
		return fmt.Errorf("update recurring expense: %w", err)
	}
	if res.RowsAffected() == 0 {
		return errRecurringAlreadyProcessed
	}

	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("commit tx: %w", err)
	}
	return nil
}
