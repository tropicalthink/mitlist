package handlers

import (
	"context"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/db"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// Splits written without a household (before splits.group_id existed, or by
// an older API during a rolling deploy) get their expense's household when
// the API starts, more than one batch of them in one run.
func TestBackfillSplitsGroupID_FillsEverySplitFromItsExpense(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	u := createTestUser(t, "backfill@example.com", "Password123!").ID
	g, expense := uuid.New(), uuid.New()
	exec := func(q string, args ...any) {
		t.Helper()
		_, err := testDB.Exec(ctx, q, args...)
		require.NoError(t, err, q)
	}
	exec(`INSERT INTO groups (id, name, created_by) VALUES ($1, 'Flat', $2)`, g, u)
	exec(`INSERT INTO expenses (id, group_id, payer_id, amount, description, category) VALUES ($1, $2, $3, 1000, 'Groceries', 'food')`, expense, g, u)
	exec(`INSERT INTO splits (expense_id, user_id, amount) SELECT $1, $2, 1 FROM generate_series(1, 5003)`, expense, u)

	db.BackfillSplitsGroupID(ctx, testDB, logger.New("test"))

	var missing, filled int
	require.NoError(t, testDB.QueryRow(ctx, `SELECT count(*) FILTER (WHERE group_id IS NULL), count(*) FILTER (WHERE group_id = $1) FROM splits`, g).Scan(&missing, &filled))
	require.Equal(t, 0, missing)
	require.Equal(t, 5003, filled)
}
