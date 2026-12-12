package handlers

import (
	"context"
	"net/http"
	"sort"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/householdtime"
	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

func createRecurringExpense(t *testing.T, router http.Handler, token string, body map[string]any) models.RecurringExpense {
	t.Helper()
	rec := execRequest(t, router, "POST", "/api/v1/recurring-expenses", body, token)
	requireStatus(t, rec, http.StatusCreated)
	var re models.RecurringExpense
	parseJSONResponse(t, rec, &re)
	return re
}

func getRecurringExpense(t *testing.T, router http.Handler, token string, id uuid.UUID) models.RecurringExpense {
	t.Helper()
	rec := execRequest(t, router, "GET", "/api/v1/recurring-expenses/"+id.String(), nil, token)
	requireStatus(t, rec, http.StatusOK)
	var re models.RecurringExpense
	parseJSONResponse(t, rec, &re)
	return re
}

// expenseDates lists the dates of a household's expenses, oldest first.
func expenseDates(t *testing.T, router http.Handler, token string, groupID uuid.UUID) []string {
	t.Helper()
	rec := execRequest(t, router, "GET", "/api/v1/expenses?group_id="+groupID.String()+"&limit=200", nil, token)
	requireStatus(t, rec, http.StatusOK)
	var expenses []models.Expense
	parseJSONResponse(t, rec, &expenses)
	dates := make([]string, 0, len(expenses))
	for _, e := range expenses {
		dates = append(dates, day(e.Date))
	}
	sort.Strings(dates)
	return dates
}

func day(t time.Time) string { return t.UTC().Format("2006-01-02T15:04Z") }

// yesterdayMorning is MorningHour yesterday in UTC, the test households'
// zone. A period is written on its day's morning (householdtime.MorningOf), so
// a rule due "an hour ago" is not due yet when the suite runs before 09:00;
// one due yesterday morning has reached the household at any hour, and a
// monthly rule's next period is weeks away.
func yesterdayMorning() time.Time {
	now := time.Now().UTC()
	return time.Date(now.Year(), now.Month(), now.Day()-1, householdtime.MorningHour, 0, 0, 0, time.UTC)
}

// A monthly expense set to the 31st falls due on the last day of every
// month and returns to the 31st after a shorter month. Each month is written
// once, dated to its own month, including the months that went by while the
// job did not run, however many runs overlap.
func TestRecurringMonthlyKeepsItsDayAndCatchesUp(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	tok := generateTestToken(h.admin.ID)
	now := time.Now().UTC()
	first := time.Date(now.Year()-1, time.January, 31, 9, 0, 0, 0, time.UTC)
	re := createRecurringExpense(t, router, tok, map[string]any{
		"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 100000, "currency": "USD", "description": "Rent",
		"frequency": "monthly", "next_due": first.Format(time.RFC3339), "is_active": true,
	})

	var wg sync.WaitGroup
	for range 2 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			jobs.NewRecurringExpenseJob(testDB, nil, logger.New("test")).Run()
		}()
	}
	wg.Wait()
	jobs.NewRecurringExpenseJob(testDB, nil, logger.New("test")).Run()

	// Day 0 of the next month is the last day of this one.
	monthEnd := func(i int) time.Time {
		return time.Date(first.Year(), first.Month()+time.Month(i)+1, 0, 9, 0, 0, 0, time.UTC)
	}
	var want []string
	i := 0
	for ; !monthEnd(i).After(now); i++ {
		want = append(want, day(monthEnd(i)))
	}
	assert.Equal(t, want, expenseDates(t, router, tok, h.group.ID), "one rent per month, on the month's last day")
	assert.Equal(t, day(monthEnd(i)), day(getRecurringExpense(t, router, tok, re.ID).NextDue), "next due is the next month's last day")
}

