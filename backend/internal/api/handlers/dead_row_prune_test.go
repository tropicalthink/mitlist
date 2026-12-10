package handlers

import (
	"context"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/mitlist-app/mitlist/internal/jobs"
	"github.com/mitlist-app/mitlist/pkg/logger"
)

// The prune deletes expired handoffs, revocations, reset links, login
// windows and replay keys, sessions 90 days after they ended and read
// notifications a year after they were read, and leaves every row that can
// still be used.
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
	// A guest's refresh token lives a year: a session revoked last week still
	// answers a replay of its token by revoking the family, so it stays.
	exec(`INSERT INTO auth_sessions (jti, family_id, user_id, expires_at, revoked_at) VALUES
		('prune-live', uuid_generate_v4(), $1, NOW() + INTERVAL '7 days', NULL),
		('prune-live-revoked', uuid_generate_v4(), $1, NOW() + INTERVAL '300 days', NOW() - INTERVAL '10 days'),
		('prune-dead-revoked', uuid_generate_v4(), $1, NOW() + INTERVAL '200 days', NOW() - INTERVAL '91 days'),
		('prune-dead-expired', uuid_generate_v4(), $1, NOW() - INTERVAL '91 days', NULL)`, user.ID)
	// Unread notifications stay however old; a backlog larger than one
	// delete batch is cleared in one run.
	exec(`INSERT INTO notifications (user_id, type, title, body, is_read, read_at, created_at) VALUES
		($1, 'test', 'prune-live', '', false, NULL, NOW() - INTERVAL '2 years'),
		($1, 'test', 'prune-live-read', '', true, NOW() - INTERVAL '11 months', NOW() - INTERVAL '2 years'),
		($1, 'test', 'prune-dead', '', true, NOW() - INTERVAL '13 months', NOW() - INTERVAL '2 years')`, user.ID)
	exec(`INSERT INTO notifications (user_id, type, title, body, is_read, read_at, created_at)
		SELECT $1, 'test', 'prune-dead-bulk', '', true, NOW() - INTERVAL '400 days', NOW() - INTERVAL '2 years'
		FROM generate_series(1, 12001)`, user.ID)

	jobs.NewDeadRowPrune(testDB, logger.New("test")).Run()

	for _, table := range []struct {
		name, key string
		left      []string
	}{
		{"oauth_handoffs", "code_hash", []string{"prune-live"}},
		{"auth_access_revocations", "jti", []string{"prune-live"}},
		{"password_reset_tokens", "token_hash", []string{"prune-live"}},
		{"request_idempotency", "idempotency_key", []string{"prune-live"}},
		{"auth_login_limits", "identifier", []string{"prune-live"}},
		{"auth_sessions", "jti", []string{"prune-live", "prune-live-revoked"}},
		{"notifications", "title", []string{"prune-live", "prune-live-read"}},
	} {
		rows, err := testDB.Query(ctx, "SELECT "+table.key+" FROM "+table.name+" WHERE "+table.key+" LIKE 'prune-%' ORDER BY 1")
		require.NoError(t, err)
		var left []string
		for rows.Next() {
			var k string
			require.NoError(t, rows.Scan(&k))
			left = append(left, k)
		}
		rows.Close()
		require.NoError(t, rows.Err())
		require.Equal(t, table.left, left, table.name)
	}
}
