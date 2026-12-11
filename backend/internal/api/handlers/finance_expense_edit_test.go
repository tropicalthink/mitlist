package handlers

import (
	"fmt"
	"net/http"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// Editing an expense's currency or amount re-bases it in the household
// currency under the rules of creating one: a foreign currency needs a rate,
// and the server works out the base amount. The app's edit body, which
// carries the rate and its own base amount, is accepted.
func TestEditingAnExpenseCurrencyRebasesIt(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	adminTok := generateTestToken(h.admin.ID)

	rec := execRequest(t, router, "POST", "/api/v1/expenses", map[string]any{
		"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 10000, "currency": "USD", "description": "Dinner",
		"category": "food", "split_user_ids": []uuid.UUID{h.admin.ID, h.member.ID},
	}, adminTok)
	requireStatus(t, rec, http.StatusCreated)
	var exp models.Expense
	parseJSONResponse(t, rec, &exp)
	path := "/api/v1/expenses/" + exp.ID.String()

	patch := func(body map[string]any) (int, models.Expense) {
		t.Helper()
		rec := execRequest(t, router, "PATCH", path, body, adminTok)
		var out models.Expense
		if rec.Code == http.StatusOK {
			parseJSONResponse(t, rec, &out)
		}
		return rec.Code, out
	}

	// Without a rate, a foreign currency is refused, as it is on create.
	code, _ := patch(map[string]any{"currency": "EUR"})
	require.Equal(t, http.StatusBadRequest, code)

	// The app's edit sheet sends every field, the rate, and the base amount it worked out.
	code, out := patch(map[string]any{
		"payer_id": h.admin.ID, "amount": 10000, "base_amount": 11000, "fx_rate": 1.1,
		"description": "Dinner", "category": "food", "currency": "EUR", "notes": "",
		"date": exp.Date.UTC().Format(time.RFC3339), "expected_updated_at": exp.UpdatedAt.UTC().Format(time.RFC3339Nano),
	})
	require.Equal(t, http.StatusOK, code)
	require.Equal(t, int64(11000), out.BaseAmount)
	require.InDelta(t, 1.1, out.FxRate, 1e-9)
	require.Equal(t, int64(-5500), financeSummary(t, router, h.group.ID, adminTok)[h.member.ID])

	// A new amount alone is converted at the expense's own rate.
	code, out = patch(map[string]any{"amount": 20000})
	require.Equal(t, http.StatusOK, code)
	require.Equal(t, int64(22000), out.BaseAmount)
	require.Equal(t, int64(-11000), financeSummary(t, router, h.group.ID, adminTok)[h.member.ID])

	// Back in the household currency, the rate is 1 again.
	code, out = patch(map[string]any{"currency": "USD"})
	require.Equal(t, http.StatusOK, code)
	require.Equal(t, int64(20000), out.BaseAmount)
	require.InDelta(t, 1.0, out.FxRate, 1e-9)
	require.Equal(t, int64(-10000), financeSummary(t, router, h.group.ID, adminTok)[h.member.ID])
}

// Two members edit the same expense at the same moment (two phones coming
// back online): each edit either lands or is refused with a conflict; neither
// is answered 200 and then silently undone by the other.
func TestConcurrentExpenseEditsNeverLoseOne(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	adminTok := generateTestToken(h.admin.ID)
	memberTok := generateTestToken(h.member.ID)

	rec := execRequest(t, router, "POST", "/api/v1/expenses", map[string]any{
		"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 10000, "currency": "USD", "description": "Dinner",
		"category": "food", "split_user_ids": []uuid.UUID{h.admin.ID, h.member.ID},
	}, adminTok)
	requireStatus(t, rec, http.StatusCreated)
	var exp models.Expense
	parseJSONResponse(t, rec, &exp)
	path := "/api/v1/expenses/" + exp.ID.String()

	for i := 0; i < 30; i++ {
		description := fmt.Sprintf("Dinner %d", i)
		amount := int64(10000 + 100*(i+1))
		var wg sync.WaitGroup
		var descCode, amountCode int
		wg.Add(2)
		go func() {
			defer wg.Done()
			descCode = execRequest(t, router, "PATCH", path, map[string]any{"description": description}, adminTok).Code
		}()
		go func() {
			defer wg.Done()
			amountCode = execRequest(t, router, "PATCH", path, map[string]any{"amount": amount}, memberTok).Code
		}()
		wg.Wait()

		rec := execRequest(t, router, "GET", path, nil, adminTok)
		requireStatus(t, rec, http.StatusOK)
		var now models.Expense
		parseJSONResponse(t, rec, &now)
		if descCode == http.StatusOK {
			require.Equal(t, description, now.Description, "round %d: the description edit was answered 200 and lost", i)
		} else {
			require.Equal(t, http.StatusConflict, descCode, "round %d", i)
		}
		if amountCode == http.StatusOK {
			require.Equal(t, amount, now.Amount, "round %d: the amount edit was answered 200 and lost", i)
		} else {
			require.Equal(t, http.StatusConflict, amountCode, "round %d", i)
		}
	}
}
