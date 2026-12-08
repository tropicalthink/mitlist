package handlers

import (
	"net/http"
	"sort"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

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
	start := time.Now().UTC().Add(-time.Hour).AddDate(0, 0, -59).Truncate(time.Second)
	re := createRecurringExpense(t, router, tok, map[string]any{
		"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 500, "currency": "USD", "description": "Lunch",
		"frequency": "daily", "next_due": start.Format(time.RFC3339), "is_active": true,
	})

	jobs.NewRecurringExpenseJob(testDB, nil, logger.New("test")).Run()

	var want []string
	for d := 29; d <= 59; d++ {
		want = append(want, day(start.AddDate(0, 0, d)))
	}
	assert.Equal(t, want, expenseDates(t, router, tok, h.group.ID), "the 31 most recent of 60 missed days")
	assert.Equal(t, day(start.AddDate(0, 0, 60)), day(getRecurringExpense(t, router, tok, re.ID).NextDue))
}

// Moving a rule's due date moves the day of the month it keeps to.
func TestRecurringNewDueDateMovesItsDay(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	tok := generateTestToken(h.admin.ID)
	now := time.Now().UTC()
	re := createRecurringExpense(t, router, tok, map[string]any{
		"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 3000, "currency": "USD", "description": "Gym",
		"frequency": "monthly", "next_due": time.Date(now.Year()-1, time.January, 31, 9, 0, 0, 0, time.UTC).Format(time.RFC3339),
		"is_active": true,
	})
	jobs.NewRecurringExpenseJob(testDB, nil, logger.New("test")).Run()
	before := len(expenseDates(t, router, tok, h.group.ID))

	moved := time.Date(now.Year(), now.Month()-2, 15, 9, 0, 0, 0, time.UTC)
	rec := execRequest(t, router, "PATCH", "/api/v1/recurring-expenses/"+re.ID.String(),
		map[string]any{"next_due": moved.Format(time.RFC3339)}, tok)
	requireStatus(t, rec, http.StatusOK)
	jobs.NewRecurringExpenseJob(testDB, nil, logger.New("test")).Run()

	dates := expenseDates(t, router, tok, h.group.ID)
	require.Greater(t, len(dates), before+1, "the moved months are written")
	for i := 0; ; i++ {
		due := time.Date(moved.Year(), moved.Month()+time.Month(i), 15, 9, 0, 0, 0, time.UTC)
		if due.After(now) {
			assert.Equal(t, day(due), day(getRecurringExpense(t, router, tok, re.ID).NextDue), "next due stays on the 15th")
			break
		}
		assert.Contains(t, dates, day(due))
	}
}
