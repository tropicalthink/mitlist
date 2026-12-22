package jobs

import (
	"testing"

	"github.com/mitlist-app/mitlist/pkg/logger"
	"github.com/pashagolub/pgxmock/v4"
	"github.com/stretchr/testify/require"
)

func newGuestCleanupDB(t *testing.T) pgxmock.PgxPoolIface {
	t.Helper()
	pool, err := pgxmock.NewPool()
	require.NoError(t, err)
	t.Cleanup(func() { pool.Close() })
	return pool
}

func TestGuestCleanup_LocksInactiveGuestsAndRetainsData(t *testing.T) {
	pool := newGuestCleanupDB(t)

	pool.ExpectExec(`UPDATE users SET is_active = FALSE, guest_locked_at = NOW\(\), auth_valid_after = NOW\(\)`).
		WillReturnResult(pgxmock.NewResult("UPDATE", 1))
	pool.ExpectBegin()
	pool.ExpectQuery("SELECT id FROM users").
		WithArgs(retireBatch).
		WillReturnRows(pgxmock.NewRows([]string{"id"}))
	pool.ExpectRollback()

	NewGuestCleanup(pool, logger.New("test")).Run()
	require.NoError(t, pool.ExpectationsWereMet())
}
