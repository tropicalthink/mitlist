package handlers

import (
	"net/http"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// splitMathCreate creates an expense the admin paid in USD, with the given
// amount and split fields.
func splitMathCreate(t *testing.T, router http.Handler, tok string, h financeHousehold, fields map[string]any) models.Expense {
	t.Helper()
	body := map[string]any{"group_id": h.group.ID, "payer_id": h.admin.ID, "currency": "USD", "description": "Split math"}
	for k, v := range fields {
		body[k] = v
	}
	rec := execRequest(t, router, "POST", "/api/v1/expenses", body, tok)
	requireStatus(t, rec, http.StatusCreated)
	var exp models.Expense
	parseJSONResponse(t, rec, &exp)
	return exp
}

func splitMathSplits(t *testing.T, router http.Handler, tok string, expenseID uuid.UUID) []models.Split {
	t.Helper()
	rec := execRequest(t, router, "GET", "/api/v1/expenses/"+expenseID.String()+"/splits", nil, tok)
	requireStatus(t, rec, http.StatusOK)
	var splits []models.Split
	parseJSONResponse(t, rec, &splits)
	return splits
}

func splitMathAmounts(t *testing.T, router http.Handler, tok string, expenseID uuid.UUID) map[uuid.UUID]int64 {
	t.Helper()
	out := map[uuid.UUID]int64{}
	for _, s := range splitMathSplits(t, router, tok, expenseID) {
		out[s.UserID] = s.Amount
	}
	return out
}

// A split by shares gives each person their exact share rounded to the cent
// the way an equal split does: nobody pays more than a cent over their share
// so that someone else pays less.
func TestSharesSplitRoundsLikeAnEqualSplit(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	tok := generateTestToken(h.admin.ID)
	people := []uuid.UUID{h.admin.ID, h.member.ID, h.other.ID}

	equal := splitMathCreate(t, router, tok, h, map[string]any{"amount": 101, "split_user_ids": people})
	var ones []map[string]any
	for _, p := range people {
		ones = append(ones, map[string]any{"user_id": p, "shares": 1})
	}
	shares := splitMathCreate(t, router, tok, h, map[string]any{"amount": 101, "split_mode": "shares", "splits": ones})
	require.Equal(t, splitMathAmounts(t, router, tok, equal.ID), splitMathAmounts(t, router, tok, shares.ID),
		"1.01 in equal shares splits like an equal split")

	twoToOne := splitMathCreate(t, router, tok, h, map[string]any{"amount": 100, "split_mode": "shares", "splits": []map[string]any{
		{"user_id": h.admin.ID, "shares": 2}, {"user_id": h.member.ID, "shares": 1},
	}})
	assert.Equal(t, map[uuid.UUID]int64{h.admin.ID: 67, h.member.ID: 33}, splitMathAmounts(t, router, tok, twoToOne.ID),
		"2:1 of 1.00 is 0.6667/0.3333, so 0.67/0.33")
}
