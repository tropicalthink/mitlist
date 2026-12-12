package handlers

import (
	"net/http"
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// The job charges a recurring expense once per period and moves next_due on.
// The app sends next_due on every edit, from the copy it opened: an edit made
// from a copy older than the last charge must not set next_due back and
// charge that period again. A next charge moved to a future date does move.
func TestEditingARecurringExpenseFromAStaleCopyDoesNotChargeTwice(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	adminTok := generateTestToken(h.admin.ID)
	rec := execRequest(t, router, "POST", "/api/v1/recurring-expenses", map[string]any{
		"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 6000, "currency": "USD", "description": "Rent",
		"category": "housing", "frequency": "monthly", "next_due": time.Now().UTC().Add(-24 * time.Hour).Format(time.RFC3339),
		"is_active": true, "split_mode": "equal",
		"split_inputs": []map[string]any{{"user_id": h.admin.ID}, {"user_id": h.other.ID}},
	}, adminTok)
	requireStatus(t, rec, http.StatusCreated)
	var stale models.RecurringExpense // the copy the app's edit sheet opened
	parseJSONResponse(t, rec, &stale)
	path := "/api/v1/recurring-expenses/" + stale.ID.String()

	jobs.NewRecurringExpenseJob(testDB, nil, logger.New("test")).Run()
	rec = execRequest(t, router, "GET", path, nil, adminTok)
	requireStatus(t, rec, http.StatusOK)
	var charged models.RecurringExpense
	parseJSONResponse(t, rec, &charged)
	require.True(t, charged.NextDue.After(time.Now()))

	// The app's sheet sends every field, next_due from the stale copy.
	rec = execRequest(t, router, "PATCH", path, map[string]any{
		"payer_id": stale.PayerID, "amount": stale.Amount, "description": "Rent (flat 2)",
		"category": stale.Category, "currency": stale.Currency, "frequency": stale.Frequency,
		"next_due": stale.NextDue.UTC().Format(time.RFC3339Nano), "split_mode": stale.SplitMode,
		"split_inputs": []map[string]any{
			{"user_id": h.admin.ID, "amount": 0, "shares": 0, "percentage": 0},
			{"user_id": h.other.ID, "amount": 0, "shares": 0, "percentage": 0},
		},
	}, adminTok)
	requireStatus(t, rec, http.StatusOK)
	var edited models.RecurringExpense
	parseJSONResponse(t, rec, &edited)
	require.Equal(t, "Rent (flat 2)", edited.Description)
	require.True(t, edited.NextDue.Equal(charged.NextDue), "next_due %s, charged through %s", edited.NextDue, charged.NextDue)

	jobs.NewRecurringExpenseJob(testDB, nil, logger.New("test")).Run()
	rec = execRequest(t, router, "GET", "/api/v1/expenses?group_id="+h.group.ID.String(), nil, adminTok)
	requireStatus(t, rec, http.StatusOK)
	var expenses []models.Expense
	parseJSONResponse(t, rec, &expenses)
	require.Len(t, expenses, 1, "one month of rent was due; editing its name must not charge it again")

	// Moving the next charge to a date still to come is the user's call.
	future := time.Now().UTC().Add(72 * time.Hour).Truncate(time.Second)
	rec = execRequest(t, router, "PATCH", path, map[string]any{"next_due": future.Format(time.RFC3339)}, adminTok)
	requireStatus(t, rec, http.StatusOK)
	rec = execRequest(t, router, "GET", path, nil, adminTok)
	requireStatus(t, rec, http.StatusOK)
	var moved models.RecurringExpense
	parseJSONResponse(t, rec, &moved)
	require.True(t, moved.NextDue.Equal(future), "next_due %s, want %s", moved.NextDue, future)
}
