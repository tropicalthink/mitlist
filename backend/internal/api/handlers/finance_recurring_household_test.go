package handlers

import (
	"context"
	"net/http"
	"os"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/internal/models"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// D-62, against the database: a repeating expense split between everyone
// follows who lives there; one split between chosen people keeps to them;
// someone moving out pauses neither.
func TestRepeatingExpenseFollowsWhoLivesThere(t *testing.T) {
	router, _ := newFinanceRouter(t)
	h := newFinanceHousehold(t)
	ctx := context.Background()
	adminTok := generateTestToken(h.admin.ID)
	_, err := testDB.Exec(ctx, `UPDATE group_memberships SET joined_at = now() - interval '30 days' WHERE group_id = $1`, h.group.ID)
	require.NoError(t, err)

	yesterday := time.Now().UTC().Add(-24 * time.Hour).Format(time.RFC3339)
	create := func(description string, people ...uuid.UUID) models.RecurringExpense {
		inputs := []map[string]any{}
		for _, id := range people {
			inputs = append(inputs, map[string]any{"user_id": id})
		}
		rec := execRequest(t, router, "POST", "/api/v1/recurring-expenses", map[string]any{
			"group_id": h.group.ID, "payer_id": h.admin.ID, "amount": 9000, "currency": "USD", "description": description,
			"category": "housing", "frequency": "monthly", "next_due": yesterday, "is_active": true,
			"split_mode": "equal", "split_inputs": inputs,
		}, adminTok)
		requireStatus(t, rec, http.StatusCreated)
		var re models.RecurringExpense
		parseJSONResponse(t, rec, &re)
		return re
	}
	rent := create("Rent", h.admin.ID, h.member.ID, h.other.ID)
	wine := create("Wine club", h.admin.ID, h.member.ID) // other left out on purpose
	assert.True(t, rent.SplitEveryone, "an equal split naming everyone living there")
	assert.False(t, wine.SplitEveryone)

	// member moves out; one person moved in before the bill's day, one today.
	_, err = testDB.Exec(ctx, `UPDATE group_memberships SET left_at = now() WHERE group_id = $1 AND user_id = $2`, h.group.ID, h.member.ID)
	require.NoError(t, err)
	early := createTestUser(t, "early@example.com", "Password123!")
	late := createTestUser(t, "late@example.com", "Password123!")
	addTestMembership(t, h.group.ID, early.ID, "member")
	addTestMembership(t, h.group.ID, late.ID, "member")
	_, err = testDB.Exec(ctx, `UPDATE group_memberships SET joined_at = now() - interval '3 days' WHERE group_id = $1 AND user_id = $2`, h.group.ID, early.ID)
	require.NoError(t, err)

	jobs.NewRecurringExpenseJob(testDB, nil, logger.New("test")).Run()

	owed := func(description string) map[uuid.UUID]int64 {
		rows, err := testDB.Query(ctx, `
			SELECT s.user_id, s.amount FROM splits s JOIN expenses e ON e.id = s.expense_id
			WHERE e.group_id = $1 AND e.description = $2`, h.group.ID, description)
		require.NoError(t, err)
		defer rows.Close()
		out := map[uuid.UUID]int64{}
		for rows.Next() {
			var id uuid.UUID
			var amount int64
			require.NoError(t, rows.Scan(&id, &amount))
			out[id] = amount
		}
		return out
	}
	assert.Equal(t, map[uuid.UUID]int64{h.admin.ID: 3000, h.other.ID: 3000, early.ID: 3000}, owed("Rent"),
		"whoever lives there, moved in by the bill's day")
	assert.Equal(t, map[uuid.UUID]int64{h.admin.ID: 9000}, owed("Wine club"),
		"the chosen people still living there; nobody added")
	for _, re := range []models.RecurringExpense{rent, wine} {
		var active bool
		require.NoError(t, testDB.QueryRow(ctx, `SELECT is_active FROM recurring_expenses WHERE id = $1`, re.ID).Scan(&active))
		assert.True(t, active, "%s: someone moving out does not pause it", re.Description)
	}

	// An older app edits the rent rule as it was saved, naming the person
	// who moved out: allowed, and it still splits between everyone.
	rec := execRequest(t, router, "PATCH", "/api/v1/recurring-expenses/"+rent.ID.String(), map[string]any{
		"payer_id": h.admin.ID, "amount": 9900, "description": "Rent", "category": "housing", "currency": "USD",
		"frequency": "monthly", "split_mode": "equal",
		"split_inputs": []map[string]any{{"user_id": h.admin.ID}, {"user_id": h.member.ID}, {"user_id": h.other.ID}},
	}, adminTok)
	requireStatus(t, rec, http.StatusOK)
	var edited models.RecurringExpense
	parseJSONResponse(t, rec, &edited)
	assert.True(t, edited.SplitEveryone)
}

// Migration 000114 reads existing rules: an equal split naming everyone who
// lived there when the rule was made splits between everyone; one leaving
// someone out does not. Someone who moved in later does not count against it.
func TestMigrationReadsExistingRulesAsEveryone(t *testing.T) {
	h := newFinanceHousehold(t)
	ctx := context.Background()
	_, err := testDB.Exec(ctx, `UPDATE group_memberships SET joined_at = now() - interval '30 days' WHERE group_id = $1`, h.group.ID)
	require.NoError(t, err)
	later := createTestUser(t, "later@example.com", "Password123!")
	addTestMembership(t, h.group.ID, later.ID, "member")

	insert := func(people ...uuid.UUID) uuid.UUID {
		inputs := "["
		for i, id := range people {
			if i > 0 {
				inputs += ","
			}
			inputs += `{"user_id":"` + id.String() + `","amount":0,"shares":0,"percentage":0}`
		}
		id := uuid.New()
		_, err := testDB.Exec(ctx, `
			INSERT INTO recurring_expenses (id, group_id, payer_id, amount, description, category, currency, frequency, next_due, created_at, split_mode, split_inputs)
			VALUES ($1, $2, $3, 9000, 'Rent', 'housing', 'USD', 'monthly', now() + interval '1 day', now() - interval '10 days', 'equal', $4::jsonb)`,
			id, h.group.ID, h.admin.ID, inputs+"]")
		require.NoError(t, err)
		return id
	}
	everyone := insert(h.admin.ID, h.member.ID, h.other.ID)
	chosen := insert(h.admin.ID, h.member.ID)

	up, err := os.ReadFile("../../../migrations/000114_recurring_split_everyone.up.sql")
	require.NoError(t, err)
	_, err = testDB.Exec(ctx, string(up))
	require.NoError(t, err)

	for id, want := range map[uuid.UUID]bool{everyone: true, chosen: false} {
		var got bool
		require.NoError(t, testDB.QueryRow(ctx, `SELECT split_everyone FROM recurring_expenses WHERE id = $1`, id).Scan(&got))
		assert.Equal(t, want, got)
	}
}
