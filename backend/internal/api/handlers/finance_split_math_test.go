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

// Changing an expense's amount keeps everyone's share of it: an equal split
// stays equal, an amount too small to give everyone a cent is refused, and
// going back to the old amount gives back the old splits.
func TestChangingAnExpenseAmountKeepsEachShare(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	tok := generateTestToken(h.admin.ID)
	people := []uuid.UUID{h.admin.ID, h.member.ID, h.other.ID}
	exp := splitMathCreate(t, router, tok, h, map[string]any{"amount": 10000, "split_user_ids": people})
	original := splitMathAmounts(t, router, tok, exp.ID)
	path := "/api/v1/expenses/" + exp.ID.String()

	rec := execRequest(t, router, "PATCH", path, map[string]any{"amount": 20000}, tok)
	requireStatus(t, rec, http.StatusOK)
	doubled := splitMathAmounts(t, router, tok, exp.ID)
	var sum int64
	for _, p := range people {
		assert.Contains(t, []int64{6666, 6667}, doubled[p], "200.00 three ways is 66.67/66.67/66.66, got %v", doubled)
		sum += doubled[p]
	}
	assert.Equal(t, int64(20000), sum)

	rec = execRequest(t, router, "PATCH", path, map[string]any{"amount": 1}, tok)
	requireStatus(t, rec, http.StatusBadRequest)
	assert.Equal(t, doubled, splitMathAmounts(t, router, tok, exp.ID), "a refused change leaves the splits alone")

	rec = execRequest(t, router, "PATCH", path, map[string]any{"amount": 10000}, tok)
	requireStatus(t, rec, http.StatusOK)
	assert.Equal(t, original, splitMathAmounts(t, router, tok, exp.ID), "back to 100.00 gives back the original splits")
}

// However large the weights or amounts, nobody's split goes negative and the
// splits keep adding up to the expense.
func TestLargeWeightsAndAmountsStillSplitExactly(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	tok := generateTestToken(h.admin.ID)
	people := []uuid.UUID{h.admin.ID, h.member.ID, h.other.ID}

	var huge []map[string]any
	for _, p := range people {
		huge = append(huge, map[string]any{"user_id": p, "shares": int64(1_000_000_000_000_000)})
	}
	shares := splitMathCreate(t, router, tok, h, map[string]any{"amount": 10000, "split_mode": "shares", "splits": huge})
	got := splitMathAmounts(t, router, tok, shares.ID)
	var sum int64
	for _, p := range people {
		assert.Contains(t, []int64{3333, 3334}, got[p], "equal huge shares of 100.00, got %v", got)
		sum += got[p]
	}
	assert.Equal(t, int64(10000), sum)

	exact := splitMathCreate(t, router, tok, h, map[string]any{"amount": int64(20_000_000_000), "split_mode": "amount", "splits": []map[string]any{
		{"user_id": h.admin.ID, "amount": int64(15_000_000_000)}, {"user_id": h.member.ID, "amount": int64(5_000_000_000)},
	}})
	rec := execRequest(t, router, "PATCH", "/api/v1/expenses/"+exact.ID.String(), map[string]any{"amount": int64(40_000_000_000)}, tok)
	requireStatus(t, rec, http.StatusOK)
	assert.Equal(t, map[uuid.UUID]int64{h.admin.ID: 30_000_000_000, h.member.ID: 10_000_000_000}, splitMathAmounts(t, router, tok, exact.ID),
		"3:1 of 400,000,000.00 after doubling 200,000,000.00")
}

// The payer's own split is the settled one. Handing the expense to another
// payer, with or without a new amount, moves that mark to the new payer.
func TestChangingThePayerMovesTheSettledSplit(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	tok := generateTestToken(h.admin.ID)
	exp := splitMathCreate(t, router, tok, h, map[string]any{"amount": 10000, "split_user_ids": []uuid.UUID{h.admin.ID, h.member.ID}})
	path := "/api/v1/expenses/" + exp.ID.String()
	settled := func() map[uuid.UUID]bool {
		out := map[uuid.UUID]bool{}
		for _, s := range splitMathSplits(t, router, tok, exp.ID) {
			out[s.UserID] = s.IsSettled
		}
		return out
	}

	rec := execRequest(t, router, "PATCH", path, map[string]any{"payer_id": h.member.ID}, tok)
	requireStatus(t, rec, http.StatusOK)
	assert.Equal(t, map[uuid.UUID]bool{h.admin.ID: false, h.member.ID: true}, settled(), "the member paid: their split is settled, the admin's is not")

	rec = execRequest(t, router, "PATCH", path, map[string]any{"payer_id": h.admin.ID, "amount": 20000}, tok)
	requireStatus(t, rec, http.StatusOK)
	assert.Equal(t, map[uuid.UUID]bool{h.admin.ID: true, h.member.ID: false}, settled(), "the admin paid again, for a new amount")
}
