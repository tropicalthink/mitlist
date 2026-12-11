package handlers

import (
	"net/http"
	"testing"
	"time"
)

// A recurring expense repeats at most once a day. A cron rule that fires
// every minute or hour had the hourly job write 31 copies of the bill each
// run, and an edit could set a frequency nothing can read, after which the
// job failed on that rule every hour and the bill silently stopped.
func TestRecurringExpenseFrequencyIsOneTheJobCanUse(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	tok := generateTestToken(h.admin.ID)
	create := func(freq string) int {
		rec := execRequest(t, router, "POST", "/api/v1/recurring-expenses", map[string]any{
			"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 6000, "currency": "USD", "description": "Rent",
			"category": "housing", "frequency": freq, "next_due": time.Now().UTC().Add(time.Hour).Format(time.RFC3339),
			"is_active": true,
		}, tok)
		return rec.Code
	}
	for _, freq := range []string{"* * * * *", "0 * * * *", "0 9,21 * * *", "*/30 9 * * *"} {
		if code := create(freq); code != http.StatusBadRequest {
			t.Errorf("create with %q: status %d, want 400", freq, code)
		}
	}
	for _, freq := range []string{"monthly", "0 9 1 * *", "0 9 * * 1", "0 9 * * *"} {
		if code := create(freq); code != http.StatusCreated {
			t.Errorf("create with %q: status %d, want 201", freq, code)
		}
	}

	rec := execRequest(t, router, "POST", "/api/v1/recurring-expenses", map[string]any{
		"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 6000, "currency": "USD", "description": "Rent",
		"category": "housing", "frequency": "monthly", "next_due": time.Now().UTC().Add(time.Hour).Format(time.RFC3339),
		"is_active": true,
	}, tok)
	requireStatus(t, rec, http.StatusCreated)
	var created struct {
		ID string `json:"id"`
	}
	parseJSONResponse(t, rec, &created)
	path := "/api/v1/recurring-expenses/" + created.ID
	for _, freq := range []string{"fortnightly", "", "* * * * *"} {
		rec = execRequest(t, router, "PATCH", path, map[string]any{"frequency": freq}, tok)
		if rec.Code != http.StatusBadRequest {
			t.Errorf("edit to %q: status %d, want 400", freq, rec.Code)
		}
	}
	rec = execRequest(t, router, "PATCH", path, map[string]any{"frequency": "quarterly"}, tok)
	requireStatus(t, rec, http.StatusOK)
}