// After a long gap a rule writes its 31 most recent missed periods and skips
// the older ones, so a server that was off for months does not flood the
// household with a daily expense.
func TestRecurringCatchUpIsCapped(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	tok := generateTestToken(h.admin.ID)
	start := yesterdayMorning().AddDate(0, 0, -59)
	re := createRecurringExpense(t, router, tok, map[string]any{
		"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 500, "currency": "USD", "description": "Lunch",
		"frequency": "daily", "next_due": start.Format(time.RFC3339), "is_active": true,
	})

	// Run yesterday afternoon: today's lunch would be due or not depending
	// on the hour the suite runs.
	jobs.NewRecurringExpenseJob(testDB, nil, logger.New("test")).RunAt(yesterdayMorning().Add(6 * time.Hour))

	var want []string
	for d := 29; d <= 59; d++ {
		want = append(want, day(start.AddDate(0, 0, d)))
	}
	assert.Equal(t, want, expenseDates(t, router, tok, h.group.ID), "the 31 most recent of 60 missed days")
	assert.Equal(t, day(start.AddDate(0, 0, 60)), day(getRecurringExpense(t, router, tok, re.ID).NextDue))
}

// A due date moved to a later day of the month moves the day the rule
// keeps to, and the periods after it follow. A due date in the past is
// ignored, as an app editing a stale copy sends one: the rule keeps its day
// and charges nothing again.
func TestRecurringNewDueDateMovesItsDay(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	tok := generateTestToken(h.admin.ID)
	now := time.Now().UTC()
	// A day of the month that is not today's, so moving to today moves it.
	oldDay := now.Day()%28 + 1
	re := createRecurringExpense(t, router, tok, map[string]any{
		"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 3000, "currency": "USD", "description": "Gym",
		"frequency": "monthly", "next_due": time.Date(now.Year()-1, time.January, oldDay, 9, 0, 0, 0, time.UTC).Format(time.RFC3339),
		"is_active": true,
	})
	jobs.NewRecurringExpenseJob(testDB, nil, logger.New("test")).Run()
	written := expenseDates(t, router, tok, h.group.ID)
	due := getRecurringExpense(t, router, tok, re.ID).NextDue
	require.Equal(t, oldDay, due.UTC().Day())

	past := time.Date(now.Year(), now.Month()-2, oldDay%28+1, 9, 0, 0, 0, time.UTC)
	rec := execRequest(t, router, "PATCH", "/api/v1/recurring-expenses/"+re.ID.String(),
		map[string]any{"next_due": past.Format(time.RFC3339)}, tok)
	requireStatus(t, rec, http.StatusOK)
	jobs.NewRecurringExpenseJob(testDB, nil, logger.New("test")).Run()
	assert.Equal(t, written, expenseDates(t, router, tok, h.group.ID), "a past due date charges nothing again")
	assert.Equal(t, day(due), day(getRecurringExpense(t, router, tok, re.ID).NextDue), "a past due date keeps the rule's day")

	moved := time.Now().UTC().Add(2 * time.Second).Truncate(time.Second)
	rec = execRequest(t, router, "PATCH", "/api/v1/recurring-expenses/"+re.ID.String(),
		map[string]any{"next_due": moved.Format(time.RFC3339)}, tok)
	requireStatus(t, rec, http.StatusOK)
	require.Equal(t, day(moved), day(getRecurringExpense(t, router, tok, re.ID).NextDue))
	time.Sleep(time.Until(moved.Add(time.Second)))
	// A period is written on its day's morning in the household's time, so
	// the job looks at the moved day after that morning has come.
	at := time.Now()
	if morning := householdtime.MorningOf(moved); at.Before(morning) {
		at = morning
	}
	jobs.NewRecurringExpenseJob(testDB, nil, logger.New("test")).RunAt(at)

	assert.Equal(t, append(written, day(moved)), expenseDates(t, router, tok, h.group.ID), "the moved period is written once")
	// The month after, on the new day, or on the last day of a shorter month.
	lastDay := time.Date(moved.Year(), moved.Month()+2, 0, 0, 0, 0, 0, time.UTC).Day()
	next := time.Date(moved.Year(), moved.Month()+1, min(moved.Day(), lastDay), moved.Hour(), moved.Minute(), moved.Second(), 0, time.UTC)
	assert.Equal(t, day(next), day(getRecurringExpense(t, router, tok, re.ID).NextDue), "the next period keeps the new day")
}

