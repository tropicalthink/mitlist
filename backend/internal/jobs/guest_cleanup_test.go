package jobs

import (
	"testing"

	"github.com/google/uuid"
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
	guestID := uuid.New()

	pool.ExpectBegin()
	pool.ExpectQuery("SELECT id FROM users").
		WillReturnRows(pgxmock.NewRows([]string{"id"}).AddRow(guestID))
	pool.ExpectExec(`UPDATE users SET is_active = FALSE, guest_locked_at = NOW\(\), auth_valid_after = NOW\(\)`).
		WithArgs([]uuid.UUID{guestID}).
		WillReturnResult(pgxmock.NewResult("UPDATE", 1))
	pool.ExpectExec(`UPDATE group_memberships gm SET role = 'admin'`).
		WithArgs([]uuid.UUID{guestID}).
		WillReturnResult(pgxmock.NewResult("UPDATE", 0))
	pool.ExpectQuery("SELECT id FROM users").
		WillReturnRows(pgxmock.NewRows([]string{"id"}))
	pool.ExpectCommit()

	NewGuestCleanup(pool, logger.New("test")).Run()
	require.NoError(t, pool.ExpectationsWereMet())
}
