package handlers

import (
	"context"
	"fmt"
	"net/http"
	"testing"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/models"
)

// Paging through rows that share their sort keys (written in one
// transaction, so with one created_at) returns each row exactly once: the
// order ends on the id, so OFFSET pages agree on where ties fall. The rows
// take three interleaved key values, so the sort really reorders them (rows
// that already arrive in order are returned as they came).
func TestOffsetPages_TiesComeOnce(t *testing.T) {
	if testDB == nil {
		t.Skip("test database not connected")
	}
	clearTables(t)
	ctx := context.Background()
	payer := createTestUser(t, "ties-payer@example.com", "Password123!")
	other := createTestUser(t, "ties-other@example.com", "Password123!")
	now := time.Now().UTC()
	group := &models.Group{ID: uuid.New(), Name: "Ties", CreatedBy: payer.ID, CreatedAt: now, UpdatedAt: now}
	require.NoError(t, newTestGroupRepo().CreateGroup(ctx, group))
	addTestMembership(t, group.ID, payer.ID, "admin")
	addTestMembership(t, group.ID, other.ID, "member")
	at := now.Add(-time.Hour).Truncate(time.Second)
	choreID := uuid.New()

	const rows = 120
	seed := []struct {
		sql  string
		args []any
	}{
		{"INSERT INTO expenses (group_id, payer_id, amount, base_amount, description, category, currency, date, created_at, updated_at) SELECT $1, $2, 100, 100, 'tie ' || i, 'other', 'EUR', $3::timestamptz - make_interval(days => i % 3), $3, $3 FROM generate_series(1, 120) i", []any{group.ID, payer.ID, at}},
		{"INSERT INTO settlements (group_id, from_user_id, to_user_id, amount, created_at, status, created_by) SELECT $1, $2, $3, 100, $4::timestamptz - make_interval(secs => i % 3), 'confirmed', $2 FROM generate_series(1, 120) i", []any{group.ID, payer.ID, other.ID, at}},
		{"INSERT INTO recurring_expenses (group_id, payer_id, amount, description, category, frequency, next_due, currency, created_at) SELECT $1, $2, 100, 'rule ' || i, 'other', 'monthly', $3::timestamptz + make_interval(days => i % 3), 'EUR', $3 FROM generate_series(1, 120) i", []any{group.ID, payer.ID, at.Add(48 * time.Hour)}},
		{"INSERT INTO chores (id, group_id, name, rotation_type, frequency) VALUES ($1, $2, 'Bins', 'schedule', 'weekly')", []any{choreID, group.ID}},
		{"INSERT INTO recipes (user_id, title, created_at, updated_at) SELECT $1, 'Soup ' || i, $2::timestamptz - make_interval(secs => i % 3), $2 FROM generate_series(1, 120) i", []any{payer.ID, at}},
		{"INSERT INTO chore_assignments (chore_id, user_id, status, assigned_at, completed_at) SELECT $1, $2, 'completed', $3::timestamptz - make_interval(secs => i % 3), $3 FROM generate_series(1, 120) i", []any{choreID, payer.ID, at}},
	}
	for _, s := range seed {
		_, err := testDB.Exec(ctx, s.sql, s.args...)
		require.NoError(t, err, s.sql)
	}

	finance, _ := newFinanceRouter(t)
	chores, _ := newChoreRouter(t)
	recipes, _ := newRecipeRouter(t)
	token := generateTestToken(payer.ID)
	cases := []struct {
		name   string
		router chi.Router
		path   string
	}{
		{"expenses", finance, "/api/v1/expenses?group_id=" + group.ID.String()},
		{"settlements", finance, "/api/v1/finance/settlements?group_id=" + group.ID.String()},
		{"recurring expenses", finance, "/api/v1/recurring-expenses?group_id=" + group.ID.String()},
		{"recipes", recipes, "/api/v1/recipes?x=1"},
		{"chore turns", chores, "/api/v1/chores/" + choreID.String() + "/assignments?x=1"},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			seen := map[string]int{}
			for offset := 0; offset < rows; offset += 50 {
				rec := execRequest(t, c.router, http.MethodGet, fmt.Sprintf("%s&limit=50&offset=%d", c.path, offset), nil, token)
				requireStatus(t, rec, http.StatusOK)
				var page []struct {
					ID string `json:"id"`
				}
				parseJSONResponse(t, rec, &page)
				for _, row := range page {
					seen[row.ID]++
				}
			}
			repeated := 0
			for _, n := range seen {
				if n > 1 {
					repeated++
				}
			}
			require.Zero(t, repeated, "rows sent on more than one page")
			require.Len(t, seen, rows, "rows never sent")
		})
	}
}
