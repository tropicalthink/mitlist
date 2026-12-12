package handlers

import (
	"context"
	"net/http"
	"testing"
	"time"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// Every stored amount and balance is counted in the household currency, so
// changing it never changes what anyone owes: the currency changes freely
// while the household has recorded no money, and is refused once it has.
func TestHouseholdCurrencyChangesOnlyBeforeMoneyIsRecorded(t *testing.T) {
	financeRouter, _ := newFinanceRouter(t)
	groupRouter, _ := newGroupRouter(t)
	currency := func(h financeHousehold, tok string) string {
		rec := execRequest(t, groupRouter, "GET", "/api/v1/groups/"+h.group.ID.String(), nil, tok)
		requireStatus(t, rec, http.StatusOK)
		var g models.Group
		parseJSONResponse(t, rec, &g)
		return g.Currency
	}
	summary := func(h financeHousehold, tok string) string {
		rec := execRequest(t, financeRouter, "GET", "/api/v1/finance/summary?group_id="+h.group.ID.String(), nil, tok)
		requireStatus(t, rec, http.StatusOK)
		return rec.Body.String()
	}

	t.Run("no money recorded yet", func(t *testing.T) {
		h := newFinanceHousehold(t)
		tok := generateTestToken(h.admin.ID)
		rec := execRequest(t, groupRouter, "PATCH", "/api/v1/groups/"+h.group.ID.String(), map[string]any{"currency": "EUR"}, tok)
		requireStatus(t, rec, http.StatusOK)
		assert.Equal(t, "EUR", currency(h, tok))
	})

	records := []struct {
		name   string
		record func(h financeHousehold)
	}{
		{"an expense", func(h financeHousehold) {
			rec := execRequest(t, financeRouter, "POST", "/api/v1/expenses", map[string]any{
				"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 100000, "currency": "USD", "description": "Rent",
				"split_user_ids": []any{h.admin.ID, h.member.ID},
			}, generateTestToken(h.admin.ID))
			requireStatus(t, rec, http.StatusCreated)
		}},
		{"a settlement", func(h financeHousehold) {
			rec := execRequest(t, financeRouter, "POST", "/api/v1/finance/settlements", map[string]any{
				"group_id": h.group.ID, "from_user_id": h.member.ID, "to_user_id": h.admin.ID, "amount": 2500,
			}, generateTestToken(h.member.ID))
			requireStatus(t, rec, http.StatusCreated)
		}},
		{"a recurring expense", func(h financeHousehold) {
			createRecurringExpense(t, financeRouter, generateTestToken(h.admin.ID), map[string]any{
				"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 100000, "currency": "USD", "description": "Rent",
				"frequency": "monthly", "next_due": time.Now().UTC().AddDate(0, 0, 3).Format(time.RFC3339), "is_active": true,
			})
		}},
	}
	for _, c := range records {
		t.Run("after "+c.name, func(t *testing.T) {
			h := newFinanceHousehold(t)
			tok := generateTestToken(h.admin.ID)
			c.record(h)
			before := summary(h, tok)

			rec := execRequest(t, groupRouter, "PATCH", "/api/v1/groups/"+h.group.ID.String(), map[string]any{"currency": "JPY"}, tok)
			assert.Equal(t, http.StatusBadRequest, rec.Code, "changing the currency: %s", rec.Body.String())
			assert.Equal(t, "USD", currency(h, tok))
			assert.Equal(t, before, summary(h, tok), "balances are untouched")

			rec = execRequest(t, groupRouter, "PATCH", "/api/v1/groups/"+h.group.ID.String(),
				map[string]any{"name": "Flat", "currency": "USD"}, tok)
			assert.Equal(t, http.StatusOK, rec.Code, "renaming with the same currency: %s", rec.Body.String())
		})
	}
}

// The recurring job writes at rate 1, so a recurring expense is kept in the
// household currency: one in another currency is refused, and one left from
// before that rule is paused instead of written as if it were the
// household's own money.
func TestRecurringExpenseStaysInHouseholdCurrency(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	tok := generateTestToken(h.admin.ID)
	rule := func(currency string, due time.Time) map[string]any {
		body := map[string]any{
			"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 5000, "description": "Gym",
			"frequency": "monthly", "next_due": due.Format(time.RFC3339), "is_active": true,
		}
		if currency != "" {
			body["currency"] = currency
		}
		return body
	}
	later := time.Now().UTC().AddDate(0, 0, 3)

	rec := execRequest(t, router, "POST", "/api/v1/recurring-expenses", rule("EUR", later), tok)
	assert.Equal(t, http.StatusBadRequest, rec.Code, "a rule in EUR in a USD household: %s", rec.Body.String())

	re := createRecurringExpense(t, router, tok, rule("", later))
	assert.Equal(t, "USD", re.Currency, "a rule without a currency is in the household's")
	rec = execRequest(t, router, "PATCH", "/api/v1/recurring-expenses/"+re.ID.String(), map[string]any{"currency": "EUR"}, tok)
	assert.Equal(t, http.StatusBadRequest, rec.Code, "moving a rule to EUR: %s", rec.Body.String())
	assert.Equal(t, "USD", getRecurringExpense(t, router, tok, re.ID).Currency)

	leftover := createRecurringExpense(t, router, tok, rule("USD", time.Now().UTC().Add(-24*time.Hour)))
	_, err := testDB.Exec(context.Background(), "UPDATE groups SET currency = 'JPY' WHERE id = $1", h.group.ID)
	require.NoError(t, err)
	jobs.NewRecurringExpenseJob(testDB, nil, logger.New("test")).Run()

	assert.Empty(t, expenseDates(t, router, tok, h.group.ID), "nothing is written at rate 1 in the wrong currency")
	assert.False(t, getRecurringExpense(t, router, tok, leftover.ID).IsActive, "the rule is paused for an admin to fix")
}
