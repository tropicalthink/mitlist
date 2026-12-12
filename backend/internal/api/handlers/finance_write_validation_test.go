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
		"frequency": "monthly", "next_due": time.Now().UTC().Add(-24 * time.Hour).Format(time.RFC3339), "is_active": true,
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

// A recurring expense follows the payer rules of a one-off expense: a member
// pays their own, an admin may name another member, and nobody names someone
// outside the household.
func TestRecurringExpensePayerFollowsExpenseRules(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	adminTok, memberTok := generateTestToken(h.admin.ID), generateTestToken(h.member.ID)
	recurring := func(payer uuid.UUID) map[string]any {
		return map[string]any{
			"group_id": h.group.ID, "payer_id": payer, "amount": 5000, "currency": "USD", "description": "Rent",
			"frequency": "monthly", "next_due": time.Now().UTC().Add(time.Hour).Format(time.RFC3339), "is_active": true,
		}
	}

	rec := execRequest(t, router, "POST", "/api/v1/expenses", map[string]any{
		"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 5000, "currency": "USD", "description": "Rent",
		"split_user_ids": []uuid.UUID{h.admin.ID, h.member.ID},
	}, memberTok)
	require.Equal(t, http.StatusBadRequest, rec.Code, "baseline: a member cannot name the admin as payer of a one-off expense")

	rec = execRequest(t, router, "POST", "/api/v1/recurring-expenses", recurring(h.admin.ID), memberTok)
	assert.Equal(t, http.StatusBadRequest, rec.Code, "member names the admin as payer: %s", rec.Body.String())
	rec = execRequest(t, router, "POST", "/api/v1/recurring-expenses", recurring(h.stranger.ID), memberTok)
	assert.Equal(t, http.StatusBadRequest, rec.Code, "member names a stranger as payer: %s", rec.Body.String())
	rec = execRequest(t, router, "POST", "/api/v1/recurring-expenses", recurring(h.stranger.ID), adminTok)
	assert.Equal(t, http.StatusBadRequest, rec.Code, "admin names a stranger as payer: %s", rec.Body.String())

	rec = execRequest(t, router, "POST", "/api/v1/recurring-expenses", recurring(h.member.ID), adminTok)
	requireStatus(t, rec, http.StatusCreated)
	var re models.RecurringExpense
	parseJSONResponse(t, rec, &re)
	rec = execRequest(t, router, "PATCH", "/api/v1/recurring-expenses/"+re.ID.String(),
		map[string]any{"payer_id": h.stranger.ID}, adminTok)
	assert.Equal(t, http.StatusBadRequest, rec.Code, "admin moves the payer to a stranger: %s", rec.Body.String())

	rec = execRequest(t, router, "GET", "/api/v1/recurring-expenses?group_id="+h.group.ID.String(), nil, adminTok)
	requireStatus(t, rec, http.StatusOK)
	var all []models.RecurringExpense
	parseJSONResponse(t, rec, &all)
	members := map[uuid.UUID]bool{h.admin.ID: true, h.member.ID: true, h.other.ID: true}
	for _, r := range all {
		assert.True(t, members[r.PayerID], "recurring expense %s is paid by a non-member", r.ID)
	}
}

