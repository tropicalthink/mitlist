package handlers

import (
	"context"
	"net/http"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// financeHousehold is a household with an admin and two plain members, plus a
// stranger who belongs to no household.
type financeHousehold struct {
	group                          *models.Group
	admin, member, other, stranger *models.User
}

func newFinanceHousehold(t *testing.T) financeHousehold {
	t.Helper()
	clearTables(t)
	h := financeHousehold{
		admin:    createTestUser(t, "admin@example.com", "Password123!"),
		member:   createTestUser(t, "member@example.com", "Password123!"),
		other:    createTestUser(t, "other@example.com", "Password123!"),
		stranger: createTestUser(t, "stranger@example.com", "Password123!"),
	}
	now := time.Now().UTC()
	h.group = &models.Group{ID: uuid.New(), Name: "Home", CreatedBy: h.admin.ID, Currency: "USD", CreatedAt: now, UpdatedAt: now}
	require.NoError(t, newTestGroupRepo().CreateGroup(context.Background(), h.group))
	addTestMembership(t, h.group.ID, h.admin.ID, "admin")
	addTestMembership(t, h.group.ID, h.member.ID, "member")
	addTestMembership(t, h.group.ID, h.other.ID, "member")
	return h
}

// A split is a share of an expense owed by a household member. Whoever
// writes splits through the per-split endpoints, the splits of an expense
// keep adding up to its amount, only members owe a share, and only the payer
// or an admin changes them.
func TestSplitWritesKeepTheExpenseWhole(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	adminTok, otherTok := generateTestToken(h.admin.ID), generateTestToken(h.other.ID)

	rec := execRequest(t, router, "POST", "/api/v1/expenses", map[string]any{
		"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 10000, "currency": "USD", "description": "Dinner",
		"split_user_ids": []uuid.UUID{h.admin.ID, h.member.ID},
	}, adminTok)
	requireStatus(t, rec, http.StatusCreated)
	var exp models.Expense
	parseJSONResponse(t, rec, &exp)
	splitsPath := "/api/v1/expenses/" + exp.ID.String() + "/splits"

	rec = execRequest(t, router, "GET", splitsPath, nil, adminTok)
	requireStatus(t, rec, http.StatusOK)
	var before []models.Split
	parseJSONResponse(t, rec, &before)
	var memberSplit models.Split
	for _, s := range before {
		if s.UserID == h.member.ID {
			memberSplit = s
		}
	}
	require.NotEqual(t, uuid.Nil, memberSplit.ID)
	memberSplitPath := splitsPath + "/" + memberSplit.ID.String()

	steps := []struct {
		name   string
		method string
		path   string
		body   map[string]any
		token  string
		want   int
	}{
		{"a member who neither paid nor administers adds a split", "POST", splitsPath,
			map[string]any{"user_id": h.other.ID, "amount": 1000}, otherTok, http.StatusForbidden},
		{"payer adds a split for someone outside the household", "POST", splitsPath,
			map[string]any{"user_id": h.stranger.ID, "amount": 3000}, adminTok, http.StatusBadRequest},
		{"payer adds a negative split", "POST", splitsPath,
			map[string]any{"user_id": h.other.ID, "amount": -90000}, adminTok, http.StatusBadRequest},
		{"payer adds a split beyond the expense amount", "POST", splitsPath,
			map[string]any{"user_id": h.other.ID, "amount": 1000}, adminTok, http.StatusBadRequest},
		{"admin moves a split to someone outside the household", "PATCH", memberSplitPath,
			map[string]any{"user_id": h.stranger.ID}, adminTok, http.StatusBadRequest},
		{"a member who neither paid nor administers moves a split", "PATCH", memberSplitPath,
			map[string]any{"user_id": h.other.ID}, otherTok, http.StatusForbidden},
		{"admin moves a split to someone who already owes a share", "PATCH", memberSplitPath,
			map[string]any{"user_id": h.admin.ID}, adminTok, http.StatusBadRequest},
		{"admin changes one split's amount alone", "PATCH", memberSplitPath,
			map[string]any{"amount": 7000}, adminTok, http.StatusBadRequest},
		{"admin deletes a split", "DELETE", memberSplitPath, nil, adminTok, http.StatusBadRequest},
		{"admin moves a split to another member", "PATCH", memberSplitPath,
			map[string]any{"user_id": h.other.ID}, adminTok, http.StatusOK},
	}
	for _, step := range steps {
		rec := execRequest(t, router, step.method, step.path, step.body, step.token)
		assert.Equal(t, step.want, rec.Code, "%s: %s", step.name, rec.Body.String())
	}

	rec = execRequest(t, router, "GET", splitsPath, nil, adminTok)
	requireStatus(t, rec, http.StatusOK)
	var after []models.Split
	parseJSONResponse(t, rec, &after)
	var sum int64
	owers := map[uuid.UUID]bool{}
	for _, s := range after {
		sum += s.Amount
		owers[s.UserID] = true
	}
	assert.Equal(t, int64(10000), sum, "splits must add up to the expense")
	assert.Equal(t, map[uuid.UUID]bool{h.admin.ID: true, h.other.ID: true}, owers)

	rec = execRequest(t, router, "GET", "/api/v1/finance/summary?group_id="+h.group.ID.String(), nil, adminTok)
	requireStatus(t, rec, http.StatusOK)
	var summary models.FinanceSummary
	parseJSONResponse(t, rec, &summary)
	members := map[uuid.UUID]bool{h.admin.ID: true, h.member.ID: true, h.other.ID: true}
	var net int64
	for _, b := range summary.Balances {
		assert.True(t, members[b.UserID], "balance for a non-member %s", b.UserID)
		net += b.Total
	}
	assert.Equal(t, int64(0), net, "balances must net to zero")
}

// A recurring expense that has fallen due becomes a real expense, shared as
// configured, and its next due date moves into the future.
func TestRecurringExpenseJobWritesDueExpense(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	adminTok := generateTestToken(h.admin.ID)
	rec := execRequest(t, router, "POST", "/api/v1/recurring-expenses", map[string]any{
		"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 6000, "currency": "USD", "description": "Rent",
		"frequency": "monthly", "next_due": time.Now().UTC().Add(-time.Hour).Format(time.RFC3339), "is_active": true,
		"split_mode": "equal", "split_inputs": []map[string]any{{"user_id": h.admin.ID}, {"user_id": h.other.ID}},
	}, adminTok)
	requireStatus(t, rec, http.StatusCreated)
	var re models.RecurringExpense
	parseJSONResponse(t, rec, &re)

	jobs.NewRecurringExpenseJob(testDB, nil, logger.New("test")).Run()

	rec = execRequest(t, router, "GET", "/api/v1/expenses?group_id="+h.group.ID.String(), nil, adminTok)
	requireStatus(t, rec, http.StatusOK)
	var expenses []models.Expense
	parseJSONResponse(t, rec, &expenses)
	require.Len(t, expenses, 1, "the due recurring expense is written once")
	assert.Equal(t, "Rent", expenses[0].Description)
	assert.Equal(t, int64(6000), expenses[0].Amount)

	rec = execRequest(t, router, "GET", "/api/v1/expenses/"+expenses[0].ID.String()+"/splits", nil, adminTok)
	requireStatus(t, rec, http.StatusOK)
	var splits []models.Split
	parseJSONResponse(t, rec, &splits)
	owed := map[uuid.UUID]int64{}
	for _, s := range splits {
		owed[s.UserID] = s.Amount
	}
	assert.Equal(t, map[uuid.UUID]int64{h.admin.ID: 3000, h.other.ID: 3000}, owed)

	rec = execRequest(t, router, "GET", "/api/v1/recurring-expenses/"+re.ID.String(), nil, adminTok)
	requireStatus(t, rec, http.StatusOK)
	parseJSONResponse(t, rec, &re)
	assert.True(t, re.NextDue.After(time.Now()), "next due moves into the future, got %s", re.NextDue)
}
