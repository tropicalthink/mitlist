package handlers

import (
	"context"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// The prune deletes expired handoffs, revocations, reset links, login
// windows and replay keys, and leaves every row that can still be used.
func TestDeadRowPrune_DeletesOnlyDeadRows(t *testing.T) {
	clearTables(t)
	ctx := context.Background()
	user := createTestUser(t, "prune@example.com", "Password123!")
	exec := func(sql string, args ...any) {
		t.Helper()
		_, err := testDB.Exec(ctx, sql, args...)
		require.NoError(t, err)
	}
	for _, row := range []struct{ key, expires string }{
		{"prune-live", "NOW() + INTERVAL '10 minutes'"},
		{"prune-dead", "NOW() - INTERVAL '2 days'"},
	} {
		exec(`INSERT INTO oauth_handoffs (code_hash, user_id, expires_at) VALUES ($1, $2, `+row.expires+`)`, row.key, user.ID)
		exec(`INSERT INTO auth_access_revocations (jti, expires_at) VALUES ($1, `+row.expires+`)`, row.key)
		exec(`INSERT INTO password_reset_tokens (user_id, token_hash, expires_at) VALUES ($1, $2, `+row.expires+`)`, user.ID, row.key)
		exec(`INSERT INTO request_idempotency (user_id, idempotency_key, request_hash, expires_at) VALUES ($1, $2, 'hash', `+row.expires+`)`, user.ID, row.key)
	}
	// A guest install's window lasts 30 days, so a day-old one still counts.
	exec(`INSERT INTO auth_login_limits (identifier, attempt_count, window_started_at) VALUES
		('prune-live', 3, NOW() - INTERVAL '1 day'), ('prune-dead', 3, NOW() - INTERVAL '40 days')`)

	jobs.NewDeadRowPrune(testDB, logger.New("test")).Run()

	for table, key := range map[string]string{
		"oauth_handoffs":          "code_hash",
		"auth_access_revocations": "jti",
		"password_reset_tokens":   "token_hash",
		"request_idempotency":     "idempotency_key",
		"auth_login_limits":       "identifier",
	} {
		rows, err := testDB.Query(ctx, "SELECT "+key+" FROM "+table+" WHERE "+key+" LIKE 'prune-%' ORDER BY 1")
		require.NoError(t, err)
		var left []string
		for rows.Next() {
			var k string
			require.NoError(t, rows.Scan(&k))
			left = append(left, k)
		}
		rows.Close()
		require.NoError(t, rows.Err())
		require.Equal(t, []string{"prune-live"}, left, table)
	}
}