// When someone in a recurring expense's split has left the household by the
// time it falls due, the job writes it without them (D-62). When its payer
// has left, it writes no expense and pauses it, so the household sees it
// paused instead of a new debt to someone gone.
func TestRecurringExpenseJobSkipsPartiesWhoLeft(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	adminTok := generateTestToken(h.admin.ID)
	due := time.Now().UTC().Add(-24 * time.Hour).Format(time.RFC3339)
	create := func(description string, payer uuid.UUID, splitMode string, splitUsers ...uuid.UUID) uuid.UUID {
		inputs := make([]map[string]any, 0, len(splitUsers))
		for _, u := range splitUsers {
			inputs = append(inputs, map[string]any{"user_id": u})
		}
		rec := execRequest(t, router, "POST", "/api/v1/recurring-expenses", map[string]any{
			"group_id": h.group.ID, "payer_id": payer, "amount": 6000, "currency": "USD", "description": description,
			"frequency": "monthly", "next_due": due, "is_active": true, "split_mode": splitMode, "split_inputs": inputs,
		}, adminTok)
		requireStatus(t, rec, http.StatusCreated)
		var re models.RecurringExpense
		parseJSONResponse(t, rec, &re)
		return re.ID
	}
	sharedWithLeaver := create("Internet", h.admin.ID, "equal", h.admin.ID, h.member.ID)
	paidByLeaver := create("Gym", h.member.ID, "payer_only")
	untouched := create("Rent", h.admin.ID, "equal", h.admin.ID, h.other.ID)

	m, err := newTestGroupRepo().GetMembership(context.Background(), h.group.ID, h.member.ID)
	require.NoError(t, err)
	require.NoError(t, newTestGroupRepo().EndMembership(context.Background(), m.ID))

	jobs.NewRecurringExpenseJob(testDB, nil, logger.New("test")).Run()

	rec := execRequest(t, router, "GET", "/api/v1/expenses?group_id="+h.group.ID.String(), nil, adminTok)
	requireStatus(t, rec, http.StatusOK)
	var expenses []models.Expense
	parseJSONResponse(t, rec, &expenses)
	written := map[string]bool{}
	for _, e := range expenses {
		written[e.Description] = true
		if e.Description == "Internet" {
			rec := execRequest(t, router, "GET", "/api/v1/expenses/"+e.ID.String()+"/splits", nil, adminTok)
			requireStatus(t, rec, http.StatusOK)
			var splits []models.Split
			parseJSONResponse(t, rec, &splits)
			require.Len(t, splits, 1, "the person who left owes nothing")
			assert.Equal(t, h.admin.ID, splits[0].UserID)
		}
	}
	assert.Equal(t, map[string]bool{"Internet": true, "Rent": true}, written,
		"everything but the one paid by the person who left is written")

	for id, wantActive := range map[uuid.UUID]bool{sharedWithLeaver: true, paidByLeaver: false, untouched: true} {
		rec := execRequest(t, router, "GET", "/api/v1/recurring-expenses/"+id.String(), nil, adminTok)
		requireStatus(t, rec, http.StatusOK)
		var re models.RecurringExpense
		parseJSONResponse(t, rec, &re)
		assert.Equal(t, wantActive, re.IsActive, "%s active", re.Description)
	}
}

// Only current members act on a household's settlements: someone who left
// cannot cancel the settlement they recorded before leaving.
func TestSettlementCancelNeedsCurrentMembership(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	adminTok, memberTok := generateTestToken(h.admin.ID), generateTestToken(h.member.ID)

	rec := execRequest(t, router, "POST", "/api/v1/finance/settlements", map[string]any{
		"group_id": h.group.ID, "from_user_id": h.member.ID, "to_user_id": h.admin.ID, "amount": 2500,
	}, memberTok)
	requireStatus(t, rec, http.StatusCreated)
	var settlement models.Settlement
	parseJSONResponse(t, rec, &settlement)

	m, err := newTestGroupRepo().GetMembership(context.Background(), h.group.ID, h.member.ID)
	require.NoError(t, err)
	require.NoError(t, newTestGroupRepo().EndMembership(context.Background(), m.ID))

	rec = execRequest(t, router, "DELETE", "/api/v1/finance/settlements/"+settlement.ID.String(), nil, memberTok)
	assert.Equal(t, http.StatusForbidden, rec.Code, "a former member cancels a settlement: %s", rec.Body.String())

	rec = execRequest(t, router, "GET", "/api/v1/finance/settlements?group_id="+h.group.ID.String(), nil, adminTok)
	requireStatus(t, rec, http.StatusOK)
	var settlements []models.Settlement
	parseJSONResponse(t, rec, &settlements)
	require.Len(t, settlements, 1, "the settlement is still there for the household")
	assert.Equal(t, models.SettlementStatusPending, settlements[0].Status)
}