// firstMonthlyFrom is the first period of a monthly rule kept to day d,
// counting from first, that falls on or after now. A month too short for d
// takes its last day.
func firstMonthlyFrom(first time.Time, d int, now time.Time) time.Time {
	for i := 0; ; i++ {
		lastDay := time.Date(first.Year(), first.Month()+time.Month(i)+1, 0, 0, 0, 0, 0, time.UTC).Day()
		due := time.Date(first.Year(), first.Month()+time.Month(i), min(d, lastDay), first.Hour(), first.Minute(), first.Second(), 0, time.UTC)
		if !due.Before(now) {
			return due
		}
	}
}

// Pausing a rule means charging nothing while it is paused. Resumed after
// three months, it starts at the first period still to come, on its own
// day, and writes nothing for the paused months, also when the app resumes
// it from a copy that still carries the old due date.
func TestRecurringResumeChargesNoPausedPeriod(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	tok := generateTestToken(h.admin.ID)
	now := time.Now().UTC()
	// The last day of the month three months ago.
	first := time.Date(now.Year(), now.Month()-2, 0, 9, 0, 0, 0, time.UTC)
	re := createRecurringExpense(t, router, tok, map[string]any{
		"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 4500, "currency": "USD", "description": "Streaming",
		"frequency": "monthly", "next_due": first.Format(time.RFC3339), "is_active": true,
	})
	rec := execRequest(t, router, "PATCH", "/api/v1/recurring-expenses/"+re.ID.String(), map[string]any{"is_active": false}, tok)
	requireStatus(t, rec, http.StatusOK)
	jobs.NewRecurringExpenseJob(testDB, nil, logger.New("test")).Run()
	require.Empty(t, expenseDates(t, router, tok, h.group.ID), "nothing is charged while paused")

	rec = execRequest(t, router, "PATCH", "/api/v1/recurring-expenses/"+re.ID.String(),
		map[string]any{"is_active": true, "next_due": first.Format(time.RFC3339)}, tok)
	requireStatus(t, rec, http.StatusOK)
	var resumed models.RecurringExpense
	parseJSONResponse(t, rec, &resumed)
	want := firstMonthlyFrom(first, first.Day(), now)
	assert.Equal(t, day(want), day(resumed.NextDue), "resuming starts at the next period")

	jobs.NewRecurringExpenseJob(testDB, nil, logger.New("test")).Run()
	assert.Empty(t, expenseDates(t, router, tok, h.group.ID), "the paused months are not charged")
	assert.Equal(t, day(want), day(getRecurringExpense(t, router, tok, re.ID).NextDue))
}

// A rule the job paused because its payer left, then given a current payer
// and resumed, charges nothing for the paused months either, and its next
// period keeps the 31st past the shorter months in between.
func TestRecurringResumeAfterJobPauseChargesNoPausedPeriod(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	tok := generateTestToken(h.admin.ID)
	now := time.Now().UTC()
	m := now.Month() - 3
	for time.Date(now.Year(), m, 31, 0, 0, 0, 0, time.UTC).Day() != 31 {
		m--
	}
	first := time.Date(now.Year(), m, 31, 9, 0, 0, 0, time.UTC)
	re := createRecurringExpense(t, router, tok, map[string]any{
		"group_id": h.group.ID, "payer_id": h.member.ID, "amount": 2000, "currency": "USD", "description": "Gym",
		"frequency": "monthly", "next_due": first.Format(time.RFC3339), "is_active": true,
	})
	membership, err := newTestGroupRepo().GetMembership(context.Background(), h.group.ID, h.member.ID)
	require.NoError(t, err)
	require.NoError(t, newTestGroupRepo().EndMembership(context.Background(), membership.ID))
	jobs.NewRecurringExpenseJob(testDB, nil, logger.New("test")).Run()
	require.False(t, getRecurringExpense(t, router, tok, re.ID).IsActive, "the job paused the rule")

	rec := execRequest(t, router, "PATCH", "/api/v1/recurring-expenses/"+re.ID.String(),
		map[string]any{"payer_id": h.admin.ID, "is_active": true}, tok)
	requireStatus(t, rec, http.StatusOK)
	jobs.NewRecurringExpenseJob(testDB, nil, logger.New("test")).Run()

	assert.Empty(t, expenseDates(t, router, tok, h.group.ID), "the paused months are not charged")
	assert.Equal(t, day(firstMonthlyFrom(first, 31, now)), day(getRecurringExpense(t, router, tok, re.ID).NextDue),
		"the next period, on the 31st or the last day of a shorter month")
}
