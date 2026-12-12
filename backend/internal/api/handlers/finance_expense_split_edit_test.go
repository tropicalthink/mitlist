package handlers

import (
	"net/http"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// Editing who shares an expense, or how, replaces its splits in one go with
// the rules of creating one, and the balances follow. A split the server
// would refuse on create is refused on edit and changes nothing.
func TestEditingAnExpenseSplitReplacesIt(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	adminTok := generateTestToken(h.admin.ID)

	rec := execRequest(t, router, "POST", "/api/v1/expenses", map[string]any{
		"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 10000, "currency": "USD", "description": "Dinner",
		"category": "dining", "split_user_ids": []uuid.UUID{h.admin.ID, h.member.ID},
	}, adminTok)
	requireStatus(t, rec, http.StatusCreated)
	var exp models.Expense
	parseJSONResponse(t, rec, &exp)
	path := "/api/v1/expenses/" + exp.ID.String()
	require.Equal(t, int64(-5000), financeSummary(t, router, h.group.ID, adminTok)[h.member.ID])

	patch := func(body map[string]any) (int, models.Expense) {
		t.Helper()
		rec := execRequest(t, router, "PATCH", path, body, adminTok)
		var out models.Expense
		if rec.Code == http.StatusOK {
			parseJSONResponse(t, rec, &out)
		}
		return rec.Code, out
	}
	owes := func() int64 {
		t.Helper()
		return financeSummary(t, router, h.group.ID, adminTok)[h.member.ID]
	}

	// By exact amounts: the member now owes 70.00.
	code, out := patch(map[string]any{"split_mode": "amount", "splits": []map[string]any{
		{"user_id": h.admin.ID, "amount": 3000}, {"user_id": h.member.ID, "amount": 7000},
	}})
	require.Equal(t, http.StatusOK, code)
	require.Len(t, out.Splits, 2)
	require.Equal(t, int64(-7000), owes())

	// A new amount and a new split together: the split is worked out on the new amount.
	code, _ = patch(map[string]any{"amount": 9000, "split_mode": "shares", "splits": []map[string]any{
		{"user_id": h.admin.ID, "shares": 1}, {"user_id": h.member.ID, "shares": 2},
	}})
	require.Equal(t, http.StatusOK, code)
	require.Equal(t, int64(-6000), owes())

	// Leaving the member out: they owe nothing for it.
	code, out = patch(map[string]any{"split_mode": "equal", "splits": []map[string]any{{"user_id": h.admin.ID}}})
	require.Equal(t, http.StatusOK, code)
	require.Len(t, out.Splits, 1)
	require.Equal(t, int64(0), owes())

	// Refused like on create, and nothing changes: amounts that miss the
	// total, someone outside the household, no one at all.
	for _, bad := range []map[string]any{
		{"split_mode": "amount", "splits": []map[string]any{{"user_id": h.admin.ID, "amount": 100}, {"user_id": h.member.ID, "amount": 100}}},
		{"split_mode": "equal", "splits": []map[string]any{{"user_id": h.stranger.ID}}},
		{"split_mode": "equal", "splits": []map[string]any{}},
	} {
		code, _ = patch(bad)
		require.Equal(t, http.StatusBadRequest, code, "%v", bad)
		require.Equal(t, int64(0), owes())
	}

	// Without splits in the body an edit keeps them, as before.
	code, out = patch(map[string]any{"description": "Dinner out"})
	require.Equal(t, http.StatusOK, code)
	require.Len(t, out.Splits, 1)
	require.Equal(t, h.admin.ID, out.Splits[0].UserID)
}
