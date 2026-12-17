package handlers

import (
	"context"
	"net/http"
	"testing"

	"github.com/stretchr/testify/require"
)

// "Make it repeat" on a bill paid on the 31st makes a rule whose first
// charge is the 30th (the next month is short). The job took the 30th as the
// rule's day of the month for good. The app now says which day the rule
// keeps to (anchor_day), and the server stores it.
func TestRecurringExpense_CreateKeepsTheDayOfTheMonth(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	tok := generateTestToken(h.admin.ID)
	create := func(anchor any) int {
		body := map[string]any{
			"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 90000, "currency": "USD",
			"description": "Rent", "category": "rent", "frequency": "monthly",
			"next_due": "2027-09-30T00:00:00Z", "is_active": true,
			"split_mode": "payer_only", "split_inputs": []any{},
		}
		if anchor != nil {
			body["anchor_day"] = anchor
		}
		rec := execRequest(t, router, "POST", "/api/v1/recurring-expenses", body, tok)
		return rec.Code
	}

	require.Equal(t, http.StatusCreated, create(31))
	var anchor *int
	require.NoError(t, testDB.QueryRow(context.Background(),
		`SELECT anchor_day FROM recurring_expenses WHERE group_id = $1`, h.group.ID).Scan(&anchor))
	require.NotNil(t, anchor)
	require.Equal(t, 31, *anchor)

	require.Equal(t, http.StatusBadRequest, create(32))
	// A day before the first charge's own is not a day of the month it keeps to.
	require.Equal(t, http.StatusBadRequest, create(12))
}
