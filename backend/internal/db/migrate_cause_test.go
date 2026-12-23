package db

import (
	"errors"
	"testing"

	"github.com/golang-migrate/migrate/v4/database"
	"github.com/jackc/pgerrcode"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/stretchr/testify/require"
)

// golang-migrate hides the Postgres error in one without Unwrap; the server
// tells a busy or restarting database from a broken migration by it.
func TestMigrationErrorsShowTheirCause(t *testing.T) {
	busy := &pgconn.PgError{Code: pgerrcode.LockNotAvailable}
	for _, hidden := range []error{
		database.Error{OrigErr: busy, Err: "migration failed"},
		&database.Error{OrigErr: busy, Err: "transaction start failed"},
	} {
		var found *pgconn.PgError
		require.False(t, errors.As(hidden, &found))
		require.ErrorAs(t, withCause(hidden), &found)
		require.Equal(t, hidden.Error(), withCause(hidden).Error())
	}
	plain := errors.New("no such file")
	require.Equal(t, plain, withCause(plain))
}
